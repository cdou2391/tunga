import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../notifications/service_notice_book.dart';
import 'message_senders.dart';
import 'payment_orchestrator.dart';
import 'rails/mtn_messages.dart';

/// Providers' messages, as they show in the phone's notifications.
abstract class ProviderMessages {
  /// Whether the person has given Ranga notification access.
  Future<bool> isEnabled();

  /// Opens the phone's notification access settings.
  Future<void> openSettings();

  /// The providers' messages showing in the notifications right now.
  Future<List<String>> active();

  /// Providers' messages as they arrive, while Ranga is running.
  Stream<String> get incoming;
}

/// Informational messages use a separate channel and never reach payments.
abstract class ProviderServiceMessages {
  Future<List<ServiceNoticeMessage>> activeNotices();
  Stream<ServiceNoticeMessage> get incomingNotices;
  Future<void> acknowledgeNotice(ServiceNoticeMessage notice);
}

/// The Android side only passes on what looks like a provider's message, from
/// the phone's SMS app. Nothing else in any notification reaches Ranga.
class AndroidProviderMessages
    implements
        ProviderMessages,
        ProviderServiceMessages,
        MessageSenderSettings {
  const AndroidProviderMessages();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.ranga/messages',
  );

  static final StreamController<String> _incoming =
      StreamController<String>.broadcast(onListen: _listen);
  static final _notices = StreamController<ServiceNoticeMessage>.broadcast(
    onListen: _listen,
  );

  static void _listen() => _channel.setMethodCallHandler((call) async {
    if (call.method == 'message' && call.arguments is String) {
      _incoming.add(call.arguments as String);
    } else if (call.method == 'notice') {
      final notice = ServiceNoticeMessage.fromPlatform(call.arguments);
      if (notice != null) _notices.add(notice);
    }
  });

  @override
  Future<bool> isEnabled() async =>
      await _channel.invokeMethod<bool>('isEnabled') ?? false;

  @override
  Future<void> openSettings() => _channel.invokeMethod<void>('openSettings');

  @override
  Future<Map<MessageSender, bool>> readSenderSettings() async {
    final saved = await _channel.invokeMapMethod<String, bool>(
      'senderSettings',
    );
    if (saved == null ||
        MessageSender.values.any((s) => !saved.containsKey(s.id))) {
      throw const FormatException('Missing sender settings');
    }
    return {
      for (final sender in MessageSender.values) sender: saved[sender.id]!,
    };
  }

  @override
  Future<void> setSenderEnabled(MessageSender sender, bool enabled) =>
      _channel.invokeMethod<void>('setSenderEnabled', {
        'sender': sender.id,
        'enabled': enabled,
      });

  @override
  Future<List<String>> active() async =>
      await _channel.invokeListMethod<String>('active') ?? const [];

  @override
  Stream<String> get incoming => _incoming.stream;

  @override
  Future<List<ServiceNoticeMessage>> activeNotices() async =>
      (await _channel.invokeListMethod<Object?>('activeNotices') ?? const [])
          .map(ServiceNoticeMessage.fromPlatform)
          .whereType<ServiceNoticeMessage>()
          .toList();

  @override
  Stream<ServiceNoticeMessage> get incomingNotices => _notices.stream;

  @override
  Future<void> acknowledgeNotice(ServiceNoticeMessage notice) =>
      _channel.invokeMethod<void>('acknowledgeNotice', {'body': notice.body});
}

/// Routes transactions to [payments] and service notices to their own inbox,
/// both live and when the person returns to Ranga.
class MessageWatcher with WidgetsBindingObserver {
  MessageWatcher(this.messages, this.payments, {this.serviceNotices});

  final ProviderMessages messages;
  final PaymentOrchestrator payments;
  final ServiceNoticeBook? serviceNotices;
  StreamSubscription<String>? _subscription;
  StreamSubscription<ServiceNoticeMessage>? _noticeSubscription;
  bool _stopped = false;

  void start() {
    _stopped = false;
    WidgetsBinding.instance.addObserver(this);
    _subscription = messages.incoming.listen(_receive, onError: (Object _) {});
    if (messages case final ProviderServiceMessages source) {
      _noticeSubscription = source.incomingNotices.listen(
        _receiveNotice,
        onError: (Object _) {},
      );
    }
    unawaited(check());
  }

  void stop() {
    _stopped = true;
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscription?.cancel());
    unawaited(_noticeSubscription?.cancel());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  /// Without notification access there's nothing to read, and the person
  /// answers for themselves as usual.
  Future<void> check() async {
    try {
      final showing = await messages.active();
      showing.forEach(_receive);
    } on Exception {
      // A failure reading transactions must not discard service notices.
    }
    if (messages case final ProviderServiceMessages source) {
      try {
        final showing = await source.activeNotices();
        for (final notice in showing) {
          await _receiveNotice(notice);
        }
      } on Exception {
        // Older Android builds may not have the service-notice channel yet.
      }
    }
  }

  void _receive(String message) {
    if (_stopped) return;
    for (final part in providerMessageParts(message)) {
      try {
        payments.receiveMessage(part);
      } on Exception {
        // A message is only extra evidence. The person can still answer.
      }
    }
  }

  Future<void> _receiveNotice(ServiceNoticeMessage notice) async {
    final book = serviceNotices;
    if (_stopped ||
        book == null ||
        notice.sender.trim().toLowerCase() != 'momo' ||
        notice.body.trim().isEmpty) {
      return;
    }
    try {
      book.record(notice);
      if (messages case final ProviderServiceMessages source) {
        await source.acknowledgeNotice(notice);
      }
    } on Exception {
      // A failed notice must not interfere with transaction capture.
    }
  }
}
