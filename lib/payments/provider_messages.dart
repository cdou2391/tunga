import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../notifications/service_notice_book.dart';
import 'message_senders.dart';
import 'payment_orchestrator.dart';
import 'rails/mtn_messages.dart';
import 'sms_history.dart';

/// Providers' messages, as they show in the phone's notifications.
abstract class ProviderMessages {
  /// Whether the person has given tunga notification access.
  Future<bool> isEnabled();

  /// Opens the phone's notification access settings.
  Future<void> openSettings();

  /// The providers' messages showing in the notifications right now.
  Future<List<String>> active();

  /// Providers' messages as they arrive, while tunga is running.
  Stream<String> get incoming;
}

/// Whether tunga may read texts from the SMS inbox.
enum SmsAccess {
  granted,
  denied,

  /// Android won't ask again; it can only be allowed in the phone's settings.
  blocked,
}

/// A provider's text from the SMS inbox, or as it arrived.
class SmsText {
  const SmsText({
    required this.sender,
    required this.body,
    required this.receivedAt,
  });

  final String sender;
  final String body;
  final DateTime receivedAt;

  /// MoMo's service notices go to their own inbox, never to payments.
  bool get isNotice => sender.trim().toLowerCase() == 'momo';

  static SmsText? fromPlatform(Object? value) {
    if (value is! Map) return null;
    final sender = value['sender'];
    final body = value['body'];
    final at = value['receivedAt'];
    if (sender is! String || body is! String || at is! int || at <= 0) {
      return null;
    }
    return SmsText(
      sender: sender,
      body: body,
      receivedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
    );
  }
}

/// The chosen providers' texts, read straight from the SMS inbox. Each
/// catch-up starts where the last acknowledged one stopped.
abstract interface class SmsInbox {
  Future<bool> hasSmsAccess();

  /// Shows Android's permission dialog, unless access is already allowed.
  Future<SmsAccess> requestSmsAccess();

  /// Opens tunga's page in the phone's settings, where blocked access can be
  /// allowed.
  Future<void> openAppSettings();

  /// Texts not yet acknowledged, including any that arrived while tunga was
  /// closed, oldest first.
  Future<List<SmsText>> unreadSms();

  /// Everything [unreadSms] last returned has finished processing. A failed or
  /// interrupted batch must not be acknowledged, even if earlier texts saved.
  /// The whole batch will be returned again on the next catch-up.
  Future<void> acknowledgeSms();

  /// The chosen senders' texts since [since], oldest first, for importing
  /// history.
  Future<List<SmsText>> smsSince(DateTime since);
}

/// Informational messages use a separate channel and never reach payments.
abstract class ProviderServiceMessages {
  Future<List<ServiceNoticeMessage>> activeNotices();
  Stream<ServiceNoticeMessage> get incomingNotices;
  Future<void> acknowledgeNotice(ServiceNoticeMessage notice);
}

/// The Android side only passes on what looks like a provider's message, from
/// the phone's SMS app. Nothing else in any notification reaches tunga.
class AndroidProviderMessages
    implements
        ProviderMessages,
        ProviderServiceMessages,
        MessageSenderSettings,
        SmsInbox {
  const AndroidProviderMessages();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.tunga/messages',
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

  @override
  Future<bool> hasSmsAccess() async =>
      await _channel.invokeMethod<bool>('hasSmsAccess') ?? false;

  @override
  Future<SmsAccess> requestSmsAccess() async =>
      switch (await _channel.invokeMethod<String>('requestSmsAccess')) {
        'granted' => SmsAccess.granted,
        'blocked' => SmsAccess.blocked,
        _ => SmsAccess.denied,
      };

  @override
  Future<void> openAppSettings() =>
      _channel.invokeMethod<void>('openAppSettings');

  @override
  Future<List<SmsText>> unreadSms() async =>
      (await _channel.invokeListMethod<Object?>('unreadSms') ?? const [])
          .map(SmsText.fromPlatform)
          .whereType<SmsText>()
          .toList();

  @override
  Future<void> acknowledgeSms() =>
      _channel.invokeMethod<void>('acknowledgeSms');

  @override
  Future<List<SmsText>> smsSince(DateTime since) async =>
      (await _channel.invokeListMethod<Object?>('smsSince', {
                'since': since.millisecondsSinceEpoch,
              }) ??
              const [])
          .map(SmsText.fromPlatform)
          .whereType<SmsText>()
          .toList();
}

/// Routes transactions to [payments] and service notices to their own inbox,
/// both live and when the person returns to tunga.
class MessageWatcher with WidgetsBindingObserver {
  MessageWatcher(
    this.messages,
    this.payments, {
    this.serviceNotices,
    this.history,
  });

  /// Imports past texts once, by itself, when SMS access is first allowed.
  final SmsHistoryController? history;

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
    // Texts from the inbox, and any heard while tunga was closed. Recording is
    // idempotent, so one also seen as a notification counts once.
    if (messages case final SmsInbox inbox) {
      try {
        final texts = await inbox.unreadSms();
        if (!_recordSmsBatch(texts)) return;
        await inbox.acknowledgeSms();
        if (!_stopped) unawaited(history?.runIfNeverRun());
      } on Exception {
        // Not acknowledged, so the next catch-up reads them again.
      }
    }
  }

  /// Process the inbox's oldest-first batch, stopping at the first failure or
  /// interruption. Earlier saves remain durable and are replayed on retry.
  bool _recordSmsBatch(List<SmsText> texts) {
    for (final text in texts) {
      if (_stopped) return false;
      if (text.isNotice) {
        if (!_recordNotice(
          ServiceNoticeMessage(
            sender: text.sender,
            body: text.body,
            receivedAt: text.receivedAt,
          ),
        )) {
          return false;
        }
      } else {
        for (final part in providerMessageParts(text.body)) {
          // A recording can notify listeners that stop this watcher, including
          // between two parts of the same text.
          if (_stopped) return false;
          _recordTransaction(part);
        }
      }
    }
    return !_stopped;
  }

  // Recording helpers deliberately let persistence errors reach the caller.
  // An SMS batch must stay unacknowledged if any of its records fail.
  void _recordTransaction(String part) {
    payments.receiveMessage(part);
  }

  bool _recordNotice(ServiceNoticeMessage notice) {
    final book = serviceNotices;
    if (_stopped ||
        book == null ||
        notice.sender.trim().toLowerCase() != 'momo' ||
        notice.body.trim().isEmpty) {
      return false;
    }
    // record returns false for a duplicate, which is already safely stored.
    book.record(notice);
    return true;
  }

  void _receive(String message) {
    if (_stopped) return;
    for (final part in providerMessageParts(message)) {
      try {
        _recordTransaction(part);
      } on Exception {
        // A message is only extra evidence. The person can still answer.
      }
    }
  }

  Future<void> _receiveNotice(ServiceNoticeMessage notice) async {
    try {
      if (!_recordNotice(notice)) return;
      if (messages case final ProviderServiceMessages source) {
        await source.acknowledgeNotice(notice);
      }
    } on Exception {
      // A failed notice must not interfere with transaction capture.
    }
  }
}
