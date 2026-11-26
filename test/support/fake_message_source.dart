import 'dart:async';

import 'package:tunga/payments/message_senders.dart';
import 'package:tunga/payments/provider_messages.dart';

class FakeMessageSource
    implements ProviderMessages, MessageSenderSettings, SmsInbox {
  bool smsAllowed = false;
  SmsAccess smsAnswer = SmsAccess.granted;
  int smsRequests = 0;
  int appSettingsOpens = 0;
  final senders = {for (final sender in MessageSender.values) sender: false};
  bool access = false;
  bool failRead = false;
  bool failSave = false;
  int opens = 0;
  List<String> showing = const [];
  List<SmsText> unread = const [];
  int smsAcknowledgements = 0;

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
  Future<List<String>> active() async => access ? showing : const [];

  @override
  Stream<String> get incoming => const Stream.empty();

  @override
  Future<bool> hasSmsAccess() async => smsAllowed;

  @override
  Future<SmsAccess> requestSmsAccess() async {
    smsRequests++;
    smsAllowed = smsAnswer == SmsAccess.granted;
    return smsAnswer;
  }

  @override
  Future<void> openAppSettings() async => appSettingsOpens++;

  @override
  Future<List<SmsText>> unreadSms() async => unread;

  @override
  Future<void> acknowledgeSms() async {
    smsAcknowledgements++;
    unread = const [];
  }

  List<SmsText> history = const [];

  @override
  Future<List<SmsText>> smsSince(DateTime since) async => history;
}
