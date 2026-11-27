import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/merchant_qr.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/payments/send_money_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

class _FakeScanner implements QrScanner {
  String? next;
  ScanProblem? problem;
  int opened = 0;

  @override
  Future<String?> scan([BuildContext? context]) async {
    opened++;
    if (problem case final problem?) throw ScanException(problem);
    return next;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Android scanner channel', () {
    const channel = MethodChannel('tech.corecrest.tunga/scanner');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    for (final scanned in ['000123@momopay', null]) {
      test(
        'single scan returns $scanned through the existing channel',
        () async {
          messenger.setMockMethodCallHandler(channel, (call) async {
            expect(call.method, 'scan');
            return scanned;
          });
          expect(await const AndroidQrScanner().scan(), scanned);
        },
      );
    }

    for (final (code, problem) in [
      ('camera_denied', ScanProblem.cameraDenied),
      ('camera_blocked', ScanProblem.cameraBlocked),
      ('unavailable', ScanProblem.unavailable),
    ]) {
      test('native $code is reported without a scan result', () async {
        messenger.setMockMethodCallHandler(channel, (_) async {
          throw PlatformException(code: code);
        });
        await expectLater(
          const AndroidQrScanner().scan(),
          throwsA(
            isA<ScanException>().having(
              (error) => error.problem,
              'problem',
              problem,
            ),
          ),
        );
      });
    }
  });

  group('reading a MoMo Pay code', () {
    test('takes the merchant code', () {
      expect(merchantCodeFromQr('000123@momopay'), '000123');
      expect(merchantCodeFromQr(' 000123@MoMoPay\n'), '000123');
    });

    test('refuses anything else', () {
      for (final other in [
        '',
        '000123',
        '@momopay',
        'abc@momopay',
        '000123@momopay.example',
        'https://example.com/000123@momopay',
        '0788123456@othertag',
      ]) {
        expect(merchantCodeFromQr(other), isNull, reason: other);
      }
    });
  });

  group('Scan on Pay', () {
    late TestDatabase database;
    late Ledger ledger;
    late PaymentOrchestrator payments;
    late _FakeScanner scanner;

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db);
      ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 100000,
      );
      payments = PaymentOrchestrator(
        database.db,
        ledger,
        RailRegistry([UssdRail(_Dialer())]),
      );
      scanner = _FakeScanner();
    });

    tearDown(() => database.dispose());

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.pumpAndSettle();
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> openPay(WidgetTester tester) async {
      tester.view.physicalSize = const Size(360, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: SendMoneyScreen(
            ledger: ledger,
            payments: payments,
            scanner: scanner,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const ValueKey('payment-type-Pay')));
    }

    testWidgets('a scanned code fills in the merchant, then the amount', (
      tester,
    ) async {
      scanner.next = '000123@momopay';
      await openPay(tester);

      await tap(tester, find.byTooltip('Scan QR code'));

      expect(scanner.opened, 1);
      expect(find.text('000123'), findsOneWidget);
      for (final digit in ['5', '0', '0']) {
        await tester.tap(find.byKey(ValueKey('keypad-$digit')));
        await tester.pump();
      }
      expect(find.text('500'), findsOneWidget);
    });

    testWidgets('a merchant already saved is chosen', (tester) async {
      ledger.beneficiaries.add(
        name: 'Corner Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '000123',
      );
      scanner.next = '000123@momopay';
      await openPay(tester);

      await tap(tester, find.byTooltip('Scan QR code'));

      expect(find.text('Corner Shop'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
    });

    testWidgets('another kind of code says so', (tester) async {
      scanner.next = 'https://example.com';
      await openPay(tester);

      await tap(tester, find.byTooltip('Scan QR code'));

      expect(find.text('Not a MoMo Pay or BK code.'), findsOneWidget);
    });

    testWidgets('backing out changes nothing', (tester) async {
      await openPay(tester);

      await tap(tester, find.byTooltip('Scan QR code'));

      expect(find.byType(SnackBar), findsNothing);
      expect(find.byTooltip('Scan QR code'), findsOneWidget);
    });

    for (final (problem, message) in [
      (ScanProblem.cameraDenied, 'Allow the camera to scan.'),
      (
        ScanProblem.cameraBlocked,
        "Allow the camera for tunga in your phone's settings.",
      ),
      (ScanProblem.unavailable, "Couldn't open the scanner."),
    ]) {
      testWidgets('${problem.name} says so', (tester) async {
        scanner.problem = problem;
        await openPay(tester);

        await tap(tester, find.byTooltip('Scan QR code'));

        expect(find.text(message), findsOneWidget);
      });
    }

    testWidgets('is offered only for merchants', (tester) async {
      tester.view.physicalSize = const Size(360, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: SendMoneyScreen(
            ledger: ledger,
            payments: payments,
            scanner: scanner,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Scan QR code'), findsNothing);
    });
  });
}
