import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/budgets/budget_detail_screen.dart';
import 'package:tunga/budgets/budget_form_screen.dart';
import 'package:tunga/budgets/budget_types.dart';
import 'package:tunga/budgets/budgets_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/activities_screen.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

const _groceries = 'category:food';
const _restaurants = 'category:restaurants';
const _utilities = 'category:utilities';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late FakePrivacyStore privacy;
  late String wallet;
  final now = DateTime(2026, 11, 14, 10);
  var keys = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    privacy = FakePrivacyStore();
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 2000000,
      openedAt: DateTime(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  void pay(int amount, String? categoryId, {String to = 'Test Shop'}) =>
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: amount,
        categoryId: categoryId,
        counterpartyName: to,
        occurredAt: DateTime(2026, 11, 10, 12),
        idempotencyKey: 'pay:${keys++}',
      );

  String food({
    BudgetKind kind = BudgetKind.discretionary,
    int amount = 200000,
  }) => ledger.budgets.create(
    name: 'Food',
    currency: 'RWF',
    amountMinor: amount,
    categoryIds: [_groceries, _restaurants],
    kind: kind,
  );

  Future<void> pump(
    WidgetTester tester,
    Widget screen, {
    Size size = const Size(400, 1400),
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
          child: screen,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Widget list() =>
      BudgetsScreen(ledger: ledger, privacyStore: privacy, now: () => now);

  group('the list', () {
    testWidgets('starts empty, and a budget can be created', (tester) async {
      await pump(tester, list());
      expect(find.text('Give your money limits'), findsOneWidget);

      await tap(tester, find.text('Create budget'));
      expect(find.byType(BudgetFormScreen), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Food',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Limit each cycle'),
        '200000',
      );
      await tap(tester, find.text('Essential'));
      await tap(tester, find.byKey(const ValueKey('category-$_groceries')));
      await tap(tester, find.byKey(const ValueKey('category-$_restaurants')));
      await tap(tester, find.widgetWithText(FilledButton, 'Create budget'));

      final budget = ledger.budgets.budgets().single;
      expect(budget.name, 'Food');
      expect(budget.kind, BudgetKind.essential);
      expect(budget.amountMinor, 200000);
      expect(budget.categoryIds, unorderedEquals([_groceries, _restaurants]));
      expect(find.text('ESSENTIAL'), findsOneWidget);
      expect(find.text('RWF 0 of RWF 200,000'), findsOneWidget);
      expect(find.text('RWF 200,000 left'), findsOneWidget);
    });

    testWidgets('a category is needed', (tester) async {
      await pump(
        tester,
        BudgetFormScreen(ledger: ledger, privacyStore: privacy),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Food',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Limit each cycle'),
        '1000',
      );
      await tap(tester, find.widgetWithText(FilledButton, 'Create budget'));

      expect(find.text('Choose at least one category.'), findsOneWidget);
      expect(ledger.budgets.budgets(), isEmpty);
    });

    testWidgets('shows each budget, what it has left, and what is outside', (
      tester,
    ) async {
      food(kind: BudgetKind.essential);
      ledger.budgets.create(
        name: 'Fun',
        currency: 'RWF',
        amountMinor: 10000,
        categoryIds: ['category:entertainment'],
      );
      pay(30000, _groceries);
      pay(15000, 'category:entertainment');
      pay(9000, _utilities);
      pay(4000, null);
      await pump(tester, list());

      expect(find.text('November 2026'), findsOneWidget);
      expect(find.text('1 – 30 Nov'), findsOneWidget);
      expect(find.text('RWF 45,000'), findsOneWidget);
      expect(find.text('Of RWF 210,000 budgeted'), findsOneWidget);
      expect(find.text('ESSENTIAL'), findsOneWidget);
      expect(find.text('DISCRETIONARY'), findsOneWidget);
      expect(find.text('RWF 30,000 of RWF 200,000'), findsOneWidget);
      expect(find.text('15%'), findsOneWidget);
      expect(find.text('RWF 5,000 over'), findsOneWidget);
      expect(find.text('OUTSIDE BUDGETS'), findsOneWidget);
      expect(find.text('Other utilities'), findsOneWidget);
      expect(find.text('Uncategorized'), findsOneWidget);

      await tap(tester, find.text('Other utilities'));
      expect(find.byType(ActivitiesScreen), findsOneWidget);
    });

    testWidgets('earlier cycles, never later than this one', (tester) async {
      food();
      await pump(tester, list());

      final later = find.widgetWithIcon(IconButton, Icons.chevron_right);
      expect(tester.widget<IconButton>(later).onPressed, isNull);
      await tap(tester, find.byTooltip('Earlier cycle'));

      expect(find.text('October 2026'), findsOneWidget);
      expect(find.text('No budgets in this cycle.'), findsOneWidget);
      await tap(tester, later);
      expect(find.text('November 2026'), findsOneWidget);
    });

    testWidgets('hidden amounts stay hidden; shares still show', (
      tester,
    ) async {
      privacy.hidden = true;
      food();
      pay(30000, _groceries);
      await pump(tester, list());

      expect(find.textContaining('30,000'), findsNothing);
      expect(find.textContaining('200,000'), findsNothing);
      expect(find.text('15%'), findsOneWidget);
    });
  });

  group('the form', () {
    testWidgets('moving a category from another budget asks first', (
      tester,
    ) async {
      final first = food();
      await pump(
        tester,
        BudgetFormScreen(ledger: ledger, privacyStore: privacy),
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Name'),
        'Groceries',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Limit each cycle'),
        '100000',
      );
      expect(find.text('Groceries · in Food'), findsOneWidget);

      await tap(tester, find.byKey(const ValueKey('category-$_groceries')));
      expect(find.text('Move Groceries to this budget?'), findsOneWidget);
      await tap(tester, find.text('Move'));
      await tap(tester, find.widgetWithText(FilledButton, 'Create budget'));

      expect(ledger.budgets.budget(first).categoryIds, [_restaurants]);
      expect(
        ledger.budgets
            .budgets()
            .firstWhere((b) => b.name == 'Groceries')
            .categoryIds,
        [_groceries],
      );
    });

    testWidgets('editing changes the usual limit and categories', (
      tester,
    ) async {
      final id = food();
      await pump(
        tester,
        BudgetFormScreen(ledger: ledger, budgetId: id, privacyStore: privacy),
      );

      expect(find.text('200,000'), findsOneWidget);
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Usual limit'),
        '250000',
      );
      await tap(tester, find.byKey(const ValueKey('category-$_restaurants')));
      await tap(tester, find.widgetWithText(FilledButton, 'Save changes'));

      final budget = ledger.budgets.budget(id);
      expect(budget.amountMinor, 250000);
      expect(budget.categoryIds, [_groceries]);
    });
  });

  group('one budget', () {
    Widget detail(String id) => BudgetDetailScreen(
      ledger: ledger,
      budgetId: id,
      privacyStore: privacy,
      now: () => now,
    );

    testWidgets('by category, with its transactions', (tester) async {
      final id = food();
      pay(30000, _groceries, to: 'Test Market');
      pay(5000, _restaurants, to: 'Test Cafe');
      pay(9000, _utilities, to: 'Test Power');
      await pump(tester, detail(id));

      expect(find.text('RWF 35,000'), findsOneWidget);
      expect(find.text('Of RWF 200,000'), findsOneWidget);
      expect(find.text('RWF 165,000 left · 18%'), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);
      expect(find.text('RWF 30,000'), findsOneWidget);

      await tap(tester, find.text('See transactions'));
      expect(find.byType(ActivitiesScreen), findsOneWidget);
      expect(find.text('Groceries – Test Market'), findsOneWidget);
      expect(
        find.text('Fast food and restaurants – Test Cafe'),
        findsOneWidget,
      );
      expect(find.textContaining('Test Power'), findsNothing);
    });

    testWidgets('a limit for this cycle only', (tester) async {
      final id = food();
      await pump(tester, detail(id));

      await tap(tester, find.byTooltip('Budget options'));
      await tap(tester, find.text('Limit for this cycle'));
      await tester.enterText(find.byType(TextFormField), '300000');
      await tap(tester, find.text('Save'));

      expect(find.text('Of RWF 300,000 · set for this cycle'), findsOneWidget);
      expect(ledger.budgets.budget(id).amountMinor, 200000);
    });

    testWidgets('a planned payment can be included and removed', (
      tester,
    ) async {
      final id = food(kind: BudgetKind.essential);
      ledger.plans.add(
        title: 'Market day',
        amountMinor: 20000,
        firstDueOn: DateTime(2026, 11, 20),
        categoryId: _groceries,
      );
      await pump(tester, detail(id));

      await tap(tester, find.text('Include a planned payment'));
      await tap(tester, find.text('Market day'));
      expect(ledger.budgets.budget(id).planIds, hasLength(1));
      expect(find.text('Market day'), findsOneWidget);

      await tap(tester, find.byTooltip('Remove from budget'));
      expect(ledger.budgets.budget(id).planIds, isEmpty);
    });

    testWidgets('stopping one made this cycle removes it', (tester) async {
      final id = food();
      await pump(tester, list());
      await tap(tester, find.text('Food'));
      await tap(tester, find.byTooltip('Budget options'));
      await tap(tester, find.text('Stop budget'));
      await tap(tester, find.text('Stop'));

      expect(find.byType(BudgetsScreen), findsOneWidget);
      expect(() => ledger.budgets.budget(id), throwsA(isA<BudgetException>()));
    });
  });

  testWidgets('fits a narrow phone at large text', (tester) async {
    final id = food(kind: BudgetKind.essential);
    pay(250000, _groceries);
    pay(9000, _utilities);
    for (final screen in [
      list(),
      detail(ledger, id, privacy, now),
      BudgetFormScreen(ledger: ledger, budgetId: id, privacyStore: privacy),
    ]) {
      await pump(tester, screen, size: const Size(320, 2400), textScale: 2);
      expect(tester.takeException(), isNull);
    }
  });

  group('found in the records', () {
    void paidIn(int month, int amount, String categoryId) =>
        ledger.recordManualPayment(
          accountId: wallet,
          amountMinor: amount,
          categoryId: categoryId,
          counterpartyName: 'Test Shop',
          occurredAt: DateTime(2026, month, 10, 12),
          idempotencyKey: 'pay:${keys++}',
        );

    testWidgets('usual spending is offered as a budget, filled in', (
      tester,
    ) async {
      for (final (month, amount) in [(8, 90000), (9, 120000), (10, 150000)]) {
        paidIn(month, amount, _groceries);
      }
      await pump(tester, list());

      expect(find.text('Found in your records'), findsOneWidget);
      expect(find.text('Groceries'), findsOneWidget);
      expect(
        find.text('About RWF 120,000 a month, over the last 3 months'),
        findsOneWidget,
      );

      await tap(tester, find.text('Set a limit'));
      expect(find.byType(BudgetFormScreen), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Groceries'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '120,000'), findsOneWidget);
    });

    testWidgets('nothing is offered without a whole month', (tester) async {
      await pump(tester, list());
      expect(find.text('Give your money limits'), findsOneWidget);
      expect(find.text('Found in your records'), findsNothing);
    });
  });
}

Widget detail(
  Ledger ledger,
  String id,
  FakePrivacyStore privacy,
  DateTime now,
) => BudgetDetailScreen(
  ledger: ledger,
  budgetId: id,
  privacyStore: privacy,
  now: () => now,
);
