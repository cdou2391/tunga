import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/payments/merchant_qr.dart';
import 'package:tunga/payments/qr_scan_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

/// Stands in for the phone's camera.
class _Camera {
  ValueChanged<String>? scan;
  final torch = <bool>[];

  Widget build(
    BuildContext context,
    ValueChanged<String> onScanned,
    ValueSetter<ValueSetter<bool>> onTorch,
  ) {
    scan = onScanned;
    onTorch(torch.add);
    return const ColoredBox(color: Colors.black, child: Text('camera'));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late _Camera camera;
  setUp(() => camera = _Camera());

  /// Opens the scanner from a button, and keeps what it closes with.
  Future<List<String?>> open(WidgetTester tester, QrScanner scanner) async {
    final results = <String?>[];
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () async {
                  try {
                    results.add(await scanner.scan(context));
                  } on ScanException catch (error) {
                    results.add('problem:${error.problem.name}');
                  }
                },
                child: const Text('Scan'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    return results;
  }

  group('inside tunga', () {
    const channel = MethodChannel('tech.corecrest.tunga/scanner');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final calls = <String>[];

    setUp(() {
      calls.clear();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return true;
      });
    });
    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    testWidgets('it asks for the camera, then scans in a tunga screen', (
      tester,
    ) async {
      final results = await open(
        tester,
        AndroidQrScanner(camera: camera.build),
      );

      // tunga's header and panel around the camera.
      expect(calls, ['camera']);
      expect(find.text('Scan QR'), findsOneWidget);
      expect(find.text('camera'), findsOneWidget);
      expect(find.text("Point at the merchant's QR code"), findsOneWidget);

      camera.scan!('000123@momopay');
      await tester.pumpAndSettle();
      expect(results, ['000123@momopay']);
      expect(find.text('Scan QR'), findsNothing);
    });

    testWidgets('the torch turns on and off', (tester) async {
      await open(tester, AndroidQrScanner(camera: camera.build));

      await tester.tap(find.text('Torch'));
      await tester.pump();
      await tester.tap(find.text('Torch off'));
      await tester.pump();
      expect(camera.torch, [true, false]);
    });

    testWidgets('entering the code instead closes with nothing', (
      tester,
    ) async {
      final results = await open(
        tester,
        AndroidQrScanner(camera: camera.build),
      );

      await tester.tap(find.text('Enter code instead'));
      await tester.pumpAndSettle();
      expect(results, [null]);
    });

    testWidgets('a refused camera opens no screen', (tester) async {
      messenger.setMockMethodCallHandler(channel, (_) async {
        throw PlatformException(code: 'camera_blocked');
      });
      final results = await open(
        tester,
        AndroidQrScanner(camera: camera.build),
      );

      expect(find.text('Scan QR'), findsNothing);
      expect(results, ['problem:cameraBlocked']);
    });

    testWidgets('the phone pulses once as a code is read', (tester) async {
      const haptics = MethodChannel('tech.corecrest.tunga/haptics');
      final pulses = <String>[];
      messenger.setMockMethodCallHandler(haptics, (call) async {
        pulses.add(call.method);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(haptics, null));
      await open(tester, AndroidQrScanner(camera: camera.build));

      camera.scan!('000123@momopay');
      camera.scan!('000999@momopay');
      await tester.pumpAndSettle();
      expect(pulses, ['codeFound']);
    });

    testWidgets('a second code read changes nothing', (tester) async {
      final results = await open(
        tester,
        AndroidQrScanner(camera: camera.build),
      );

      camera.scan!('000123@momopay');
      camera.scan!('000999@momopay');
      await tester.pumpAndSettle();
      expect(results, ['000123@momopay']);
    });
  });

  testWidgets('it fits a small phone at large text', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: QrScanScreen(camera: camera.build),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
