import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/budgets/budget_detail_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/notifications/service_notice_book.dart';
import 'package:tunga/notifications/service_notices_screen.dart';
import 'package:tunga/payments/account_finder.dart';
import 'package:tunga/payments/rails/mtn_messages.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 1000,
    );
  });

  tearDown(() => database.dispose());

  // Made up.
  String fromText(String name, int amount, String key) =>
      ledger.recordFromMessage(
        toAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: amount,
        idempotencyKey: key,
        counterpartyName: name,
        needsReview: true,
      );

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: ServiceNoticesScreen(
          notices: ledger.serviceNotices,
          ledger: ledger,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  test('the ledger lists and counts what waits for the person', () {
    final first = fromText('Test One', 100, 'message:1');
    fromText('Test Two', 200, 'message:2');
    ledger.recordIncome(
      accountId: wallet,
      amountMinor: 50,
      idempotencyKey: 'by-hand',
    );

    expect(ledger.countNeedingReview(), 2);
    expect(ledger.activities(needingReviewOnly: true), hasLength(2));

    ledger.rejectFromMessage(first);
    expect(ledger.countNeedingReview(), 1);

    ledger.confirmAllFromMessages(
      ledger.activities(needingReviewOnly: true).map((item) => item.id),
    );
    expect(ledger.countNeedingReview(), 0);
  });

  testWidgets('each one can be answered right there', (tester) async {
    fromText('Test One', 100, 'message:1');
    fromText('Test Two', 200, 'message:2');
    await pump(tester);

    expect(find.text('To confirm · 2'), findsOneWidget);
    expect(find.text('Test One'), findsOneWidget);

    await tester.tap(find.text('It\'s mine').first);
    await tester.pumpAndSettle();
    expect(find.text('To confirm · 1'), findsOneWidget);

    await tester.tap(find.text('Not mine'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Reverse it'));
    await tester.pumpAndSettle();

    // With nothing left at all, the screen says so.
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(ledger.countNeedingReview(), 0);
  });

  testWidgets('all of them can be confirmed at once', (tester) async {
    fromText('Test One', 100, 'message:1');
    fromText('Test Two', 200, 'message:2');
    await pump(tester);

    await tester.tap(find.text('Confirm all'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Confirm all').last);
    await tester.pumpAndSettle();

    expect(ledger.countNeedingReview(), 0);
    expect(ledger.balanceOf(wallet), 1300);
  });

  testWidgets('a new account in the texts shows, and can be added', (
    tester,
  ) async {
    // Made up, in BK's format.
    noteNewAccount(
      ledger,
      readMoneyMovement(
        'Dear TEST PERSON, your account ********9012 has been credited '
        'RWF1,000. Ref: FT00000TEST41 on 06-11-2026 18:00:00. Txn '
        'Description: Test . Txn Charge: RWF0. Notification Charge: RWF0. '
        'Available Balance: RWF6,000. For inquiries call BK: 250700000000.',
      ),
    );
    await pump(tester);

    expect(find.text('New accounts · 1'), findsOneWidget);
    expect(find.text('BK 9012'), findsOneWidget);
    expect(find.text('New in your texts · RWF 6,000'), findsOneWidget);

    await tester.tap(find.text('Review'));
    await tester.pumpAndSettle();
    // A single text, so it's left for the person to tick.
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add 1 account'));
    await tester.pumpAndSettle();

    expect(find.text('BK 9012'), findsNothing);
    expect(newAccountAlerts(ledger), isEmpty);
    expect(
      ledger.accounts().map((account) => account.name),
      contains('BK 9012'),
    );
  });

  testWidgets('the filter shows one kind at a time', (tester) async {
    fromText('Test One', 100, 'message:1');
    ledger.serviceNotices.record(
      ServiceNoticeMessage(
        sender: 'MoMo',
        body: 'Test notice.',
        receivedAt: DateTime.utc(2026, 11, 12),
      ),
    );
    await pump(tester);
    expect(find.text('Test One'), findsOneWidget);
    expect(find.text('Test notice.'), findsOneWidget);

    await tester.tap(find.text('To confirm · 1'));
    await tester.pumpAndSettle();
    expect(find.text('Test One'), findsOneWidget);
    expect(find.text('Test notice.'), findsNothing);

    await tester.tap(find.text('MoMo notices').first);
    await tester.pumpAndSettle();
    expect(find.text('Test One'), findsNothing);
    expect(find.text('Test notice.'), findsOneWidget);
  });

  group('a budget over its limit', () {
    void overFood() {
      ledger.budgets.create(
        name: 'Food',
        currency: 'RWF',
        amountMinor: 500,
        categoryIds: ['category:food'],
      );
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 800,
        categoryId: 'category:food',
        counterpartyName: 'Test Shop',
        occurredAt: DateTime.now(),
        idempotencyKey: 'food',
      );
    }

    testWidgets('shows how far over, and opens the budget', (tester) async {
      overFood();
      await pump(tester);

      expect(find.text('Over budget · 1'), findsOneWidget);
      expect(find.text('RWF 300 over its RWF 500 limit'), findsOneWidget);

      await tester.tap(find.text('RWF 300 over its RWF 500 limit'));
      await tester.pumpAndSettle();
      expect(find.byType(BudgetDetailScreen), findsOneWidget);
    });

    testWidgets('can be dismissed until next month', (tester) async {
      overFood();
      await pump(tester);

      await tester.tap(find.text('Dismiss'));
      await tester.pumpAndSettle();

      expect(find.textContaining('over its'), findsNothing);
      expect(find.textContaining('Over budget'), findsNothing);
      expect(ledger.budgets.overReminders(), isEmpty);
    });
  });
}
