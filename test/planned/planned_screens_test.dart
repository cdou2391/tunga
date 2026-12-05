import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/activity_tile.dart';
import 'package:tunga/transactions/transaction_detail_screen.dart';

import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late String wallet;
  // Midday in Rwanda on 13 Nov 2026.
  final now = DateTime.utc(2026, 11, 13, 10);

  DateTime day(int year, int month, int date) => calendarDay(year, month, date);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(_Dialer())]),
      now: () => now,
    );
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 1000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  String rent() => ledger.plans.add(
    title: 'Rent',
    amountMinor: 150000,
    firstDueOn: day(2026, 10, 31),
    repeat: Repeat.monthly,
    categoryId: 'category:housing',
    sourceAccountId: wallet,
  );

  Future<void> pump(WidgetTester tester, {Widget? screen}) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home:
            screen ??
            PlannedPaymentsScreen(
              ledger: ledger,
              payments: payments,
              now: () => now,
            ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    // Long forms build lower fields only once scrolled to.
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder field(String label) =>
      find.ancestor(of: find.text(label), matching: find.byType(TextFormField));

  testWidgets('adding one shows it as coming up', (tester) async {
    await pump(tester);
    expect(find.text('Stay ahead of bills'), findsOneWidget);

    await tap(tester, find.text('Add a planned payment'));
    await tester.enterText(field('Name'), 'Internet');
    await tester.enterText(field('Amount'), '25000');
    await tap(tester, find.text('Add bill'));

    expect(find.text('Internet'), findsOneWidget);
    expect(find.text('Due 13 Nov'), findsNothing);
    expect(find.text('Fri 13 Nov · today', findRichText: true), findsOneWidget);
    expect(find.text('Monthly'), findsOneWidget);
    expect(
      find.text('RWF 25,000'),
      findsNWidgets(4),
    ); // Row, day total, summary, this month's total.
    final plan = ledger.plans.plans().single;
    expect(plan.schedule.repeat, Repeat.monthly);
    expect(plan.schedule.startsOn, day(2026, 11, 13));
  });

  testWidgets('a plan can be in any currency tunga supports', (tester) async {
    await pump(tester);

    await tap(tester, find.text('Add a planned payment'));
    await tester.enterText(field('Name'), 'Netflix');
    await tap(tester, find.text('RWF · Rwandan franc'));
    await tap(tester, find.text('USD · US dollar').last);
    await tester.enterText(field('Amount'), '11');
    await tap(tester, find.text('Add bill'));

    final plan = ledger.plans.plans().single;
    expect(plan.currency, 'USD');
    expect(plan.schedule.amountMinor, 1100);
    // The row, and its month's total.
    expect(
      find.text('USD 11.00'),
      findsNWidgets(4),
    ); // Row, day total, summary, this month's total.
  });

  testWidgets('cards, credit cards too, can be the account to pay from', (
    tester,
  ) async {
    // Made-up cards.
    final credit = ledger.createAccount(
      name: 'Test credit card',
      type: TrackedAccountType.creditCard,
      institution: 'Test Bank',
      openingBalanceMinor: 0,
      openedAt: DateTime.utc(2026, 1, 1),
    );
    ledger.createAccount(
      name: 'Test prepaid card',
      type: TrackedAccountType.prepaidCard,
      institution: 'Test Bank',
      openingBalanceMinor: 50000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
    await pump(tester);

    await tap(tester, find.text('Add a planned payment'));
    await tester.enterText(field('Name'), 'Netflix');
    await tester.enterText(field('Amount'), '11000');
    await tap(tester, find.text('Choose when paying'));
    expect(find.text('Test prepaid card'), findsWidgets);
    await tap(tester, find.text('Test credit card').last);
    await tap(tester, find.text('Add bill'));

    expect(ledger.plans.plans().single.sourceAccountId, credit);
  });

  testWidgets(
    'recording a dollar plan from a franc account starts in dollars',
    (tester) async {
      final id = ledger.plans.add(
        title: 'Netflix',
        amountMinor: 1100,
        currency: 'USD',
        firstDueOn: day(2026, 11, 20),
        sourceAccountId: wallet,
      );
      await pump(
        tester,
        screen: PlanDetailScreen(
          ledger: ledger,
          planId: id,
          payments: payments,
          now: () => now,
        ),
      );

      await tap(tester, find.text('20 Nov'));
      // MoMo pays in francs, so this can't be paid from here.
      expect(find.text('Pay now'), findsNothing);
      await tap(tester, find.text('Record payment'));
      expect(find.text('11.00'), findsOneWidget);
      await tester.enterText(field('Charged to the account'), '15950');
      await tester.enterText(field('Paid to'), 'Netflix');
      await tap(tester, find.text('Save transaction'));

      expect(
        ledger.plans.occurrence(id, day(2026, 11, 20)).status,
        OccurrenceStatus.paid,
      );
    },
  );

  testWidgets('overdue ones have their own filter', (tester) async {
    rent();
    await pump(tester);

    expect(find.bySemanticsLabel('Show Upcoming, 1 overdue'), findsOneWidget);
    expect(
      find.text('Mon 30 Nov · in 17 days', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Monthly · Rent and housing'), findsOneWidget);
    await tap(tester, find.byTooltip('Show'));
    expect(find.bySemanticsLabel('Overdue, 1'), findsOneWidget);
    await tap(
      tester,
      find.text('Overdue').last,
    ); // The menu's, not the summary's.
    expect(find.text('Was due 31 Oct'), findsOneWidget);
  });

  testWidgets('a banner says what is overdue and shows it', (tester) async {
    rent();
    await pump(tester);

    expect(find.text('1 payment overdue'), findsOneWidget);
    expect(find.text('Due 31 Oct'), findsOneWidget);
    await tap(tester, find.text('Review'));
    expect(find.text('Was due 31 Oct'), findsOneWidget);
  });

  testWidgets('recording a payment settles it, and the receipt says so', (
    tester,
  ) async {
    final id = rent();
    await pump(
      tester,
      screen: PlanDetailScreen(ledger: ledger, planId: id, now: () => now),
    );

    await tap(tester, find.text('30 Nov'));
    await tap(tester, find.text('Record payment'));
    // The amount, category and description are filled in.
    expect(find.text('150,000'), findsOneWidget);
    await tester.enterText(field('Paid to'), 'Landlord');
    await tap(tester, find.text('Save transaction'));

    final november = ledger.plans.occurrence(id, day(2026, 11, 30));
    expect(november.status, OccurrenceStatus.paid);
    final paid = ledger.plans.settlementsOf(id, day(2026, 11, 30)).single;
    final item = ledger.activityItem(paid.transactionId);
    expect(item.categoryId, 'category:housing');

    await pump(
      tester,
      screen: TransactionDetailScreen(
        ledger: ledger,
        transactionId: paid.transactionId,
        now: () => now,
      ),
    );
    expect(find.text('Rent · due 30 Nov 2026'), findsOneWidget);
  });

  testWidgets('linking a payment made for less asks how to count it', (
    tester,
  ) async {
    final id = rent();
    ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 100000,
      idempotencyKey: 'pay:1',
      counterpartyName: 'Landlord',
      occurredAt: DateTime.utc(2026, 11, 29, 9),
    );
    await pump(
      tester,
      screen: PlanDetailScreen(ledger: ledger, planId: id, now: () => now),
    );

    await tap(tester, find.text('30 Nov'));
    await tap(tester, find.text('Link a transaction'));
    await tap(tester, find.text('Landlord'));
    expect(find.text('RWF 100,000 paid, RWF 150,000 due'), findsOneWidget);
    await tap(tester, find.text('Part of it'));

    final november = ledger.plans.occurrence(id, day(2026, 11, 30));
    expect(november.status, OccurrenceStatus.partlyPaid);
    expect(november.remainingMinor, 50000);
    expect(find.text('RWF 50,000'), findsOneWidget);
    // It had no category, so it takes the plan's.
    final linked = ledger.plans.settlementsOf(id, day(2026, 11, 30)).single;
    expect(
      ledger.activityItem(linked.transactionId).categoryId,
      'category:housing',
    );
  });

  testWidgets('a linked payment the person categorised keeps its category', (
    tester,
  ) async {
    final id = rent();
    final paid = ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 150000,
      idempotencyKey: 'pay:1',
      counterpartyName: 'Landlord',
      categoryId: 'category:family',
      occurredAt: DateTime.utc(2026, 11, 29, 9),
    );
    await pump(
      tester,
      screen: PlanDetailScreen(ledger: ledger, planId: id, now: () => now),
    );

    await tap(tester, find.text('30 Nov'));
    await tap(tester, find.text('Link a transaction'));
    await tap(tester, find.byType(ActivityTile).first);

    expect(
      ledger.plans.occurrence(id, day(2026, 11, 30)).status,
      OccurrenceStatus.paid,
    );
    expect(ledger.activityItem(paid).categoryId, 'category:family');
  });

  testWidgets('fits a narrow phone at large text', (tester) async {
    final id = rent();
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final screen in [
      PlannedPaymentsScreen(ledger: ledger, now: () => now),
      PlanDetailScreen(ledger: ledger, planId: id, now: () => now),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: MediaQuery.withClampedTextScaling(
            minScaleFactor: 2,
            maxScaleFactor: 2,
            child: screen,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('one can be skipped, then reopened', (tester) async {
    final id = rent();
    await pump(
      tester,
      screen: PlanDetailScreen(ledger: ledger, planId: id, now: () => now),
    );

    await tap(tester, find.text('30 Nov'));
    await tap(tester, find.text('Skip this one'));
    expect(find.text('Skipped'), findsOneWidget);

    await tap(tester, find.text('Skipped'));
    await tap(tester, find.text('Reopen'));
    expect(
      ledger.plans.occurrence(id, day(2026, 11, 30)).status,
      OccurrenceStatus.upcoming,
    );
  });

  testWidgets('editing the amount changes it from the next one on', (
    tester,
  ) async {
    final id = rent();
    await pump(
      tester,
      screen: PlanDetailScreen(ledger: ledger, planId: id, now: () => now),
    );

    await tap(tester, find.byTooltip('Edit'));
    await tester.enterText(field('Amount'), '170000');
    await tap(tester, find.text('Save changes'));

    expect(
      ledger.plans.occurrence(id, day(2026, 10, 31)).expectedMinor,
      150000,
    );
    expect(
      ledger.plans.occurrence(id, day(2026, 11, 30)).expectedMinor,
      170000,
    );
    expect(find.text('RWF 170,000'), findsWidgets);
  });

  test('a payment started from a plan settles it once it\'s posted', () async {
    final id = rent();
    final landlord = ledger.beneficiaries.add(
      name: 'Landlord',
      partyType: PartyType.person,
      kind: DestinationKind.phone,
      provider: 'MTN MoMo',
      identifier: '0788123456',
    );
    final intent = payments.create(
      PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: DestinationKind.phone,
        destinationIdentifier: '250788123456',
        amountMinor: 150000,
        beneficiaryId: landlord,
        plannedPlanId: id,
        plannedDueOn: day(2026, 11, 30),
      ),
      clientKey: 'plan-pay',
    );
    expect(
      ledger.plans.occurrence(id, day(2026, 11, 30)).status,
      OccurrenceStatus.upcoming,
    );

    await payments.send(intent.id);
    payments.returnedFromRail(intent.id);
    expect(
      ledger.plans.occurrence(id, day(2026, 11, 30)).status,
      OccurrenceStatus.upcoming,
    );

    final reported = payments.reportCompleted(intent.id);
    expect(reported.status, PaymentStatus.userReportedCompleted);
    expect(
      ledger.plans.occurrence(id, day(2026, 11, 30)).status,
      OccurrenceStatus.paid,
    );
  });

  test('a failed payment started from a plan doesn\'t settle it', () async {
    final id = rent();
    final intent = payments.create(
      PaymentRequest(
        sourceAccountId: wallet,
        destinationKind: DestinationKind.phone,
        destinationIdentifier: '250788123456',
        amountMinor: 150000,
        plannedPlanId: id,
        plannedDueOn: day(2026, 11, 30),
      ),
      clientKey: 'plan-pay',
    );
    await payments.send(intent.id);
    payments.returnedFromRail(intent.id);

    payments.reportFailed(intent.id);
    expect(
      ledger.plans.occurrence(id, day(2026, 11, 30)).status,
      OccurrenceStatus.upcoming,
    );
  });
  group('the calendar', () {
    void internet() => ledger.plans.add(
      title: 'Internet',
      amountMinor: 25000,
      firstDueOn: day(2026, 11, 20),
      repeat: Repeat.monthly,
      sourceAccountId: wallet,
    );

    Color markOn(WidgetTester tester, int date) {
      final cell = find.ancestor(
        of: find.text('$date'),
        matching: find.byType(InkWell),
      );
      final dot = tester.widget<Container>(
        find.descendant(
          of: cell.first,
          matching: find.byKey(const ValueKey('day-mark')),
        ),
      );
      return (dot.decoration! as BoxDecoration).color!;
    }

    Future<void> press(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    testWidgets('opens on this week, and moves a week at a time', (
      tester,
    ) async {
      rent();
      internet();
      await pump(tester);

      expect(find.text('8 – 14 Nov'), findsOneWidget);
      expect(find.byKey(const ValueKey('day-mark')), findsNothing);

      await press(tester, find.byTooltip('Next week'));
      expect(find.text('15 – 21 Nov'), findsOneWidget);
      expect(markOn(tester, 20), TungaColors.primary);
      expect(
        find.bySemanticsLabel('Fri 20 November, planned payment'),
        findsOneWidget,
      );

      await press(tester, find.byTooltip('Next week'));
      await press(tester, find.byTooltip('Next week'));
      expect(find.text('29 Nov – 5 Dec'), findsOneWidget);
    });

    testWidgets('opens out to the month, with a dot on each day due', (
      tester,
    ) async {
      rent();
      internet();
      await pump(tester);

      await press(tester, find.text('Month'));
      expect(find.text('November 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('day-mark')), findsNWidgets(2));
      expect(markOn(tester, 20), TungaColors.primary);
      expect(markOn(tester, 30), TungaColors.primary);

      await press(tester, find.byTooltip('Next month'));
      expect(find.text('December 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('day-mark')), findsNWidgets(2));

      await press(tester, find.byTooltip('Previous month'));
      await press(tester, find.byTooltip('Previous month'));
      expect(find.text('October 2026'), findsOneWidget);
      expect(find.byKey(const ValueKey('day-mark')), findsOneWidget);
      expect(markOn(tester, 31), TungaColors.warningText);

      // Back to a week: the month's first, as today isn't in it.
      await press(tester, find.text('Week'));
      expect(find.text('27 Sep – 3 Oct'), findsOneWidget);
    });

    testWidgets('a day shows what is due on it', (tester) async {
      rent();
      internet();
      await pump(tester);

      await press(tester, find.text('Month'));
      await press(tester, find.text('20'));

      expect(
        find.text('Fri 20 Nov · in 7 days', findRichText: true),
        findsOneWidget,
      );
      expect(find.text('Internet'), findsOneWidget);
      expect(find.text('Rent'), findsNothing);
      expect(find.text('Upcoming'), findsNothing);

      // Back to a week, it's the chosen day's.
      await press(tester, find.text('Week'));
      expect(find.text('15 – 21 Nov'), findsOneWidget);
      expect(find.text('Internet'), findsOneWidget);

      await tap(tester, find.text('Show all'));
      expect(find.text('Rent'), findsWidgets);
      expect(find.text('Upcoming'), findsOneWidget);
    });
  });

  testWidgets('upcoming ones are grouped by day', (tester) async {
    rent();
    ledger.plans.add(
      title: 'Internet',
      amountMinor: 25000,
      firstDueOn: day(2026, 11, 20),
      repeat: Repeat.monthly,
      sourceAccountId: wallet,
    );
    ledger.plans.add(
      title: 'School fees',
      amountMinor: 600000,
      firstDueOn: day(2027, 1, 10),
      sourceAccountId: wallet,
    );
    await pump(tester);

    // What's overdue isn't in this month's total.
    expect(find.text('DUE IN NOVEMBER'), findsOneWidget);
    // Still to go, and all this month comes to, since none is paid yet.
    expect(find.text('RWF 175,000'), findsNWidgets(2));
    expect(find.text('2 payments to go'), findsOneWidget);
    expect(
      find.text('Fri 20 Nov · in 7 days', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Monthly'), findsWidgets);
    expect(find.text('RWF 25,000'), findsWidgets);
    expect(find.text('Sun 10 Jan 2027', findRichText: true), findsOneWidget);
    expect(find.text('Once'), findsOneWidget);
    expect(find.text('RWF 600,000'), findsNWidgets(2));
  });

  testWidgets('details show the next one, its reminder and what was paid', (
    tester,
  ) async {
    final id = rent();
    ledger.plans.setReminder(id, RemindBefore.oneDay);
    final paid = ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 150000,
      idempotencyKey: 'pay:1',
      occurredAt: DateTime.utc(2026, 10, 30, 9),
    );
    ledger.plans.settle(
      planId: id,
      dueOn: day(2026, 10, 31),
      transactionId: paid,
      amountMinor: 150000,
    );
    await pump(
      tester,
      screen: PlanDetailScreen(ledger: ledger, planId: id, now: () => now),
    );

    expect(find.text('Every month'), findsOneWidget);
    expect(find.text('Rent and housing · since 31 Oct 2026'), findsOneWidget);
    expect(find.text('NEXT PAYMENT'), findsOneWidget);
    expect(find.text('30 Nov'), findsOneWidget);
    expect(find.text('In 17 days'), findsOneWidget);
    expect(find.text('Reminder on 29 Nov'), findsOneWidget);
    expect(find.text('31 Dec'), findsOneWidget);
    expect(find.text('RWF 150,000 paid'), findsOneWidget);
    expect(find.text('Paid'), findsOneWidget);
    expect(find.text('1 day before'), findsOneWidget);
  });
}
