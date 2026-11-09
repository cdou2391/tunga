import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/notifications/service_notice_book.dart';
import 'package:ranga/payments/provider_messages.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('tech.corecrest.ranga/messages');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final payload = <String, Object>{
    'sender': 'MoMo',
    'body': 'Maintenance notice',
    'receivedAt': 1794232800000,
  };

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('reads typed service notices and skips malformed payloads', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'activeNotices'
          ? [
              payload,
              {'body': 'missing sender and time'},
            ]
          : [],
    );
    final notices = await const AndroidProviderMessages().activeNotices();
    expect(notices.single.sender, 'MoMo');
    expect(notices.single.body, 'Maintenance notice');
    expect(
      ServiceNoticeMessage.fromPlatform({
        'sender': 'MoMo',
        'body': 'notice',
        'receivedAt': 999999999999999999,
      }),
      isNull,
    );
  });

  test(
    'acknowledges saved notice bodies through the separate native method',
    () async {
      MethodCall? received;
      messenger.setMockMethodCallHandler(channel, (call) async {
        received = call;
        return null;
      });
      await const AndroidProviderMessages().acknowledgeNotice(
        ServiceNoticeMessage.fromPlatform(payload)!,
      );
      expect(received?.method, 'acknowledgeNotice');
      expect(received?.arguments, {'body': 'Maintenance notice'});
    },
  );

  test('notice events and transaction events remain separate', () async {
    const source = AndroidProviderMessages();
    final notice = Completer<ServiceNoticeMessage>();
    final transaction = Completer<String>();
    final noticeSubscription = source.incomingNotices.listen(notice.complete);
    final transactionSubscription = source.incoming.listen(
      transaction.complete,
    );
    try {
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          MethodCall('notice', payload),
        ),
        (_) {},
      );
      expect((await notice.future).body, 'Maintenance notice');
      expect(transaction.isCompleted, isFalse);
      await messenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(
          const MethodCall('message', 'transaction body'),
        ),
        (_) {},
      );
      expect(await transaction.future, 'transaction body');
    } finally {
      await noticeSubscription.cancel();
      await transactionSubscription.cancel();
    }
  });
}
