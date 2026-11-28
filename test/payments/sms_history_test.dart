import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/provider_messages.dart';
import 'package:tunga/payments/rails/mtn_messages.dart';
import 'package:tunga/payments/sms_history.dart';
import 'package:tunga/profile/profile_screen.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_message_source.dart';
import '../support/fake_profile_store.dart';
import '../support/test_database.dart';

// All made up, in MTN's formats.
SmsText _text(String body, String at) =>
    SmsText(sender: 'M-Money', body: body, receivedAt: DateTime.parse(at));

final _received = _text(
  'You have received 10000 RWF from TEST PERSON (*********915) at '
      '2026-10-01 10:00:00. Message from sender: x. Balance:42210 RWF. FT Id: '
      '31750000001.',
  '2026-10-01T10:00:00+02:00',
);
final _sent = _text(
  '*165*S*5000 RWF transferred to Test PERSON (250788123456) at 2026-10-02 '
      '18:47:49 .Fee: 20RWF.Balance: 37190RWF.',
  '2026-10-02T18:47:49+02:00',
);
final _paid = _text(
  'TxId:31750000003*S*Your payment of 1,000 RWF to TEST SHOP Limited 1234567 '
      'was completed at 2026-10-03 16:37:47.  Balance: 36,190 RWF. Fee 0 RWF.*EN#.',
  '2026-10-03T16:37:47+02:00',
);
void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late String wallet;
  final now = DateTime.parse('2026-11-06T15:00:00+02:00');

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      const RailRegistry([]),
      now: () => now,
    );
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 50000,
    );
  });

  tearDown(() => database.dispose());

  SmsHistoryImport importer() => SmsHistoryImport(
    ledger: ledger,
    payments: payments,
    notices: ledger.serviceNotices,
    now: () => now,
  );

  group('reading balances', () {
    test('MTN and the bank write them several ways', () {
      expect(readMoneyMovement(_received.body)!.balanceMinor, 42210);
      expect(readMoneyMovement(_sent.body)!.balanceMinor, 37190);
      expect(readMoneyMovement(_paid.body)!.balanceMinor, 36190);
      final alert = readMoneyMovement(
        'Dear TEST PERSON, your account ********5678 has been debited '
        'USD300.00. Ref: FT00000TEST on 07-11-2026 18:31:55. Txn Description: '
        'Test . Txn Charge: USD0. Notification Charge: USD0. Available '
        'Balance: USD301.34. For inquiries call BK: 250700000000.',
      )!;
      expect(alert.balanceMinor, 30134);
      expect(alert.balanceCurrency, 'USD');
    });

    test('a message without one has none', () {
      expect(
        readMoneyMovement(
          'Bill payment - Credit card payment Credited A/C: 400000xxxxxx1234 '
          'Debited A/C: 100000005678 Amount: RWF 250000.0 Transaction Charge: '
          'RWF null Event #: FTCM00000TEST9 Status: COMPLETED Date: 11/7/26, '
          '1:20 PM Channel:MOBILE Available Balance: RWF null For enquiry '
          'call BK: 250700000000 / 4455',
        )!.balanceMinor,
        isNull,
      );
    });
  });

  group('the ledger', () {
    test('an account\'s history can start earlier, from a known balance', () {
      final from = DateTime.parse('2026-09-30T08:00:00+02:00');

      ledger.startHistoryAt(accountId: wallet, from: from, balanceMinor: 30000);

      expect(ledger.balanceOf(wallet), 30000);
      expect(ledger.accountOpenedAt(wallet), from.toUtc());
      expect(ledger.historyStart(wallet), from.toUtc());
      final adjustment = ledger.activities().firstWhere(
        (item) => item.type == TransactionType.adjustment,
      );
      expect(adjustment.description, 'Balance worked out from texts');
    });
  });

  group('importing', () {
    test(
      'imports tracked BKCardalert SMS purchases without counting them twice',
      () async {
        final card = Ledger(database.db, now: () => DateTime.utc(2026, 9, 1))
            .createAccount(
              name: 'BK card',
              type: TrackedAccountType.creditCard,
              institution: 'Bank of Kigali',
              maskedIdentifier: '1234',
              openingBalanceMinor: 0,
              creditLimitMinor: 300000,
            );
        final cardText = SmsText(
          sender: 'BKCardalert',
          body:
              'TEST,RWF5 000 Purchase approved with **1234 at TEST SHOP on '
              '16:02 01.10.26.Avail Bal RWF295 000.Queries?Call +250700000000.',
          receivedAt: DateTime.parse('2026-10-01T16:02:00+02:00'),
        );

        final first = await importer().run([cardText]);
        final count = ledger.activities(accountId: card).length;
        final again = await importer().run([cardText]);

        expect(first.recorded, 1);
        expect(first.notRead, 0);
        expect(again.recorded, 0);
        expect(again.already, 1);
        expect(ledger.balanceOf(card).abs(), 5000);
        expect(ledger.activities(accountId: card), hasLength(count));
        expect(ledger.integrityProblems(), isEmpty);
      },
    );

    test(
      'rebuilds the account from its texts and ends on the latest',
      () async {
        final summary = await importer().run([_paid, _received, _sent]);

        expect(summary.texts, 3);
        expect(summary.recorded, 3);
        // 42,210 before the first text was 32,210.
        expect(
          ledger.accountOpenedAt(wallet),
          DateTime.parse('2026-10-01T07:59:59Z'),
        );
        expect(ledger.balanceOf(wallet), 36190);
      },
    );

    test(
      'texts that follow on from each other aren\'t left for review',
      () async {
        // A text whose balance doesn't follow, between real ones.
        final odd = _text(
          'You have received 500 RWF from TEST PERSON (*********915) at '
              '2026-10-02 20:00:00. Message from sender: x. Balance:99999 RWF. '
              'FT Id: 31750000004.',
          '2026-10-02T20:00:00+02:00',
        );
        await importer().run([_received, _sent, odd, _paid]);

        final needingReview = ledger
            .activities()
            .where((item) => item.needsReview)
            .map((item) => item.counterpartyName ?? item.description)
            .toList();
        expect(needingReview, hasLength(1));
        // The real texts after it put the balance right.
        expect(ledger.balanceOf(wallet), 36190);
      },
    );

    test('importing again counts nothing twice and keeps the start', () async {
      await importer().run([_received, _sent]);
      final start = ledger.accountOpenedAt(wallet);

      final again = await importer().run([_received, _sent, _paid]);

      expect(again.already, 2);
      expect(again.recorded, 1);
      expect(ledger.accountOpenedAt(wallet), start);
      expect(ledger.balanceOf(wallet), 36190);
      expect(ledger.lastSmsImport()!.recorded, 1);
    });

    test('money moved without a text is recorded where it showed', () async {
      // 42,210 after the receipt, then 5,000 left with no text, so the next
      // text's balance is 5,000 lower than its own payment explains.
      final afterGap = _text(
        '*165*S*5000 RWF transferred to Test PERSON (250788123456) at '
            '2026-10-02 18:47:49 .Fee: 20RWF.Balance: 32190RWF.',
        '2026-10-02T18:47:49+02:00',
      );
      final next = _text(
        'TxId:31750000005*S*Your payment of 1,000 RWF to TEST SHOP Limited '
            '1234567 was completed at 2026-10-03 16:37:47.  Balance: 31,190 RWF. '
            'Fee 0 RWF.*EN#.',
        '2026-10-03T16:37:47+02:00',
      );

      await importer().run([_received, afterGap, next]);

      expect(ledger.balanceOf(wallet), 31190);
      final gap = ledger.activities().singleWhere(
        (item) => item.description == 'Not in your texts',
      );
      expect(gap.type, TransactionType.adjustment);
    });

    test('texts that arrive out of order are put back in order', () async {
      // The payment came first, though its text arrived after the next one.
      final late = _text(_paid.body, '2026-10-05T09:00:00+02:00');
      final early = _text(_sent.body, '2026-10-02T18:47:49+02:00');

      await importer().run([_received, late, early]);

      expect(ledger.balanceOf(wallet), 36190);
      expect(
        ledger.activities().where(
          (item) => item.description == 'Not in your texts',
        ),
        isEmpty,
      );
    });

    test('an account without any text keeps its typed balance', () async {
      final bank = ledger.createAccount(
        name: 'BK',
        type: TrackedAccountType.bank,
        institution: 'Bank of Kigali',
        maskedIdentifier: '5678',
        openingBalanceMinor: 200000,
      );

      await importer().run([_received]);

      expect(ledger.balanceOf(bank), 200000);
      expect(ledger.historyStart(bank), isNull);
    });
  });

  group('running it', () {
    test('once by itself, only with SMS access', () async {
      final source = FakeMessageSource()..history = [_received];
      final controller = SmsHistoryController()
        ..attach(inbox: source, importer: importer());

      await controller.runIfNeverRun();
      expect(ledger.lastSmsImport(), isNull);

      source.smsAllowed = true;
      await controller.runIfNeverRun();
      expect(controller.last!.recorded, 1);

      source.history = [_received, _sent];
      await controller.runIfNeverRun();
      expect(controller.last!.recorded, 1);
    });

    testWidgets('Settings imports them once SMS access is allowed', (
      tester,
    ) async {
      final source = FakeMessageSource()
        ..smsAllowed = true
        ..history = [_received];
      final controller = SmsHistoryController()
        ..attach(inbox: source, importer: importer());
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          builder: (context, child) =>
              SmsHistoryScope(notifier: controller, child: child!),
          home: ProfileScreen(
            appLock: unlockedAppLock(),
            appTheme: AppTheme(store: FakeAppThemeStore()),
            messages: source,
            profileStore: FakeProfileStore(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Import past texts'));
      await tester.tap(find.text('Import past texts'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();

      expect(find.textContaining('1 recorded'), findsOneWidget);
      expect(find.text('Import again'), findsOneWidget);
    });

    testWidgets('without SMS access, Settings opens Read messages', (
      tester,
    ) async {
      final source = FakeMessageSource()..history = [_received];
      final controller = SmsHistoryController()
        ..attach(inbox: source, importer: importer());
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          builder: (context, child) =>
              SmsHistoryScope(notifier: controller, child: child!),
          home: ProfileScreen(
            appLock: unlockedAppLock(),
            appTheme: AppTheme(store: FakeAppThemeStore()),
            messages: source,
            profileStore: FakeProfileStore(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Import past texts'));
      await tester.tap(find.text('Import past texts'));
      await tester.pumpAndSettle();

      expect(find.text('Allow SMS access'), findsOneWidget);
      expect(ledger.lastSmsImport(), isNull);
    });
  });
}
