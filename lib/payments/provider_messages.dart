import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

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

/// The Android side only passes on what looks like a provider's message, from
/// the phone's SMS app. Nothing else in any notification reaches Ranga.
class AndroidProviderMessages implements ProviderMessages {
  const AndroidProviderMessages();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.ranga/messages',
  );

  static final StreamController<String> _incoming =
      StreamController<String>.broadcast(
        onListen: () => _channel.setMethodCallHandler((call) async {
          if (call.method == 'message') _incoming.add(call.arguments as String);
        }),
      );

  @override
  Future<bool> isEnabled() async =>
      await _channel.invokeMethod<bool>('isEnabled') ?? false;

  @override
  Future<void> openSettings() => _channel.invokeMethod<void>('openSettings');

  @override
  Future<List<String>> active() async =>
      await _channel.invokeListMethod<String>('active') ?? const [];

  @override
  Stream<String> get incoming => _incoming.stream;
}

/// Gives every provider's message to [payments]: as it arrives, and when the
/// person comes back to Ranga, in case it arrived while Ranga wasn't running.
class MessageWatcher with WidgetsBindingObserver {
  MessageWatcher(this.messages, this.payments);

  final ProviderMessages messages;
  final PaymentOrchestrator payments;
  StreamSubscription<String>? _subscription;

  void start() {
    WidgetsBinding.instance.addObserver(this);
    _subscription = messages.incoming.listen(_receive, onError: (Object _) {});
    unawaited(check());
  }

  void stop() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_subscription?.cancel());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(check());
  }

  /// Without notification access there's nothing to read, and the person
  /// answers for themselves as usual.
  Future<void> check() async {
    final List<String> showing;
    try {
      showing = await messages.active();
    } on Exception {
      return;
    }
    showing.forEach(_receive);
  }

  void _receive(String message) {
    for (final part in providerMessageParts(message)) {
      try {
        payments.receiveMessage(part);
      } on Exception {
        // A message is only extra evidence. The person can still answer.
      }
    }
  }
}
