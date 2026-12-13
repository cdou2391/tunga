import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/budgets/budget_types.dart';
import 'package:tunga/budgets/budgets_screen.dart';
import 'package:tunga/insights/insights_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late FakePrivacyStore privacy;
  late String bank;
  // Ten days left in November, today included.
  final now = DateTime(2026, 11, 21, 10);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    privacy = FakePrivacyStore();
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 600000,
      openedAt: DateTime(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  /// Rent 150,000 due, essential Housing 180,000 with it, a 50,000 cushion:
  /// 600,000 − 150,000 − 30,000 − 50,000 = 370,000, 37,000 a day.
  void setUpPlans({bool cushion = true}) {
    final rent = ledger.plans.add(
      title: 'Rent',
      amountMinor: 150000,
      firstDueOn: DateTime(2026, 11, 25),
      categoryId: 'category:housing',
    );
    final housing = ledger.budgets.create(
      name: 'Housing',
      currency: 'RWF',
      amountMinor: 180000,
      categoryIds: ['category:housing'],
      kind: BudgetKind.essential,
    );
    ledger.budgets.includePlan(housing, rent);
    if (cushion) ledger.cushions.set('RWF', 50000);
  }

  Future<void> open(
    WidgetTester tester, {
    Size size = const Size(400, 1800),
    double textScale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: InsightsScreen(
            ledger: ledger,
            privacyStore: privacy,
            now: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('To spend'));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets("shows what's safe to spend, a day's share, and how", (
    tester,
  ) async {
    setUpPlans();
    await open(tester);

    expect(find.text('SAFE TO SPEND'), findsOneWidget);
    expect(find.text('RWF 37,000 for today'), findsOneWidget);
    expect(find.text('Nothing spent from it yet today'), findsOneWidget);
    expect(find.text('until 30 Nov · 10 days'), findsOneWidget);
    expect(find.text('Provisional'), findsNothing);
    expect(find.text('Not set'), findsNothing);

    // Where the recorded money goes: a bar and what each part is.
    expect(find.text('of RWF 600,000 recorded'), findsOneWidget);
    expect(tester.getSize(find.byKey(const ValueKey('split-0'))).height, 10);
    for (final part in [
      'Safe to spend',
      'Essential budgets',
      'Safety cushion',
      'Planned and goals',
    ]) {
      expect(find.text(part), findsOneWidget, reason: part);
    }
    expect(find.text('RWF 370,000'), findsOneWidget);

    // How it adds up opens under it.
    expect(find.text('Less planned payments'), findsNothing);
    await tap(tester, find.text('How it adds up'));
    expect(find.text('RWF 600,000'), findsOneWidget);
    expect(find.text('− RWF 150,000'), findsOneWidget);
    expect(find.text('− RWF 30,000'), findsNWidgets(1));
    expect(find.text('− RWF 50,000'), findsOneWidget);
    // No list of budgets, and no notes, on the tab.
    expect(find.text('Housing'), findsNothing);
    expect(find.text('WORTH KNOWING'), findsNothing);
  });

  testWidgets('without a cushion it says provisional, until one is set', (
    tester,
  ) async {
    setUpPlans(cushion: false);
    await open(tester);

    expect(find.text('Provisional'), findsOneWidget);
    await tap(tester, find.text('Not set'));
    expect(find.text('Safety cushion in RWF'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), '0');
    await tap(tester, find.text('Save'));

    expect(ledger.cushions.of('RWF'), 0);
    expect(find.text('Provisional'), findsNothing);
    expect(find.text('Not set'), findsNothing);
  });

  testWidgets('more set aside than recorded shows what is short', (
    tester,
  ) async {
    ledger.plans.add(
      title: 'School fees',
      amountMinor: 700000,
      firstDueOn: DateTime(2026, 11, 28),
    );
    ledger.cushions.set('RWF', 0);
    await open(tester);

    expect(find.text('RWF 100,000 short'), findsOneWidget);
    expect(
      find.text('RWF 700,000 planned · RWF 600,000 recorded'),
      findsOneWidget,
    );
    expect(find.textContaining('a day'), findsNothing);

    await tap(tester, find.text('RWF 100,000 short'));
    expect(find.text('− RWF 100,000'), findsOneWidget);
  });

  testWidgets('hidden amounts stay hidden; days still show', (tester) async {
    privacy.hidden = true;
    setUpPlans();
    await open(tester);

    expect(find.textContaining('370,000'), findsNothing);
    expect(find.textContaining('600,000'), findsNothing);
    expect(find.textContaining('37,000'), findsNothing);
    expect(find.text('until 30 Nov · 10 days'), findsOneWidget);
  });

  testWidgets('lines lead to planned payments and budgets', (tester) async {
    setUpPlans();
    await open(tester);
    await tap(tester, find.text('How it adds up'));

    await tap(tester, find.text('Less planned payments'));
    expect(find.byType(PlannedPaymentsScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, find.text('Less essential budgets'));
    expect(find.byType(BudgetsScreen), findsOneWidget);
  });

  testWidgets('the parts lead where they come from', (tester) async {
    setUpPlans();
    await open(tester);

    await tap(tester, find.text('Planned and goals'));
    expect(find.byType(PlannedPaymentsScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, find.text('Essential budgets'));
    expect(find.byType(BudgetsScreen), findsOneWidget);
  });

  testWidgets('a missing rate shows no figure, and says why', (tester) async {
    setUpPlans();
    final card = ledger.createAccount(
      name: 'Card',
      type: TrackedAccountType.prepaidCard,
      currency: 'USD',
      openingBalanceMinor: 10000,
      openedAt: DateTime(2026, 1, 1),
    );
    ledger.recordManualPayment(
      accountId: card,
      amountMinor: 500,
      categoryId: 'category:housing',
      counterpartyName: 'Test Shop',
      occurredAt: DateTime(2026, 11, 20),
      idempotencyKey: 'pay:1',
    );
    await open(tester);

    expect(find.text('Needs an exchange rate.'), findsOneWidget);
    // USD is worked out on its own.
    expect(find.text('USD 95.00'), findsWidgets);
  });

  testWidgets('with no account to spend from, it says what to add', (
    tester,
  ) async {
    ledger.archiveAccount(bank);
    ledger.createAccount(
      name: 'Savings',
      type: TrackedAccountType.savings,
      institution: 'Made up',
      openingBalanceMinor: 1000,
      openedAt: DateTime(2026, 1, 1),
    );
    await open(tester);

    expect(
      find.textContaining('Add an account you spend from'),
      findsOneWidget,
    );
  });

  testWidgets('fits a narrow phone at large text', (tester) async {
    setUpPlans(cushion: false);
    await open(tester, size: const Size(320, 3000), textScale: 2);
    await tap(tester, find.text("How it's worked out"));

    expect(tester.takeException(), isNull);
    expect(find.textContaining('never stops a payment'), findsOneWidget);
  });
}
