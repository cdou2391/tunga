import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/insights/progress.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/plan_form_screen.dart';
import 'package:tunga/planned/planned_labels.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

void main() {
  group('upgrading to bills and subscriptions', () {
    late TestDatabase database;

    setUp(() => database = TestDatabase());
    tearDown(() => database.dispose());

    test('classifies only what it can be sure of and changes no amount', () {
      // The version before, with made-up plans.
      database.db.close();
      File(database.path).deleteSync();
      database.db = openAppDatabase(
        path: database.path,
        keyHex: testKey,
        migrations: appMigrations.take(36).toList(),
      );
      const at = '2026-11-01T00:00:00Z';
      for (final (id, kind, title, direction) in [
        ('netflix', 'RECURRING', 'Netflix premium', 'OUT'),
        ('netflix-once', 'ONE_TIME', 'Netflix', 'OUT'),
        ('wasac', 'RECURRING', 'WASAC', 'OUT'),
        ('mention', 'RECURRING', 'My Spotify', 'OUT'),
        ('rent', 'RECURRING', 'Rent', 'OUT'),
        ('salary', 'RECURRING', 'Netflix salary', 'IN'),
      ]) {
        database.db.execute(
          'INSERT INTO planned_payments (id, kind, title, currency, status, '
          "created_at, updated_at, direction) VALUES (?, ?, ?, 'RWF', "
          "'ACTIVE', ?, ?, ?)",
          [id, kind, title, at, at, direction],
        );
        database.db.execute(
          'INSERT INTO planned_schedules (plan_id, starts_on, repeat, '
          "amount_minor, created_at) VALUES (?, '2026-11-20', ?, 12345, ?)",
          [id, kind == 'ONE_TIME' ? 'ONCE' : 'MONTHLY', at],
        );
      }
      database.reopen();

      final ledger = Ledger(database.db);
      final plans = {for (final plan in ledger.plans.plans()) plan.id: plan};
      expect(plans['netflix']!.type, PlannedType.subscription);
      expect(plans['netflix']!.brandId, 'brand:netflix');
      // Once isn't a subscription, whatever it's called.
      expect(plans['netflix-once']!.type, PlannedType.bill);
      expect(plans['netflix-once']!.brandId, 'brand:netflix');
      expect(plans['wasac']!.type, PlannedType.bill);
      expect(plans['wasac']!.brandId, 'brand:wasac');
      // A name that only mentions a brand isn't sure enough.
      expect(plans['mention']!.type, PlannedType.bill);
      expect(plans['mention']!.brandId, isNull);
      expect(plans['rent']!.type, PlannedType.bill);
      expect(plans['rent']!.brandId, isNull);
      // Income is neither.
      expect(plans['salary']!.type, isNull);
      expect(plans['salary']!.brandId, isNull);
      for (final plan in plans.values) {
        expect(plan.schedule.amountMinor, 12345);
        expect(plan.schedule.every, 1);
        expect(plan.amountIsEstimate, isFalse);
      }
    });
  });

  group('every few weeks, months or years', () {
    test('due dates step by that many', () {
      final first = calendarDay(2026, 1, 31);
      expect(
        [
          for (var i = 0; i < 4; i++)
            nthDueDate(first, Repeat.monthly, i, every: 3),
        ],
        [
          calendarDay(2026, 1, 31),
          calendarDay(2026, 4, 30),
          calendarDay(2026, 7, 31),
          calendarDay(2026, 10, 31),
        ],
      );
      expect(
        dueDatesBetween(
          first: calendarDay(2026, 1, 1),
          repeat: Repeat.weekly,
          every: 2,
          from: calendarDay(2026, 1, 10),
          to: calendarDay(2026, 2, 1),
        ).toList(),
        [calendarDay(2026, 1, 15), calendarDay(2026, 1, 29)],
      );
    });

    test('are labelled as people say them', () {
      expect(repeatLabel(Repeat.monthly, 1), 'Monthly');
      expect(repeatLabel(Repeat.monthly, 3), 'Quarterly');
      expect(repeatLabel(Repeat.weekly, 2), 'Every 2 weeks');
      expect(repeatPhrase(Repeat.yearly, 1), 'Every year');
      expect(repeatPhrase(Repeat.monthly, 6), 'Every 6 months');
    });

    test('a quarterly plan falls due every third month, and is kept', () {
      final database = TestDatabase();
      addTearDown(database.dispose);
      final ledger = Ledger(
        database.db,
        now: () => DateTime.utc(2026, 11, 13, 10),
      );
      final id = ledger.plans.add(
        title: 'Insurance',
        amountMinor: 90000,
        firstDueOn: calendarDay(2026, 11, 20),
        repeat: Repeat.monthly,
        every: 3,
        amountIsEstimate: true,
      );
      final due = [
        for (final occurrence in ledger.plans.occurrences(
          from: calendarDay(2026, 11, 1),
          to: calendarDay(2027, 6, 30),
          planId: id,
        ))
          occurrence.dueOn,
      ];
      expect(due, [
        calendarDay(2026, 11, 20),
        calendarDay(2027, 2, 20),
        calendarDay(2027, 5, 20),
      ]);
      database.reopen();
      final plan = Ledger(database.db).plans.plan(id);
      expect(plan.schedule.every, 3);
      expect(plan.amountIsEstimate, isTrue);
      expect(plan.type, PlannedType.bill);
    });

    test('Insights counts a quarterly plan as a third a month', () {
      final database = TestDatabase();
      addTearDown(database.dispose);
      final now = DateTime.utc(2026, 11, 13, 10);
      final ledger = Ledger(database.db, now: () => now);
      ledger.plans.add(
        title: 'Insurance',
        amountMinor: 90000,
        firstDueOn: calendarDay(2026, 11, 20),
        repeat: Repeat.monthly,
        every: 3,
      );
      final progress = loadProgress(
        ledger: ledger,
        now: now,
        currency: 'RWF',
        firstTransactionAt: null,
      );
      expect(progress.recurringMonthly, 30000);
    });

    test('a count of none or over 99 is refused', () {
      final database = TestDatabase();
      addTearDown(database.dispose);
      final ledger = Ledger(database.db);
      for (final every in [0, 100]) {
        expect(
          () => ledger.plans.add(
            title: 'Gym',
            amountMinor: 1000,
            firstDueOn: calendarDay(2026, 11, 20),
            repeat: Repeat.monthly,
            every: every,
          ),
          throwsA(isA<PlannedException>()),
        );
      }
    });

    test('changing a plan keeps its brand unless it is cleared', () {
      final database = TestDatabase();
      addTearDown(database.dispose);
      final ledger = Ledger(database.db);
      final id = ledger.plans.add(
        title: 'Netflix',
        amountMinor: 11000,
        firstDueOn: calendarDay(2026, 11, 20),
        repeat: Repeat.monthly,
        type: PlannedType.subscription,
        brandId: 'brand:netflix',
      );
      ledger.plans.update(id: id, title: 'Netflix family');
      expect(ledger.plans.plan(id).brandId, 'brand:netflix');
      ledger.plans.update(id: id, title: 'Films', brandId: null);
      expect(ledger.plans.plan(id).brandId, isNull);
      expect(ledger.plans.plan(id).type, PlannedType.subscription);
    });
  });

  group('the form', () {
    late TestDatabase database;
    late Ledger ledger;
    final now = DateTime.utc(2026, 11, 13, 10);

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now);
    });
    tearDown(() => database.dispose());

    Future<void> pump(WidgetTester tester, Widget form) async {
      tester.view.physicalSize = const Size(420, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildTungaTheme(), home: form),
      );
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.ancestor(
      of: find.text(label),
      matching: find.byType(TextFormField),
    );

    testWidgets('a brand offered from the name becomes a subscription', (
      tester,
    ) async {
      await pump(tester, PlanFormScreen(ledger: ledger, now: () => now));
      expect(find.text('Bill'), findsOneWidget);
      expect(find.text('Subscription'), findsOneWidget);
      expect(find.text('Income'), findsOneWidget);

      await tester.tap(field('Name'));
      await tester.enterText(field('Name'), 'netf');
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('brand-brand:netflix')));
      await tester.pumpAndSettle();
      await tester.enterText(field('Amount'), '11000');
      await tester.tap(find.text('Add subscription'));
      await tester.pumpAndSettle();

      final plan = ledger.plans.plans().single;
      expect(plan.title, 'Netflix');
      expect(plan.type, PlannedType.subscription);
      expect(plan.brandId, 'brand:netflix');
      expect(plan.schedule.repeat, Repeat.monthly);
    });

    testWidgets('a bill can vary and repeat quarterly', (tester) async {
      await pump(tester, PlanFormScreen(ledger: ledger, now: () => now));
      await tester.enterText(field('Name'), 'Insurance');
      await tester.enterText(field('Amount'), '90000');
      await tester.tap(find.text('The amount varies'));
      await tester.pumpAndSettle();
      expect(find.text('Estimated amount'), findsOneWidget);
      await tester.tap(find.text('Monthly'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Quarterly').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add bill'));
      await tester.pumpAndSettle();

      final plan = ledger.plans.plans().single;
      expect(plan.type, PlannedType.bill);
      expect(plan.amountIsEstimate, isTrue);
      expect(plan.schedule.repeat, Repeat.monthly);
      expect(plan.schedule.every, 3);
    });

    testWidgets('a subscription can repeat every few weeks, never once', (
      tester,
    ) async {
      await pump(tester, PlanFormScreen(ledger: ledger, now: () => now));
      await tester.tap(find.text('Subscription'));
      await tester.pumpAndSettle();
      expect(find.text('Next billing date'), findsOneWidget);
      await tester.enterText(field('Name'), 'Gym');
      await tester.enterText(field('Amount'), '20000');
      await tester.tap(find.text('Monthly'));
      await tester.pumpAndSettle();
      expect(find.text('Once'), findsNothing);
      await tester.tap(find.text('Custom').last);
      await tester.pumpAndSettle();
      await tester.enterText(field('Every'), '2');
      await tester.tap(find.text('Weeks'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add subscription'));
      await tester.pumpAndSettle();

      final plan = ledger.plans.plans().single;
      expect(plan.type, PlannedType.subscription);
      expect(plan.schedule.repeat, Repeat.weekly);
      expect(plan.schedule.every, 2);
    });

    testWidgets('a suggestion for a known brand opens with it chosen', (
      tester,
    ) async {
      await pump(
        tester,
        PlanFormScreen(
          ledger: ledger,
          now: () => now,
          initialTitle: 'SPOTIFY',
          initialAmountMinor: 8000,
        ),
      );
      // Nothing is saved until it's confirmed.
      expect(ledger.plans.plans(), isEmpty);
      await tester.tap(find.text('Add subscription'));
      await tester.pumpAndSettle();
      final plan = ledger.plans.plans().single;
      expect(plan.brandId, 'brand:spotify');
      expect(plan.type, PlannedType.subscription);
    });

    testWidgets('income has no brand and no type', (tester) async {
      await pump(tester, PlanFormScreen(ledger: ledger, now: () => now));
      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      await tester.tap(field('Name'));
      await tester.enterText(field('Name'), 'Netflix');
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('brand-brand:netflix')), findsNothing);
      await tester.enterText(field('Amount'), '500000');
      await tester.tap(find.text('Add planned income'));
      await tester.pumpAndSettle();
      final plan = ledger.plans.plans().single;
      expect(plan.isIncome, isTrue);
      expect(plan.type, isNull);
      expect(plan.brandId, isNull);
    });
  });

  testWidgets('Planned payments shows bills or subscriptions on their own', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);
    final now = DateTime.utc(2026, 11, 13, 10);
    final ledger = Ledger(database.db, now: () => now);
    // Made-up plans.
    ledger.plans.add(
      title: 'Water',
      amountMinor: 15000,
      firstDueOn: calendarDay(2026, 11, 20),
      repeat: Repeat.monthly,
    );
    ledger.plans.add(
      title: 'Music',
      amountMinor: 5000,
      firstDueOn: calendarDay(2026, 11, 21),
      repeat: Repeat.monthly,
      type: PlannedType.subscription,
    );
    tester.view.physicalSize = const Size(420, 1800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: PlannedPaymentsScreen(ledger: ledger, now: () => now),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Water'), findsOneWidget);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('This month'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);

    await tester.tap(find.text('Subscriptions'));
    await tester.pumpAndSettle();
    expect(find.text('Water'), findsNothing);
    expect(find.text('Music'), findsOneWidget);
    expect(find.text('1 payment to go'), findsOneWidget);

    await tester.tap(find.text('Bills'));
    await tester.pumpAndSettle();
    expect(find.text('Water'), findsOneWidget);
    expect(find.text('Music'), findsNothing);
  });
}
