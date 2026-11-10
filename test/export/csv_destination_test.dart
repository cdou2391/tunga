import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/export/csv_destination.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('tech.corecrest.ranga/export');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  test('save cancellation is distinguished from success', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'save');
      expect(call.arguments['filename'], 'ranga.csv');
      expect(call.arguments['bytes'], [1, 2, 3]);
      return false;
    });
    expect(
      await const AndroidCsvDestination().save(
        'ranga.csv',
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
        expect(call.arguments['filename'], 'ranga.csv');
        return null;
      });
      await const AndroidCsvDestination().share(
        'ranga.csv',
        Uint8List.fromList([1]),
      );
    },
  );
}
