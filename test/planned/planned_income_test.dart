import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/insights/still_due.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/phone_reminders.dart';
import 'package:tunga/planned/plan_form_screen.dart';
import 'package:tunga/planned/planned_labels.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

class _NoReminders implements PhoneReminders {
  @override
  Future<void> sync(List<PhoneReminder> reminders) async {}

  @override
  Future<NotificationAccess> requestAccess() async =>
      NotificationAccess.granted;

  @override
  Future<void> openSettings() async {}
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  // Midday in Rwanda on 20 Nov 2026.
  final now = DateTime.utc(2026, 11, 20, 10);

  DateTime day(int year, int month, int date) => calendarDay(year, month, date);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    wallet = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Test Bank',
      openingBalanceMinor: 100000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  // Made-up figures throughout.
  String salary() => ledger.plans.add(
    title: 'Salary',
    amountMinor: 500000,
    firstDueOn: day(2026, 11, 25),
    repeat: Repeat.monthly,
    sourceAccountId: wallet,
    direction: PlanDirection.income,
  );

  String rent() => ledger.plans.add(
    title: 'Rent',
    amountMinor: 150000,
    firstDueOn: day(2026, 11, 28),
    repeat: Repeat.monthly,
  );

  // Recorded from a text, as message capture records it.
  String received(int amount, DateTime at, {String key = 'message:in'}) =>
      ledger.recordFromMessage(
        toAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: amount,
        idempotencyKey: key,
        occurredAt: at,
        counterpartyName: 'Test Employer',
      );

