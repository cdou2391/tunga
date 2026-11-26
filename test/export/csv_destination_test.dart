import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/export/csv_destination.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('tech.corecrest.tunga/export');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('save cancellation is distinguished from success', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'save');
      expect(call.arguments['filename'], 'tunga.csv');
      expect(call.arguments['bytes'], [1, 2, 3]);
      return false;
    });
    expect(
      await const AndroidCsvDestination().save(
        'tunga.csv',
        Uint8List.fromList([1, 2, 3]),
      ),
      isFalse,
    );
  });
  test(
    'sharing uses the file channel and does not send to a recipient',
    () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'share');
        expect(call.arguments['filename'], 'tunga.csv');
        return null;
      });
      await const AndroidCsvDestination().share(
        'tunga.csv',
        Uint8List.fromList([1]),
      );
    },
  );
}
