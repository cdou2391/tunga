import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/account_detail_screen.dart';
import 'package:tunga/fx/exchange_rate.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/activities_screen.dart';
import 'package:tunga/transactions/add_transaction_screen.dart';
import 'package:tunga/transactions/transaction_detail_screen.dart';
import 'package:tunga/transactions/transfer_screen.dart';
import 'package:tunga/widgets/tunga_dropdown_field.dart';

import '../support/test_database.dart';

final DateTime _now = DateTime(2026, 11, 20, 12);

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String bank;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      openingBalanceMinor: 100000,
      openedAt: DateTime(2026, 11, 1),
    );
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Test Bank',
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 11, 1),
    );
  });

  tearDown(() {
    expect(ledger.integrityProblems(), isEmpty);
    database.dispose();
  });

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    double textScale = 1,
    double height = 1400,
  }) async {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: screen,
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Finder dropdown(String label) => find.byWidgetPredicate(
    (widget) => widget is TungaDropdownField && widget.label == label,
  );

  Future<void> choose(WidgetTester tester, String label, String option) async {
    await tester.tap(dropdown(label));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, option).last);
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('More actions'));
    await tester.pumpAndSettle();
  }

  Future<void> tapButton(WidgetTester tester, String label) async {
    // Corrections live in the transaction screen's menu.
    if (find.text(label).evaluate().isEmpty &&
        find.byTooltip('More actions').evaluate().isNotEmpty) {
      await openMenu(tester);
    }
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  group('adding a transaction', () {
    Widget screen() => AddTransactionScreen(
      ledger: ledger,
      accountId: wallet,
      now: () => _now,
    );

    testWidgets('offers Payment and Income, starting on Payment', (
      tester,
    ) async {
      await pump(tester, screen());

      expect(find.text('Expense'), findsNothing);
      expect(find.text('Income'), findsOneWidget);
      expect(field('Paid to'), findsOneWidget);
    });

    testWidgets('records a payment with its category', (tester) async {
      await pump(tester, screen());

      await tester.enterText(field('Amount'), '5,000');
      await tester.enterText(field('Paid to'), 'Moto driver');
      await choose(tester, 'Category', 'Transport');
      expect(
        find.descendant(
          of: dropdown('Category'),
          matching: find.byIcon(Icons.directions_car_outlined),
        ),
        findsOneWidget,
      );
      await tester.enterText(field('Description (optional)'), 'Moto');
      await tapButton(tester, 'Save transaction');

      expect(ledger.balanceOf(wallet), 95000);
      final item = ledger.activities(types: {TransactionType.payment}).single;
      expect(item.counterpartyName, 'Moto driver');
      expect(item.categoryName, 'Transport');
      expect(item.description, 'Moto');
      expect(item.evidence, TransactionEvidence.userRecorded);
    });

    testWidgets('records income', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Income');
      await tester.enterText(field('Amount'), '80000');
      await choose(tester, 'Category', 'Salary');
      await tapButton(tester, 'Save transaction');

      expect(ledger.balanceOf(wallet), 180000);
    });

    testWidgets('custom icons appear and an archived draft selection resets', (
      tester,
    ) async {
      final id = ledger.createCategory(
        name: 'Trips',
        kind: LedgerAccountKind.expense,
        iconKey: 'travel',
      );
      await pump(tester, screen());
      await choose(tester, 'Category', 'Trips');
      final categoryField = tester.widget<TungaDropdownField<String>>(
        dropdown('Category'),
      );
      expect(categoryField.icons![id], Icons.flight_outlined);
      ledger.archiveCategory(id);
      await pump(tester, screen());
      final refreshed = tester.widget<TungaDropdownField<String>>(
        dropdown('Category'),
      );
      expect(refreshed.entries.containsKey(id), isFalse);
      expect(refreshed.value, 'category:uncategorized_expense');
      await tester.enterText(field('Amount'), '5000');
      await tester.enterText(field('Paid to'), 'Moto');
      await tapButton(tester, 'Save transaction');
      expect(
        ledger.activities(types: {TransactionType.payment}).single.categoryId,
        'category:uncategorized_expense',
      );
      expect(ledger.balanceOf(wallet), 95000);
      expect(tester.takeException(), isNull);
    });

    testWidgets('switching kind offers the right categories', (tester) async {
      await pump(tester, screen());

      await tester.tap(dropdown('Category'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'Salary'), findsNothing);
      await tester.tapAt(const Offset(180, 1380));
      await tester.pumpAndSettle();

      await tapButton(tester, 'Income');
      await tester.tap(dropdown('Category'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'Salary'), findsWidgets);
      expect(find.widgetWithText(MenuItemButton, 'Transport'), findsNothing);
    });

    testWidgets('a payment records who was paid and a fee', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Payment');
      await tester.enterText(field('Amount'), '50000');
      await tester.enterText(field('Paid to'), 'Annette');
      await tester.enterText(field('Fee (optional)'), '250');
      await tapButton(tester, 'Save transaction');

      expect(ledger.balanceOf(wallet), 49750);
      final item = ledger.activities(types: {TransactionType.payment}).single;
      expect(item.counterpartyName, 'Annette');
    });

    testWidgets('a payment requires who was paid', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Payment');
      await tester.enterText(field('Amount'), '50000');
      await tapButton(tester, 'Save transaction');

      expect(find.text('Enter who you paid.'), findsOneWidget);
      expect(ledger.balanceOf(wallet), 100000);
    });

    testWidgets('rejects missing and invalid amounts', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Save transaction');
      expect(find.text('Enter an amount.'), findsOneWidget);

      await tester.enterText(field('Amount'), '0');
      await tapButton(tester, 'Save transaction');
      expect(find.text('Enter an amount above zero.'), findsOneWidget);

      await tester.enterText(field('Amount'), '10.50');
      await tapButton(tester, 'Save transaction');
      expect(find.text('Enter a valid amount in RWF.'), findsOneWidget);

      expect(ledger.balanceOf(wallet), 100000);
    });

    testWidgets('spending on a credit card raises what is owed', (
      tester,
    ) async {
      final card = ledger.createAccount(
        name: 'Visa',
        type: TrackedAccountType.creditCard,
        openingBalanceMinor: 1000,
      );
      await pump(
        tester,
        AddTransactionScreen(ledger: ledger, accountId: card, now: () => _now),
      );

      await tester.enterText(field('Amount'), '500');
      await tester.enterText(field('Paid to'), 'Shop');
      await tapButton(tester, 'Save transaction');

      expect(ledger.balanceOf(card), 1500);
    });

    testWidgets('the account defaults to the favorite', (tester) async {
      ledger.setFavorite(bank);
      await pump(tester, AddTransactionScreen(ledger: ledger, now: () => _now));

      await tester.enterText(field('Amount'), '100');
      await tester.enterText(field('Paid to'), 'Shop');
      await tapButton(tester, 'Save transaction');

      expect(ledger.balanceOf(bank), 499900);
    });

    testWidgets('fits a compact phone at large text', (tester) async {
      await pump(tester, screen(), textScale: 2, height: 780);

      expect(tester.takeException(), isNull);
    });
  });

  group('transfers', () {
    Widget screen() =>
        TransferScreen(ledger: ledger, fromAccountId: bank, now: () => _now);

    testWidgets('moves money between accounts', (tester) async {
      await pump(tester, screen());

      await choose(tester, 'To', 'Wallet');
      await tester.enterText(field('Amount'), '20000');
      await tapButton(tester, 'Save transfer');

      expect(ledger.balanceOf(bank), 480000);
      expect(ledger.balanceOf(wallet), 120000);
      expect(ledger.netWorth(), {'RWF': 600000});
    });

    testWidgets('can\'t transfer to the same account', (tester) async {
      await pump(tester, screen());

      await choose(tester, 'To', 'Bank');
      await tester.enterText(field('Amount'), '20000');
      await tapButton(tester, 'Save transfer');

      expect(find.text('Choose a different account.'), findsOneWidget);
      expect(ledger.balanceOf(bank), 500000);
    });

    testWidgets('requires a destination', (tester) async {
      await pump(tester, screen());

      await tester.enterText(field('Amount'), '20000');
      await tapButton(tester, 'Save transfer');

      expect(find.text('Choose an account.'), findsOneWidget);
    });

    testWidgets('between currencies asks for the amount received', (
      tester,
    ) async {
      ledger.createAccount(
        name: 'Dollars',
        type: TrackedAccountType.cash,
        currency: 'USD',
        openingBalanceMinor: 0,
      );
      await pump(tester, screen());

      expect(field('Amount received'), findsNothing);
      await choose(tester, 'To', 'Dollars');
      await tester.enterText(field('Amount sent'), '14500');
      await tester.enterText(field('Amount received'), '10.00');
      await tapButton(tester, 'Save transfer');

      expect(ledger.balanceOf(bank), 485500);
      final dollars = ledger.accounts().firstWhere((a) => a.currency == 'USD');
      expect(dollars.balanceMinor, 1000);
    });

    testWidgets('between currencies, a typed rate works out the amount', (
      tester,
    ) async {
      ledger.createAccount(
        name: 'Dollars',
        type: TrackedAccountType.cash,
        currency: 'USD',
        openingBalanceMinor: 0,
      );
      await pump(tester, screen());

      await choose(tester, 'To', 'Dollars');
      await tester.enterText(field('Amount sent'), '14500');
      await tester.enterText(field('Rate, RWF per USD (optional)'), '1450');
      await tester.pump();
      expect(
        tester.widget<TextFormField>(field('Amount received')).controller!.text,
        '10.00',
      );
      await tester.enterText(field('Fee (optional)'), '100');
      await tapButton(tester, 'Save transfer');

      expect(ledger.balanceOf(bank), 485400);
      final dollars = ledger.accounts().firstWhere((a) => a.currency == 'USD');
      expect(dollars.balanceMinor, 1000);
      final item = ledger.activities(types: {TransactionType.transfer}).first;
      expect(item.conversion!.kind, RateKind.manual);
      expect(item.conversion!.rate.toDecimalString(), '1450');
      expect(item.conversion!.rate.base, 'USD');
    });

    testWidgets('between currencies, shows the rate two amounts make', (
      tester,
    ) async {
      ledger.createAccount(
        name: 'Dollars',
        type: TrackedAccountType.cash,
        currency: 'USD',
        openingBalanceMinor: 0,
      );
      await pump(tester, screen());

      await choose(tester, 'To', 'Dollars');
      await tester.enterText(field('Amount sent'), '14500');
      await tester.enterText(field('Amount received'), '10.00');
      await tester.pump();

      expect(find.text('1 USD = 1,450 RWF'), findsOneWidget);
    });

    testWidgets('repaying a credit card lowers what is owed', (tester) async {
      final card = ledger.createAccount(
        name: 'Visa',
        type: TrackedAccountType.creditCard,
        openingBalanceMinor: 80000,
      );
      await pump(tester, screen());

      await choose(tester, 'To', 'Visa');
      await tester.enterText(field('Amount'), '30000');
      await tapButton(tester, 'Save transfer');

      expect(ledger.balanceOf(card), 50000);
      expect(ledger.balanceOf(bank), 470000);
    });

    testWidgets('one account explains why a transfer isn\'t possible', (
      tester,
    ) async {
      ledger.archiveAccount(bank);
      await pump(tester, TransferScreen(ledger: ledger, now: () => _now));

      expect(find.text('Add another account first.'), findsOneWidget);
    });
  });

  group('transaction details', () {
    late String expense;

    setUp(() {
      expense = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        description: 'Moto',
        categoryId: ledger
            .categories(LedgerAccountKind.expense)
            .firstWhere((c) => c.name == 'Transport')
            .id,
        occurredAt: DateTime(2026, 11, 10),
        idempotencyKey: 'expense',
      );
    });

    Widget screen([String? id]) => TransactionDetailScreen(
      ledger: ledger,
      transactionId: id ?? expense,
      now: () => _now,
    );

    testWidgets('shows what happened and where it came from', (tester) async {
      await pump(tester, screen());

      expect(find.text('Moto'), findsOneWidget);
      expect(find.text('−RWF 5,000'), findsOneWidget);
      expect(find.text('Transport'), findsOneWidget);
      expect(find.byIcon(Icons.directions_car_outlined), findsOneWidget);
      expect(find.text('Wallet'), findsOneWidget);
      expect(find.textContaining('10 Nov 2026, '), findsOneWidget);
      // Saved as an expense, it now reads as a payment.
      expect(find.text('Payment details'), findsOneWidget);
      expect(find.text('Recorded by you'), findsOneWidget);
      // The amount remains fully visible above the evidence at narrow widths.
      final amount = tester.getRect(find.text('−RWF 5,000'));
      final recipient = tester.getRect(find.text('Moto'));
      final category = tester.getRect(find.text('Transport'));
      expect(amount.top, greaterThanOrEqualTo(recipient.top));
      expect(amount.right, greaterThanOrEqualTo(category.right));
      expect(
        tester.getRect(find.text('Recorded by you')).top,
        greaterThan(amount.bottom),
      );
    });

    testWidgets('editing the description keeps the amount', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Edit');
      await tester.enterText(
        find.widgetWithText(TextField, 'Description'),
        'Moto to town',
      );
      await tapButton(tester, 'Save');

      expect(ledger.activityItem(expense).description, 'Moto to town');
      expect(ledger.balanceOf(wallet), 95000);
    });

    testWidgets('changing the category keeps the balance', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Change category');
      await tapButton(tester, 'Health');

      expect(ledger.activityItem(expense).categoryName, 'Health');
      expect(find.byIcon(Icons.medical_services_outlined), findsOneWidget);
      expect(find.byIcon(Icons.directions_car_outlined), findsNothing);
      expect(ledger.balanceOf(wallet), 95000);
    });

    testWidgets('a partial reversal adds a linked correction', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Reverse transaction');
      await tester.enterText(find.byType(TextFormField), '2,000');
      await tapButton(tester, 'Reverse');

      expect(ledger.balanceOf(wallet), 97000);
      expect(find.text('Corrections'), findsOneWidget);
      expect(find.text('RWF 2,000'), findsOneWidget);
      expect(find.text('−RWF 5,000'), findsOneWidget);
      expect(ledger.activityItem(expense).lines, isNotEmpty);
    });

    testWidgets('a reversal can\'t exceed what remains', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Reverse transaction');
      await tester.enterText(find.byType(TextFormField), '5,001');
      await tapButton(tester, 'Reverse');

      expect(find.text('Enter no more than RWF 5,000.'), findsOneWidget);
      expect(ledger.balanceOf(wallet), 95000);
    });

    testWidgets('a full reversal leaves nothing more to correct', (
      tester,
    ) async {
      await pump(tester, screen());

      await tapButton(tester, 'Reverse transaction');
      await tapButton(tester, 'Reverse');

      expect(ledger.balanceOf(wallet), 100000);
      await openMenu(tester);
      expect(find.text('Reverse transaction'), findsNothing);
      expect(find.text('Record a refund'), findsNothing);
      expect(find.text('Change category'), findsOneWidget);
    });

    testWidgets('a refund is recorded as a refund', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Record a refund');
      await tester.enterText(find.byType(TextFormField), '1,000');
      await tapButton(tester, 'Save refund');

      expect(ledger.balanceOf(wallet), 96000);
      expect(ledger.correctionsOf(expense).single.type, TransactionType.refund);
    });

    testWidgets('a transfer has no category to change', (tester) async {
      final id = ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 100,
        idempotencyKey: 'transfer',
      );
      await pump(tester, screen(id));

      expect(find.text('Transfer details'), findsOneWidget);
      expect(find.byIcon(Icons.swap_horiz), findsOneWidget);
      expect(find.text('Bank to Wallet'), findsOneWidget);
      expect(find.text('From account'), findsOneWidget);
      expect(find.text('To account'), findsOneWidget);
      await openMenu(tester);
      expect(find.text('Change category'), findsNothing);
      expect(find.text('Record a refund'), findsNothing);
      expect(find.text('Reverse transaction'), findsOneWidget);
    });

    testWidgets('reversing a transfer shows the amount moved, not zero', (
      tester,
    ) async {
      final id = ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 10000,
        idempotencyKey: 'transfer',
      );
      await pump(tester, screen(id));

      await tapButton(tester, 'Reverse transaction');
      await tapButton(tester, 'Reverse');

      expect(find.textContaining('RWF 0'), findsNothing);
      expect(find.text('RWF 10,000'), findsNWidgets(3));
      expect(ledger.balanceOf(bank), 500000);
      expect(ledger.balanceOf(wallet), 95000);
    });

    testWidgets('shows the tunga reference on every receipt', (tester) async {
      await pump(tester, screen());

      expect(find.text('tunga reference'), findsOneWidget);
      expect(find.text(ledger.activityItem(expense).reference), findsOneWidget);
      expect(find.text('Provider reference'), findsNothing);
    });

    testWidgets('shows the last digits of the account when saved', (
      tester,
    ) async {
      ledger.updateAccount(
        accountId: wallet,
        name: 'Wallet',
        institution: 'MTN MoMo',
        maskedIdentifier: '3783',
      );
      await pump(tester, screen());

      expect(find.text('Wallet •• 3783'), findsOneWidget);
      expect(find.text('Paid from account'), findsOneWidget);
    });

    testWidgets('a payment shows who was paid and adds up its fee', (
      tester,
    ) async {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 50000,
        feeMinor: 250,
        counterpartyName: 'Annette',
        idempotencyKey: 'payment',
      );
      await pump(tester, screen(id));

      expect(find.text('Payment details'), findsOneWidget);
      expect(find.text('Paid to'), findsOneWidget);
      expect(find.text('RWF 50,000'), findsOneWidget);
      expect(find.text('RWF 250'), findsOneWidget);
      expect(find.text('−RWF 50,250'), findsNWidgets(2));
      // The recipient heads the receipt, above the Paid to row.
      expect(find.text('Annette'), findsNWidgets(2));
      // Amounts line up on the right edge of the receipt.
      final amountRight = tester.getTopRight(find.text('RWF 50,000')).dx;
      final totalRight = tester.getTopRight(find.text('RWF 250')).dx;
      expect(amountRight, totalRight);
      expect(amountRight, greaterThan(280));
    });

    testWidgets('reversing a payment with a fee only asks to confirm', (
      tester,
    ) async {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 50000,
        feeMinor: 250,
        counterpartyName: 'Annette',
        idempotencyKey: 'whole',
      );
      await pump(tester, screen(id));

      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reverse transaction'));
      await tester.pumpAndSettle();

      final dialog = find.byType(AlertDialog);
      expect(tester.widget<AlertDialog>(dialog).content, isNull);

      await tester.tap(
        find.descendant(of: dialog, matching: find.text('Reverse')),
      );
      await tester.pumpAndSettle();

      expect(ledger.correctionsOf(id), hasLength(1));
    });

    testWidgets('never shows data tunga does not save', (tester) async {
      await pump(tester, screen());

      for (final label in [
        'Items',
        'Subtotal',
        'Tags',
        'Payment method',
        'Reference ID',
        'Save receipt',
        'Completed',
      ]) {
        expect(find.text(label), findsNothing);
      }
    });

    testWidgets('fits a compact phone', (tester) async {
      await pump(tester, screen(), height: 780);

      expect(tester.takeException(), isNull);
      expect(find.text('Edit'), findsOneWidget);
    });

    testWidgets('fits a compact phone at large text', (tester) async {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 999999999,
        feeMinor: 250,
        counterpartyName: 'A recipient with a long name',
        description: 'A description long enough to need several lines',
        idempotencyKey: 'long',
      );
      await pump(tester, screen(id), textScale: 2, height: 780);

      expect(tester.takeException(), isNull);

      // A label sits above its value, so it keeps the whole width.
      final label = tester.getRect(find.text('Paid to'));
      final value = tester.getRect(
        find.text('A recipient with a long name').last,
      );
      expect(label.bottom, lessThanOrEqualTo(value.top));
    });

    testWidgets('a correction offers no further corrections', (tester) async {
      final reversal = ledger.reverse(
        transactionId: expense,
        idempotencyKey: 'reversal',
      );
      await pump(tester, screen(reversal));

      expect(find.byTooltip('More actions'), findsNothing);
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'receipt remains readable in dark mode at text scale $scale',
        (tester) async {
          TungaColors.use(darkPalette);
          addTearDown(() => TungaColors.use(lightPalette));
          ledger.updateEvidence(
            expense,
            TransactionEvidence.confirmedByMessage,
          );
          await pump(tester, screen(), textScale: scale, height: 780);

          expect(tester.takeException(), isNull);
          expect(
            Theme.of(tester.element(find.byType(Scaffold))).brightness,
            Brightness.dark,
          );
          expect(find.text('−RWF 5,000'), findsOneWidget);
          expect(find.text('Confirmed by message'), findsOneWidget);
          expect(
            find.text(ledger.activityItem(expense).reference),
            findsOneWidget,
          );
          expect(find.text('Edit'), findsOneWidget);
        },
      );
    }
  });

  group('activities', () {
    Widget screen({String? accountId}) =>
        ActivitiesScreen(ledger: ledger, accountId: accountId, now: () => _now);

    setUp(() {
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        description: 'Moto',
        occurredAt: DateTime(2026, 11, 10),
        idempotencyKey: 'a',
      );
      ledger.recordIncome(
        accountId: bank,
        amountMinor: 80000,
        description: 'Pay',
        occurredAt: DateTime(2026, 10, 25),
        idempotencyKey: 'b',
      );
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 3000,
        occurredAt: DateTime(2026, 11, 12),
        idempotencyKey: 'c',
      );
    });

    testWidgets('lists everything, newest first', (tester) async {
      await pump(tester, screen());

      expect(find.text('Moto'), findsOneWidget);
      expect(find.text('Pay'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Moto')).dy,
        lessThan(tester.getTopLeft(find.text('Pay')).dy),
      );
    });

    testWidgets('a transfer shows no sign across all accounts', (tester) async {
      await pump(tester, screen());

      expect(find.text('Bank to Wallet'), findsOneWidget);
      expect(find.text('RWF 3,000'), findsOneWidget);
    });

    testWidgets('filtered to an account, a transfer shows its side', (
      tester,
    ) async {
      await pump(tester, screen(accountId: wallet));

      expect(find.text('+RWF 3,000'), findsOneWidget);
      expect(find.text('Pay'), findsNothing);
    });

    testWidgets('search narrows the list', (tester) async {
      await pump(tester, screen());

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Search'), 'moto');
      await tester.pumpAndSettle();

      expect(find.text('Moto'), findsOneWidget);
      expect(find.text('Pay'), findsNothing);
    });

    testWidgets('explains an empty result', (tester) async {
      await pump(tester, screen());

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Search'), 'xyz');
      await tester.pumpAndSettle();

      expect(find.text('No transactions match these filters.'), findsOneWidget);
    });

    testWidgets('type and period filters apply', (tester) async {
      await pump(tester, screen());

      await tester.ensureVisible(find.text('Income'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      expect(find.text('Pay'), findsOneWidget);
      expect(find.text('Moto'), findsNothing);

      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Pay'), findsNothing);
    });

    testWidgets('payments and older expenses share one filter', (tester) async {
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 111,
        counterpartyName: 'Annette',
        idempotencyKey: 'filter-payment',
      );
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 222,
        description: 'Old expense',
        idempotencyKey: 'filter-expense',
      );
      await pump(tester, screen());

      await tester.tap(find.text('Payments'));
      await tester.pumpAndSettle();

      expect(find.text('Annette'), findsOneWidget);
      expect(find.text('Old expense'), findsOneWidget);
    });

    testWidgets('groups by day and shows when, with where it came from', (
      tester,
    ) async {
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 700,
        description: 'Today item',
        occurredAt: _now,
        idempotencyKey: 'today',
      );
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 800,
        description: 'Yesterday item',
        occurredAt: _now.subtract(const Duration(days: 1)),
        idempotencyKey: 'yesterday',
      );
      await pump(tester, screen());

      expect(find.text('TODAY'), findsOneWidget);
      expect(find.text('YESTERDAY'), findsOneWidget);
      expect(find.text('EARLIER'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Today item')).dy,
        lessThan(tester.getTopLeft(find.text('YESTERDAY')).dy),
      );
      expect(find.text('Recorded by you'), findsWidgets);
      expect(find.text('Completed'), findsNothing);
    });

    testWidgets('today and yesterday show what was spent on them', (
      tester,
    ) async {
      for (final (key, amount, at) in [
        ('lunch', 1000, _now),
        ('bus', 500, _now.subtract(const Duration(hours: 2))),
        ('market', 2000, _now.subtract(const Duration(days: 1))),
      ]) {
        ledger.recordExpense(
          accountId: wallet,
          amountMinor: amount,
          description: key,
          occurredAt: at,
          idempotencyKey: key,
        );
      }
      // Money in isn't spending.
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 9000,
        description: 'Salary',
        occurredAt: _now,
        idempotencyKey: 'salary',
      );
      await pump(tester, screen());

      expect(find.text('Spent RWF 1,500'), findsOneWidget);
      expect(find.text('Spent RWF 2,000'), findsOneWidget);
      expect(
        tester.getCenter(find.text('Spent RWF 1,500')).dy,
        moreOrLessEquals(tester.getCenter(find.text('TODAY')).dy, epsilon: 2),
      );
      // Earlier is many days, so it has no one day's total.
      expect(find.textContaining('Spent RWF'), findsNWidgets(2));
    });

    testWidgets('search stays hidden until asked for, and clears on closing', (
      tester,
    ) async {
      await pump(tester, screen());
      expect(find.byType(TextField), findsNothing);

      await tester.tap(find.byTooltip('Search'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'moto');
      await tester.pumpAndSettle();
      expect(find.text('Pay'), findsNothing);

      await tester.tap(find.byTooltip('Close search'));
      await tester.pumpAndSettle();

      expect(find.byType(TextField), findsNothing);
      expect(find.text('Pay'), findsOneWidget);
    });

    testWidgets('the totals show this month, even with everything listed', (
      tester,
    ) async {
      await pump(tester, screen());

      expect(find.text('Spent this month'), findsOneWidget);
      expect(find.text('Received this month'), findsOneWidget);
      // Only the 5,000 moto counts: the transfer stays within own accounts.
      expect(find.text('RWF 5,000'), findsWidgets);
      expect(find.text('RWF 0'), findsOneWidget);
      expect(
        tester.widget<Text>(find.text('RWF 0')).style?.color,
        TungaColors.positive,
      );
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Text &&
              widget.data == 'RWF 5,000' &&
              widget.style?.color == TungaColors.text,
        ),
        findsOneWidget,
      );
    });

    testWidgets('account filter can widen to all accounts', (tester) async {
      await pump(tester, screen(accountId: wallet));
      expect(find.text('Pay'), findsNothing);

      await tester.tap(find.byTooltip('Filters'));
      await tester.pumpAndSettle();
      await choose(tester, 'Account', 'All accounts');
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();

      expect(find.text('Pay'), findsOneWidget);
    });

    testWidgets('opens a transaction and reflects a change on return', (
      tester,
    ) async {
      await pump(tester, screen());

      await tester.tap(find.text('Moto'));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Reverse transaction');
      await tapButton(tester, 'Reverse');
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('Reversal'), findsOneWidget);
    });

    testWidgets('shows more when there are many', (tester) async {
      for (var i = 0; i < 60; i++) {
        ledger.recordExpense(
          accountId: wallet,
          amountMinor: 1,
          description: 'Item $i',
          occurredAt: DateTime(2026, 1, 1),
          idempotencyKey: 'many-$i',
        );
      }
      await pump(tester, screen(), height: 800);

      await tester.scrollUntilVisible(
        find.text('Load more'),
        500,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Load more'));
      await tester.pumpAndSettle();

      expect(find.text('Load more'), findsNothing);
    });

    testWidgets('fits a compact phone at large text', (tester) async {
      await pump(tester, screen(), textScale: 2, height: 780);

      expect(tester.takeException(), isNull);
    });
  });

  group('from the account screen', () {
    Widget screen() =>
        AccountDetailScreen(ledger: ledger, accountId: wallet, now: () => _now);

    testWidgets('adding a transaction updates the balance and totals', (
      tester,
    ) async {
      await pump(tester, screen());

      await tapButton(tester, 'Record');
      await tester.enterText(field('Amount'), '5,000');
      await tester.enterText(field('Paid to'), 'Shop');
      await tapButton(tester, 'Save transaction');

      expect(find.text('95,000'), findsOneWidget);
      expect(find.text('RWF 5,000'), findsOneWidget);
      expect(find.text('−RWF 5,000'), findsOneWidget);
    });

    testWidgets('transfer starts from this account', (tester) async {
      await pump(tester, screen());

      await tapButton(tester, 'Transfer');
      await choose(tester, 'To', 'Bank');
      await tester.enterText(field('Amount'), '1000');
      await tapButton(tester, 'Save transfer');

      expect(ledger.balanceOf(wallet), 99000);
      expect(find.text('To Bank'), findsOneWidget);
    });

    testWidgets('see all opens Activities for this account', (tester) async {
      ledger.recordIncome(
        accountId: bank,
        amountMinor: 80000,
        description: 'Other account',
        idempotencyKey: 'other',
      );
      await pump(tester, screen());

      await tapButton(tester, 'See all');

      expect(find.text('Activity'), findsOneWidget);
      expect(find.text('Other account'), findsNothing);
      expect(find.text('Opening balance'), findsOneWidget);
    });

    testWidgets('recent activity shows the latest five', (tester) async {
      for (var i = 0; i < 8; i++) {
        ledger.recordExpense(
          accountId: wallet,
          amountMinor: 1,
          description: 'Item $i',
          occurredAt: DateTime(2026, 11, i + 2),
          idempotencyKey: 'item-$i',
        );
      }
      await pump(tester, screen());

      expect(find.text('Item 7'), findsOneWidget);
      expect(find.text('Item 3'), findsOneWidget);
      expect(find.text('Item 2'), findsNothing);
    });
  });
}