  String paid(int amount, DateTime at, {String key = 'message:out'}) =>
      ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: amount,
        idempotencyKey: key,
        occurredAt: at,
        counterpartyName: 'Test Shop',
      );

  group('the book', () {
    test('income is saved as income, and said as expected', () {
      final id = salary();
      final plan = ledger.plans.plan(id);
      expect(plan.isIncome, isTrue);
      expect(plan.sourceAccountId, wallet);

      final next = ledger.plans.occurrence(id, day(2026, 11, 25));
      expect(next.isIncome, isTrue);
      expect(occurrenceLabel(next, day(2026, 11, 20)), 'Expected 25 Nov');
      // A plan saved as before is a payment.
      expect(ledger.plans.plan(rent()).isIncome, isFalse);
    });

    test('money received settles it; a payment can\'t', () {
      final id = salary();
      paid(500000, DateTime.utc(2026, 11, 24, 9));
      final income = received(500000, DateTime.utc(2026, 11, 25, 9));

      final candidates = ledger.plans.linkCandidates(id, day(2026, 11, 25));
      expect(candidates.map((c) => c.transactionId), [income]);

      ledger.plans.settleWith(
        planId: id,
        dueOn: day(2026, 11, 25),
        transactionId: income,
        amountMinor: 500000,
      );
      final settled = ledger.plans.occurrence(id, day(2026, 11, 25));
      expect(settled.status, OccurrenceStatus.paid);
      expect(
        occurrenceLabel(settled, day(2026, 11, 20)),
        'Received · expected 25 Nov',
      );
    });

    test('money received from a text is suggested for it', () {
      final id = ledger.plans.add(
        title: 'Gift',
        amountMinor: 500000,
        firstDueOn: day(2026, 11, 21),
        direction: PlanDirection.income,
      );
      // Paid, then received, both within three days of the 21st.
      paid(500000, DateTime.utc(2026, 11, 19, 9));
      final income = received(500000, DateTime.utc(2026, 11, 20, 8));

      final suggestion = ledger.plans.suggestions().single;
      expect(suggestion.planId, id);
      expect(suggestion.transactionId, income);
    });

    test('a payment plan isn\'t suggested money received', () {
      rent();
      received(150000, DateTime.utc(2026, 11, 20, 8));

      expect(ledger.plans.suggestions(), isEmpty);
    });

    test('expected income is never what has to be paid next', () {
      salary();
      final rentId = rent();

      expect(ledger.plans.next()?.planId, rentId);
      expect(
        ledger.plans.paymentsOpenUpTo(day(2026, 11, 30)).map((o) => o.planId),
        [rentId],
      );
      final due = stillDue(ledger, now, now, 'RWF').current!;
      expect(due.dueThisMonth.map((o) => o.planId), [rentId]);
      expect(due.next?.planId, rentId);
    });

    test('its reminder says expected', () {
      final id = salary();
      ledger.plans.setReminder(id, RemindBefore.oneDay, showAmount: true);

      expect(
        phoneRemindersFor(ledger.plans).first.text,
        'Expected tomorrow · RWF 500,000',
      );
    });
  });

  group('the screens', () {
    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildTungaTheme(), home: screen),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('planned income is added from the same form', (tester) async {
      await pump(
        tester,
        PlanFormScreen(
          ledger: ledger,
          now: () => now,
          phoneReminders: _NoReminders(),
        ),
      );

      await tester.tap(find.text('Income'));
      await tester.pumpAndSettle();
      expect(find.text('New planned income'), findsOneWidget);
      expect(find.text('Pay to (optional)'), findsNothing);
      expect(find.text('Into (optional)'), findsOneWidget);

      await tester.enterText(find.byType(TextFormField).first, 'Salary');
      await tester.enterText(find.byType(TextFormField).at(1), '500000');
      await tester.ensureVisible(find.text('Add planned income'));
      await tester.tap(find.text('Add planned income'));
      await tester.pumpAndSettle();

      final plan = ledger.plans.plans().single;
      expect(plan.title, 'Salary');
      expect(plan.isIncome, isTrue);
      expect(plan.schedule.amountMinor, 500000);
    });

    testWidgets('it shows as money in, kept apart from what\'s due', (
      tester,
    ) async {
      salary();
      rent();
      await pump(tester, PlannedPaymentsScreen(ledger: ledger, now: () => now));

      // On its row and as its day's total.
      expect(find.text('+RWF 500,000'), findsNWidgets(2));
      expect(
        find.text('RWF 150,000 out  ·  +RWF 500,000 in', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.text('2 payments · net +RWF 350,000', findRichText: true),
        findsOneWidget,
      );
      // The bar shows both, out RWF 150,000 against in RWF 500,000.
      final out = tester.getSize(find.byKey(const ValueKey('bar-out')));
      final coming = tester.getSize(find.byKey(const ValueKey('bar-in')));
      expect(out.height, 8);
      expect(coming.height, 8);
      expect(out.width / (out.width + coming.width), closeTo(0.23, 0.02));
    });

    group('All, Bills, Subscriptions and Income', () {
      Future<void> choose(WidgetTester tester, String label) async {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }

      // Upcoming, Overdue, Done and Archived are in the menu beside them.
      Future<void> showOnly(WidgetTester tester, String label) async {
        await tester.tap(find.byTooltip('Show'));
        await tester.pumpAndSettle();
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      testWidgets('show each kind on its own, summary included', (
        tester,
      ) async {
        salary();
        rent();
        await pump(
          tester,
          PlannedPaymentsScreen(ledger: ledger, now: () => now),
        );
        expect(find.text('Salary'), findsOneWidget);
        expect(find.text('Rent'), findsOneWidget);

        await choose(tester, 'Bills');
        expect(find.text('Rent'), findsOneWidget);
        expect(find.text('Salary'), findsNothing);
        expect(find.text('1 payment to go'), findsOneWidget);
        expect(find.text('RWF 150,000'), findsWidgets);
        expect(find.textContaining('net', findRichText: true), findsNothing);

        await choose(tester, 'Income');
        expect(find.text('Salary'), findsOneWidget);
        expect(find.text('Rent'), findsNothing);
        expect(find.textContaining('EXPECTED '), findsOneWidget);
        expect(find.text('1 payment to come in'), findsOneWidget);

        await choose(tester, 'All');
        expect(find.text('Salary'), findsOneWidget);
        expect(find.text('Rent'), findsOneWidget);
      });

      testWidgets('go with Upcoming and Done', (tester) async {
        salary();
        rent();
        await pump(
          tester,
          PlannedPaymentsScreen(ledger: ledger, now: () => now),
        );

        await choose(tester, 'Income');
        await showOnly(tester, 'Done');
        expect(find.text('No income received yet.'), findsOneWidget);

        await choose(tester, 'Bills');
        expect(find.text('No bills paid yet.'), findsOneWidget);

        // Each choice stays as the other changes.
        await showOnly(tester, 'Upcoming');
        expect(find.text('Rent'), findsOneWidget);
        expect(find.text('Salary'), findsNothing);
      });

      testWidgets('keep Overdue while it\'s chosen, counting that kind', (
        tester,
      ) async {
        salary();
        ledger.plans.add(
          title: 'Water',
          amountMinor: 20000,
          firstDueOn: day(2026, 11, 15),
          repeat: Repeat.monthly,
        );
        await pump(
          tester,
          PlannedPaymentsScreen(ledger: ledger, now: () => now),
        );
        expect(
          find.bySemanticsLabel('Show Upcoming, 1 overdue'),
          findsOneWidget,
        );

        // Income alone has nothing overdue, so nothing is flagged.
        await choose(tester, 'Income');
        expect(find.bySemanticsLabel('Show Upcoming'), findsOneWidget);
        await tester.tap(find.byTooltip('Show'));
        await tester.pumpAndSettle();
        expect(find.text('Overdue'), findsNothing);
        await tester.tapAt(Offset.zero);
        await tester.pumpAndSettle();

        await choose(tester, 'All');
        await showOnly(tester, 'Overdue');
        expect(find.text('Water'), findsOneWidget);
        await choose(tester, 'Income');
        expect(find.text('No income overdue.'), findsOneWidget);
      });
    });

    testWidgets('it can be recorded, but not paid', (tester) async {
      final id = salary();
      await pump(
        tester,
        PlanDetailScreen(ledger: ledger, planId: id, now: () => now),
      );

      expect(find.text('EXPECTED NEXT'), findsOneWidget);
      expect(find.text('Into'), findsOneWidget);
      await tester.tap(find.text('EXPECTED NEXT'));
      await tester.pumpAndSettle();
      expect(find.text('Pay now'), findsNothing);
      expect(find.text('Record income'), findsOneWidget);
    });
  });
}
