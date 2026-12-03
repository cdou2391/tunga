import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/discovery/suggestions.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/onboarding/onboarding_screen.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/plan_form_screen.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

/// Approving, during setup, what was found in the texts. Made-up figures.
void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  // Midday in Rwanda on 20 Nov 2026.
  final now = DateTime.utc(2026, 11, 20, 10);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 10000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  /// A salary on the 25th, internet on the 5th, and Test Jess paid three
  /// times.
  void recordRegulars() {
    for (final month in [7, 8, 9, 10]) {
      ledger.recordFromMessage(
        toAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 500000,
        idempotencyKey: 'message:salary:$month',
        occurredAt: DateTime.utc(2026, month, 25, 9),
        counterpartyName: 'Test Employer',
      );
      ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 35000,
        idempotencyKey: 'message:internet:$month',
        occurredAt: DateTime.utc(2026, month, 5, 9),
        counterpartyName: 'Test Internet',
      );
    }
    for (var i = 1; i <= 3; i++) {
      ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 5000,
        idempotencyKey: 'message:jess:$i',
        occurredAt: now.subtract(Duration(days: i * 5)),
        counterpartyName: 'Test Jess',
        counterpartyIdentifier: '0788123456',
      );
    }
  }

  List<Suggestion> found() =>
      findSuggestions(ledger, now: now, currency: 'RWF');

  Suggestion foundKind(SuggestionKind kind) =>
      found().firstWhere((s) => s.kind == kind);

  group('adding straight from the records', () {
    setUp(recordRegulars);

    test('income becomes a monthly plan from its next usual day', () {
      addSuggestion(
        ledger,
        foundKind(SuggestionKind.planIncome),
        now: () => now,
      );

      final plan = ledger.plans.plans().single;
      expect(plan.title, 'Test Employer');
      expect(plan.direction, PlanDirection.income);
      expect(plan.schedules.single.amountMinor, 500000);
      expect(plan.schedules.single.repeat, Repeat.monthly);
      expect(plan.schedules.single.startsOn, DateTime.utc(2026, 11, 25));
      expect(
        found().where((s) => s.kind == SuggestionKind.planIncome),
        isEmpty,
      );
    });

    test('a payment becomes a monthly plan, settling its suggestion', () {
      final internet = foundKind(SuggestionKind.planPayment);
      addSuggestion(ledger, internet, now: () => now);

      final plan = ledger.plans.plans().single;
      expect(plan.direction, PlanDirection.payment);
      expect(plan.schedules.single.startsOn, DateTime.utc(2026, 12, 5));
      expect(ledger.discovery.isOpen(internet.key), isFalse);
    });

    test('a person is saved, with their past payments linked', () {
      addSuggestion(
        ledger,
        foundKind(SuggestionKind.saveRecipient),
        now: () => now,
      );

      final jess = ledger.beneficiaries.active().single;
      expect(jess.displayName, 'Test Jess');
      expect(ledger.beneficiaries.unsavedOftenPaid(), isEmpty);
    });
  });

  Future<void> pump(WidgetTester tester, VoidCallback onDone) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: FoundInTextsScreen(
            ledger: ledger,
            found: found(),
            onDone: onDone,
            now: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('income, payments and people each get a screen, all ticked', (
    tester,
  ) async {
    recordRegulars();
    var done = false;
    await pump(tester, () => done = true);

    expect(find.text('Your regular\nincome.'), findsOneWidget);
    expect(find.text('About RWF 500,000 · around the 25th'), findsOneWidget);
    await tester.tap(find.text('Add 1 plan'));
    await tester.pumpAndSettle();

    expect(find.text('Your regular\npayments.'), findsOneWidget);
    await tester.tap(find.text('Add 1 plan'));
    await tester.pumpAndSettle();

    expect(find.text('People you\npay often.'), findsOneWidget);
    expect(find.text('+250 788 123 456 · paid 3 times lately'), findsOneWidget);
    await tester.tap(find.text('Save 1 person'));
    await tester.pumpAndSettle();

    expect(done, isTrue);
    expect(ledger.plans.plans(), hasLength(2));
    expect(ledger.beneficiaries.active(), hasLength(1));
  });

  testWidgets('unticked or put off, they\'re left for Home to suggest', (
    tester,
  ) async {
    recordRegulars();
    await pump(tester, () {});

    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    final add = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(add.onPressed, isNull);
    expect(find.text('Add 0 plans'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    expect(find.text('Your regular\npayments.'), findsOneWidget);
    expect(ledger.plans.plans(), isEmpty);
    final income = foundKind(SuggestionKind.planIncome);
    expect(ledger.discovery.isOpen(income.key), isTrue);
  });

  testWidgets('tapping one opens its form, filled in, to change first', (
    tester,
  ) async {
    recordRegulars();
    await pump(tester, () {});

    await tester.tap(find.text('Test Employer'));
    await tester.pumpAndSettle();

    expect(find.byType(PlanFormScreen), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Test Employer'), findsOneWidget);
  });
}
