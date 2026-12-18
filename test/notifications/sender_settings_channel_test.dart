import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/payments/message_senders.dart';
import 'package:tunga/payments/provider_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('tech.corecrest.tunga/messages');
  const source = AndroidProviderMessages();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('loads the exact sender IDs from Android', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'senderSettings');
      return {
        'M-Money': true,
        'BKeBANK': false,
        'BK BANK': true,
        'BKCardalert': false,
        'MoMo': true,
        'AirtelMoney': false,
        'IMBank RW': false,
      };
    });
    expect(await source.readSenderSettings(), {
      MessageSender.mMoney: true,
      MessageSender.bk: false,
      MessageSender.bkBank: true,
      MessageSender.bkCard: false,
      MessageSender.momo: true,
      MessageSender.airtel: false,
      MessageSender.imBank: false,
    });
  });

  test(
    'does not invent choices if Android cannot return all sender settings',
    () async {
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => {'M-Money': true},
      );
      await expectLater(source.readSenderSettings(), throwsFormatException);
    },
  );

  test('changes only the requested sender through Android', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'setSenderEnabled');
      expect(call.arguments, {'sender': 'MoMo', 'enabled': false});
      return null;
    });
    await source.setSenderEnabled(MessageSender.momo, false);
  });
}
