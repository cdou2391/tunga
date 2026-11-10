import 'dart:async';

import 'package:ranga/payments/message_senders.dart';
import 'package:ranga/payments/provider_messages.dart';

class FakeMessageSource implements ProviderMessages, MessageSenderSettings {
  final senders = {for (final sender in MessageSender.values) sender: false};
  bool access = false;
  bool failRead = false;
  bool failSave = false;
  int opens = 0;

  @override
  Future<Map<MessageSender, bool>> readSenderSettings() async {
    if (failRead) throw Exception('private read failure');
    return Map.of(senders);
  }

  @override
  Future<void> setSenderEnabled(MessageSender sender, bool enabled) async {
    if (failSave) throw Exception('private write failure');
    senders[sender] = enabled;
  }

  @override
  Future<bool> isEnabled() async => access;

  @override
  Future<void> openSettings() async => opens++;

  @override
  Future<List<String>> active() async => const [];

  @override
  Stream<String> get incoming => const Stream.empty();
}
