import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/activities_screen.dart';
import 'package:tunga/planned/planned_calendar.dart';

import '../support/test_database.dart';

void main() {
  final now = DateTime(2026, 11, 20, 15);

  late TestDatabase database;
  late Ledger ledger;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => DateTime(2026, 9, 1));
    final wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
    );
    void pay(String name, int amount, DateTime when) =>
        ledger.recordManualPayment(
          accountId: wallet,
          amountMinor: amount,
          counterpartyName: name,
          occurredAt: when,
          idempotencyKey: name,
        );
    pay('On the 20th', 1000, DateTime(2026, 11, 20, 9));
    pay('On the 3rd', 2000, DateTime(2026, 11, 3, 23, 59));
    pay('On the 1st', 4000, DateTime(2026, 11, 1));
    pay('In October', 8000, DateTime(2026, 10, 31, 23, 59));
  });

  tearDown(() => database.dispose());

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    double height = 1400,
    DateTime? initialMonth,
  }) async {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: ActivitiesScreen(
            ledger: ledger,
            showsCalendar: true,
            initialMonth: initialMonth,
            now: () => now,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder day(int number) => find.descendant(
    of: find.byType(PlannedCalendar),
    matching: find.text('$number'),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapDay(WidgetTester tester, int number) =>
      tap(tester, day(number));

  Future<void> expand(WidgetTester tester) => tap(tester, find.text('Month'));

  IconButton arrow(WidgetTester tester, String tooltip) =>
      tester.widget<IconButton>(
        find.ancestor(
          of: find.byTooltip(tooltip),
          matching: find.byType(IconButton),
        ),
      );

  testWidgets('opens on this week, its transactions and totals', (
    tester,
  ) async {
    await pump(tester);

    // 20 November 2026 is a Friday, in the week from Sunday the 15th.
    expect(find.text('15 – 21 Nov'), findsOneWidget);
    expect(day(15), findsOneWidget);
    expect(day(14), findsNothing);
    expect(find.text('On the 20th'), findsOneWidget);
    expect(find.text('On the 3rd'), findsNothing);
    expect(find.text('Spent this week'), findsOneWidget);
    expect(find.text('RWF 1,000'), findsWidgets);
  });

  testWidgets('expands to the whole month, and back to the week', (
    tester,
  ) async {
    await pump(tester);

    await expand(tester);
    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('On the 20th'), findsOneWidget);
    expect(find.text('On the 3rd'), findsOneWidget);
    expect(find.text('On the 1st'), findsOneWidget);
    expect(find.text('In October'), findsNothing);
    expect(find.text('Spent this month'), findsOneWidget);
    expect(find.text('RWF 7,000'), findsOneWidget);

    await tap(tester, find.text('Week'));
    expect(find.text('15 – 21 Nov'), findsOneWidget);
    expect(find.text('On the 3rd'), findsNothing);
  });

  testWidgets('opened on a month, it shows that whole month', (tester) async {
    await pump(tester, initialMonth: DateTime(2026, 10));

    expect(find.text('October 2026'), findsOneWidget);
    expect(find.text('In October'), findsOneWidget);
    expect(find.text('On the 20th'), findsNothing);
  });

  testWidgets('days sit under their own weekday', (tester) async {
    await pump(tester);
    await expand(tester);

    // 1 November 2026 is a Sunday, and 5 November a Thursday.
    final sunday = tester.getCenter(find.text('SUN')).dx;
    final thursday = tester.getCenter(find.text('THU')).dx;
    expect(tester.getCenter(day(1)).dx, moreOrLessEquals(sunday));
    expect(tester.getCenter(day(5)).dx, moreOrLessEquals(thursday));
    expect(tester.getCenter(day(8)).dx, moreOrLessEquals(sunday));
    expect(
      tester.getCenter(day(8)).dy,
      greaterThan(tester.getCenter(day(1)).dy),
    );
  });

  testWidgets('every day of the month is there', (tester) async {
    await pump(tester);
    await expand(tester);

    expect(day(30), findsOneWidget);
    expect(day(31), findsNothing);

    await tap(tester, find.byTooltip('Previous month'));
    expect(day(31), findsOneWidget);
  });

  testWidgets('tapping a day shows that day, and again shows them all', (
    tester,
  ) async {
    await pump(tester);
    await expand(tester);

    await tapDay(tester, 3);
    expect(find.text('On the 3rd'), findsOneWidget);
    expect(find.text('On the 20th'), findsNothing);
    expect(find.text('On the 1st'), findsNothing);

    await tapDay(tester, 3);
    expect(find.text('On the 3rd'), findsOneWidget);
    expect(find.text('On the 20th'), findsOneWidget);
    expect(find.text('On the 1st'), findsOneWidget);
  });

  testWidgets('a day with nothing says so', (tester) async {
    await pump(tester);

    await tapDay(tester, 16);

    expect(find.text('No transactions.'), findsOneWidget);
  });

  testWidgets('days still to come can\'t be chosen', (tester) async {
    await pump(tester);

    await tapDay(tester, 21);

    expect(find.text('On the 20th'), findsOneWidget);
  });

  testWidgets('the arrows move by week, and stop at this week', (tester) async {
    await pump(tester);
    expect(arrow(tester, 'Next week').onPressed, isNull);

    await tapDay(tester, 20);
    await tap(tester, find.byTooltip('Previous week'));
    await tap(tester, find.byTooltip('Previous week'));

    expect(find.text('1 – 7 Nov'), findsOneWidget);
    expect(find.text('On the 3rd'), findsOneWidget);
    expect(find.text('On the 1st'), findsOneWidget);
    expect(find.text('On the 20th'), findsNothing);
    expect(find.text('Spent in 1 – 7 Nov'), findsOneWidget);
    expect(find.text('RWF 6,000'), findsWidgets);

    await tap(tester, find.byTooltip('Next week'));
    await tap(tester, find.byTooltip('Next week'));

    expect(find.text('15 – 21 Nov'), findsOneWidget);
    // Moving shows the whole week, not a day.
    expect(find.text('On the 20th'), findsOneWidget);
    expect(arrow(tester, 'Next week').onPressed, isNull);
  });

  testWidgets('expanded, the arrows move by month, and stop at this month', (
    tester,
  ) async {
    await pump(tester);
    await expand(tester);
    expect(arrow(tester, 'Next month').onPressed, isNull);

    await tapDay(tester, 3);
    await tap(tester, find.byTooltip('Previous month'));

    expect(find.text('October 2026'), findsOneWidget);
    expect(find.text('In October'), findsOneWidget);
    expect(find.text('On the 3rd'), findsNothing);
    expect(find.text('Spent in October 2026'), findsOneWidget);
    expect(find.text('RWF 8,000'), findsWidgets);

    await tap(tester, find.byTooltip('Next month'));

    expect(find.text('November 2026'), findsOneWidget);
    expect(find.text('On the 20th'), findsOneWidget);
    expect(find.text('On the 1st'), findsOneWidget);
  });

  testWidgets('the totals follow the week or month, and not the day', (
    tester,
  ) async {
    await pump(tester);
    await expand(tester);

    await tapDay(tester, 3);
    expect(find.text('Spent this month'), findsOneWidget);
    expect(find.text('RWF 7,000'), findsOneWidget);
  });

  testWidgets('search looks through every date', (tester) async {
    await pump(tester);
    await tapDay(tester, 20);

    await tap(tester, find.byTooltip('Search'));
    expect(find.byType(PlannedCalendar), findsNothing);
    await tester.enterText(find.byType(TextField), 'In Oct');
    await tester.pumpAndSettle();
    expect(find.text('In October'), findsOneWidget);

    await tap(tester, find.byTooltip('Close search'));
    expect(find.byType(PlannedCalendar), findsOneWidget);
    expect(find.text('In October'), findsNothing);
    expect(find.text('On the 20th'), findsOneWidget);
  });

  testWidgets('Filters has no period, because the calendar is the period', (
    tester,
  ) async {
    await pump(tester);

    await tap(tester, find.byTooltip('Filters'));

    expect(find.text('Account'), findsOneWidget);
    expect(find.text('Period'), findsNothing);
  });

  testWidgets('fits a compact phone at large text', (tester) async {
    await pump(tester, textScale: 2, height: 780);

    expect(tester.takeException(), isNull);
    await tapDay(tester, 20);
    expect(tester.takeException(), isNull);
    await expand(tester);
    expect(tester.takeException(), isNull);
  });
}
