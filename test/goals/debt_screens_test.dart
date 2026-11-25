import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/goals/debt_detail_screen.dart';
import 'package:ranga/goals/debt_form_screen.dart';
import 'package:ranga/goals/debt_loan_screen.dart';
import 'package:ranga/goals/goal_book.dart';
import 'package:ranga/goals/goal_types.dart';
import 'package:ranga/goals/goals_screen.dart';
import 'package:ranga/insights/insights_screen.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/loans/loans_screen.dart';
import 'package:ranga/planned/due_dates.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late GoalBook goals;
  late FakePrivacyStore privacy;
  late String bank;
  late DateTime now;
  var key = 0;

  setUp(() {
    now = DateTime.utc(2026, 11, 10, 10);
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    goals = ledger.goals;
    privacy = FakePrivacyStore();
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 5000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  String op() => 'op:${key++}';

  String loan(
    String name, {
    int owed = 100000,
    String currency = 'RWF',
    int? installment,
    String? rate,
  }) => ledger.addLoan(
    name: name,
    lender: 'Lender',
    currency: currency,
    outstandingMinor: owed,
    installmentMinor: installment,
    rate: rate,
    interestFrom: rate == null ? null : DateTime.utc(2026, 11, 1),
    occurredAt: now,
  );

  String debt(Set<String> loans, {String name = 'Debts', int? extra}) =>
      goals.createDebt(
        name: name,
        loanIds: loans,
        extraMinor: extra,
        extraCurrency: extra == null ? null : 'RWF',
      );

  String repay(String loanId, int amount, {int? principal}) {
    now = now.add(const Duration(hours: 1));
    return ledger.recordLoanRepayment(
      loanId: loanId,
      accountId: bank,
      amountMinor: amount,
      principalMinor: principal,
      idempotencyKey: op(),
      occurredAt: now,
    );
  }

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(400, 2400),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  GoalsScreen list() =>
      GoalsScreen(ledger: ledger, privacyStore: privacy, now: () => now);

  DebtDetailScreen detail(String id) => DebtDetailScreen(
    ledger: ledger,
    goalId: id,
    privacyStore: privacy,
    now: () => now,
  );

  DebtLoanScreen one(String id, String loanId) => DebtLoanScreen(
    ledger: ledger,
    goalId: id,
    loanId: loanId,
    privacyStore: privacy,
    now: () => now,
  );

  DebtFormScreen form([String? id]) => DebtFormScreen(
    ledger: ledger,
    progress: id == null ? null : goals.debt(id),
    privacyStore: privacy,
    now: () => now,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);
  Finder box(String label) => find.widgetWithText(CheckboxListTile, label);

  testWidgets('a goal is added from its loans, and shows in the list', (
    tester,
  ) async {
    final taken = loan('Taken');
    debt({taken}, name: 'Other');
    final car = loan('Car', owed: 300000);
    loan('Phone', owed: 80000);
    final closed = loan('Closed');
    ledger.closeLoan(closed);

    await pump(tester, list());
    await tap(tester, find.byTooltip('Add goal'));
    await tap(tester, find.text('Pay off loans'));
    expect(find.text('RWF 300,000 left'), findsOneWidget);
    expect(box('Closed'), findsNothing);
    expect(tester.widget<CheckboxListTile>(box('Taken')).onChanged, isNull);
    expect(find.text('In another goal'), findsOneWidget);

    await tester.enterText(field('Name'), 'Debt free');
    await tap(tester, find.widgetWithText(FilledButton, 'Add goal'));
    expect(find.text('Choose a loan.'), findsOneWidget);
    await tap(tester, box('Car'));
    await tap(tester, box('Phone'));
    await tester.enterText(field('Extra a month (optional)'), '20000');
    await tap(tester, find.text('By a date'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add goal'));

    expect(find.byType(GoalsScreen), findsOneWidget);
    expect(find.text('Debt free'), findsOneWidget);
    expect(find.text('RWF 380,000 left of RWF 380,000'), findsOneWidget);
    final made = goals.loadDebts().last;
    expect(made.goal.extraMinor, 20000);
    expect(made.goal.extraCurrency, 'RWF');
    expect(made.goal.targetOn, isNotNull);

    repay(car, 80000, principal: 76000);
    await tap(tester, find.text('Debt free'));
    expect(find.text('RWF 76,000'), findsWidgets);
    expect(find.text('repaid of RWF 380,000'), findsOneWidget);
    expect(find.text('20%'), findsOneWidget);
    expect(find.text('Put RWF 20,000 extra here'), findsOneWidget);
  });

  testWidgets('with no loan, none can be added', (tester) async {
    await pump(tester, form());
    expect(find.text('No active loan with a balance.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Add goal'))
          .onPressed,
      isNull,
    );
  });

  testWidgets('editing changes its loans and extra', (tester) async {
    final car = loan('Car');
    final phone = loan('Phone');
    final id = debt({car, phone}, extra: 20000);
    await pump(tester, detail(id));
    await tap(tester, find.byTooltip('Edit'));
    expect(
      tester
          .widget<TextFormField>(field('Extra a month (optional)'))
          .controller!
          .text,
      '20,000',
    );
    await tap(tester, box('Phone'));
    await tester.enterText(field('Extra a month (optional)'), '');
    await tap(tester, find.text('Save changes'));
    expect(goals.debt(id).loans.single.loan.name, 'Car');
    expect(goals.debt(id).goal.extraMinor, isNull);
    expect(find.text('Removed'), findsOneWidget);
    expect(find.text('Put any extra here'), findsOneWidget);
  });

  testWidgets('an extra isn\'t carried into another currency', (tester) async {
    final car = loan('Car');
    final school = loan('School', owed: 10000, currency: 'USD');
    final id = debt({car, school}, extra: 20000);
    await pump(tester, form(id));
    await tap(tester, box('Car'));
    expect(
      tester
          .widget<TextFormField>(field('Extra a month (optional)'))
          .controller!
          .text,
      isEmpty,
    );
  });

  testWidgets('how sure it is shows in words', (tester) async {
    final car = loan('Car');
    final id = debt({car});
    final payment = repay(car, 30000);
    await pump(tester, detail(id));
    expect(find.text('At least 0%'), findsOneWidget);
    expect(find.text('Balance uncertain'), findsWidgets);
    expect(find.text('Split unknown'), findsOneWidget);
    expect(find.text('Needs a balance check'), findsOneWidget);
    expect(find.text('Put any extra here'), findsNothing);

    ledger.splitLoanRepayment(transactionId: payment, principalMinor: 28000);
    await pump(tester, detail(id));
    expect(find.text('28%'), findsOneWidget);
    expect(find.text('Balance uncertain'), findsNothing);

    ledger.refund(
      transactionId: payment,
      amountMinor: 1000,
      idempotencyKey: op(),
    );
    await pump(tester, detail(id));
    expect(find.textContaining('%'), findsNothing);
    expect(find.text('left of RWF 100,000'), findsOneWidget);
    await tap(tester, find.text('Car').first);
    expect(find.text('Partly corrected, not counted'), findsOneWidget);
    expect(find.text('Other changes'), findsOneWidget);
  });

  testWidgets('an estimate always says so', (tester) async {
    final rated = loan('Rated', rate: '18');
    final id = debt({rated});
    repay(rated, 30000);
    await pump(tester, detail(id));
    expect(find.text('About 29%'), findsOneWidget);
    expect(find.text('Estimated'), findsOneWidget);
    expect(find.text('About 29% repaid · balance estimated'), findsOneWidget);
    expect(find.text('Put any extra here\nBalance estimated'), findsOneWidget);
    await tap(tester, find.text('Rated').first);
    expect(find.textContaining('About RWF 29,'), findsOneWidget);
    expect(find.text('About 29%'), findsOneWidget);
  });

  testWidgets('a loan is confirmed settled, and the goal completed', (
    tester,
  ) async {
    final car = loan('Car');
    final id = debt({car});
    repay(car, 90000, principal: 90000);
    await pump(tester, detail(id));
    await tap(tester, find.text('Car').first);
    await tap(tester, find.text('Confirm settled'));
    expect(
      find.textContaining('RWF 10,000 is still on record.'),
      findsOneWidget,
    );
    await tap(tester, find.text('Cancel'));
    expect(goals.debt(id).loans.single.isSettled, isFalse);
    await tap(tester, find.text('Confirm settled'));
    await tap(tester, find.widgetWithText(TextButton, 'Confirm'));
    expect(find.text('Settled, confirmed by you'), findsOneWidget);
    expect(find.text('Still has a balance on record'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('More'));
    expect(find.text('Mark as completed'), findsNothing);

    repay(car, 10000, principal: 10000);
    await pump(tester, detail(id));
    expect(find.text('All settled'), findsOneWidget);
    expect(find.text('100%'), findsOneWidget);
    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Mark as completed'));
    expect(goals.debt(id).goal.status, GoalStatus.completed);
    expect(find.text('Completed'), findsWidgets);

    // Its loans are fixed until it's reopened.
    await tap(tester, find.byTooltip('Edit'));
    expect(find.byType(CheckboxListTile), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(tester, find.text('Car').first);
    expect(find.byTooltip('More'), findsNothing);
    await tap(tester, find.text('Not settled'));
    expect(find.text('Nothing left on record'), findsOneWidget);
  });

  testWidgets('a loan is removed, and can be opened', (tester) async {
    final car = loan('Car');
    final id = debt({car, loan('Phone')});
    await pump(tester, detail(id));
    await tap(tester, find.text('Car').first);
    await tap(tester, find.text('Open loan'));
    expect(find.byType(LoanDetailScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Remove from goal'));
    await tap(tester, find.widgetWithText(TextButton, 'Remove'));
    expect(find.byType(DebtDetailScreen), findsOneWidget);
    expect(goals.debt(id).loans.single.loan.name, 'Phone');
    expect(find.text('Removed'), findsOneWidget);
  });

  testWidgets('overdue comes before any extra', (tester) async {
    final car = loan('Car', owed: 300000);
    final phone = loan('Phone', owed: 80000);
    final id = debt({car, phone}, extra: 20000);
    ledger.setLoanInstallments(
      loanId: car,
      amountMinor: 10000,
      firstDueOn: calendarDay(2026, 11, 20),
    );
    await pump(tester, detail(id));
    expect(find.text('Keep paying every installment.'), findsOneWidget);
    expect(find.text('Put RWF 20,000 extra here'), findsOneWidget);

    now = DateTime.utc(2026, 11, 22, 10);
    await pump(tester, detail(id));
    expect(
      find.text('Pay overdue installments before anything extra.'),
      findsOneWidget,
    );
    expect(find.textContaining('extra here'), findsNothing);
    expect(find.text('Installment overdue'), findsWidgets);
  });

  testWidgets('a settled loan\'s installment is free for the next', (
    tester,
  ) async {
    final car = loan('Car', owed: 300000);
    final phone = loan('Phone', owed: 80000, installment: 15000);
    final id = debt({car, phone});
    repay(phone, 80000, principal: 80000);
    await pump(tester, detail(id));
    expect(find.textContaining('a month is free'), findsNothing);
    goals.confirmSettled(phone);
    await pump(tester, detail(id));
    expect(
      find.text(
        'Put any extra here\nRWF 15,000 a month is free from settled loans',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a paused goal gives no advice', (tester) async {
    final id = debt({loan('Car')});
    goals.pause(id);
    await pump(tester, detail(id));
    expect(find.text('Paused'), findsOneWidget);
    expect(find.text('Pay off first'), findsNothing);
  });

  testWidgets('it\'s archived, restored, and reopened for loans', (
    tester,
  ) async {
    final id = debt({loan('Car')});
    await pump(tester, detail(id));
    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Archive'));
    await tap(tester, find.widgetWithText(TextButton, 'Archive'));
    expect(goals.debt(id).goal.status, GoalStatus.archived);
    expect(find.text('No loans'), findsOneWidget);
    expect(find.byTooltip('Edit'), findsNothing);

    await pump(tester, list());
    await tap(tester, find.text('Archived').first);
    expect(find.text('1 loan removed'), findsOneWidget);
    await tap(tester, find.text('Debts'));
    await tap(tester, find.byTooltip('More'));
    await tap(tester, find.text('Restore'));
    expect(goals.debt(id).goal.status, GoalStatus.active);
  });

  testWidgets('currencies without a rate aren\'t added', (tester) async {
    final id = debt({
      loan('Car', owed: 200000),
      loan('School', owed: 10000, currency: 'USD'),
    }, extra: 20000);
    await pump(tester, list());
    expect(find.text('Total unavailable'), findsOneWidget);
    await pump(tester, detail(id));
    expect(find.text('Total unavailable'), findsOneWidget);
    expect(find.text('No recent rate for USD'), findsOneWidget);
    expect(find.text('USD 100.00'), findsWidgets);
    // Only in its own currency.
    expect(find.text('Put RWF 20,000 extra here'), findsOneWidget);

    ledger.rates.save(
      provider: 'Test',
      base: 'USD',
      effectiveAt: now,
      rates: {'RWF': '1500'},
    );
    await pump(tester, detail(id));
    expect(find.text('repaid of RWF 350,000'), findsOneWidget);
    expect(find.text('Rates from'), findsOneWidget);
  });

  testWidgets('Insights shows it in Progress', (tester) async {
    final car = loan('Car');
    debt({car}, name: 'Debt free');
    repay(car, 40000, principal: 40000);
    await pump(
      tester,
      InsightsScreen(ledger: ledger, privacyStore: privacy, now: () => now),
    );
    await tap(tester, find.text('Progress'));
    expect(find.text('Goals'), findsOneWidget);
    expect(find.text('Debt free'), findsOneWidget);
    expect(find.text('RWF 60,000 left of RWF 100,000'), findsOneWidget);
    await tap(tester, find.byTooltip('Hide amounts'));
    expect(find.text('RWF 60,000 left of RWF 100,000'), findsNothing);
    expect(find.text('40%'), findsOneWidget);
  });

  group('with amounts hidden', () {
    String all(WidgetTester tester) {
      final buffer = StringBuffer();
      for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
        buffer.writeln(text.text.toPlainText());
      }
      void visit(SemanticsNode node) {
        buffer.writeln('${node.label} ${node.value} ${node.hint}');
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(
        tester
            .binding
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
      );
      return buffer.toString();
    }

    late String id;
    late String car;

    setUp(() {
      privacy.hidden = true;
      car = loan('Car', owed: 312345, installment: 12345);
      final phone = loan('Phone', owed: 76543);
      final school = loan('School', owed: 54321, installment: 23456);
      final gone = loan('Gone', owed: 43210);
      id = debt({car, phone, school, gone}, extra: 23456);
      repay(car, 56789, principal: 45678);
      repay(car, 12345);
      repay(phone, 34567, principal: 34567);
      final partly = repay(phone, 12345, principal: 11111);
      ledger.refund(
        transactionId: partly,
        amountMinor: 2345,
        idempotencyKey: op(),
      );
      repay(school, 54321, principal: 54321);
      goals.confirmSettled(school);
      goals.removeLoan(id, gone);
      loan('Another', owed: 98765);
    });

    final amount = RegExp(r'RWF \d|\d{1,3},\d{3}|\d{5,}');

    for (final (name, build) in [
      ('the list', () => list() as Widget),
      ('a goal', () => detail(id)),
      ('a loan', () => one(id, car)),
      ('adding', () => form()),
    ]) {
      testWidgets('$name shows and reads out none', (tester) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, build());
        final hidden = all(tester);
        expect(amount.firstMatch(hidden)?.group(0), isNull, reason: hidden);
        expect(hidden, contains('hidden'));
        privacy.hidden = false;
        await pump(tester, build());
        expect(amount.hasMatch(all(tester)), isTrue);
        semantics.dispose();
      });
    }

    testWidgets('confirming and explaining don\'t give one away', (
      tester,
    ) async {
      await pump(tester, one(id, car));
      await tap(tester, find.text('Confirm settled'));
      expect(
        find.textContaining('RWF •••••• is still on record.'),
        findsOneWidget,
      );
      await tap(tester, find.text('Cancel'));
      await tap(tester, find.text('When added'));
      expect(find.text('What it owed on 10 Nov 2026.'), findsOneWidget);
    });

    testWidgets('editing keeps an extra that isn\'t shown', (tester) async {
      await pump(tester, form(id));
      expect(find.text('Leave empty to keep it'), findsOneWidget);
      await tester.enterText(field('Name'), 'Renamed');
      await tap(tester, find.text('Save changes'));
      expect(goals.debt(id).goal.name, 'Renamed');
      expect(goals.debt(id).goal.extraMinor, 23456);
    });
  });

  group('fits', () {
    late String id;
    late String car;

    setUp(() {
      car = loan('A long name for a car loan', owed: 123456789);
      final phone = loan('Phone', owed: 76543, installment: 12000);
      final rated = loan('Rated', owed: 900000, rate: '18');
      final gone = loan('Gone', owed: 43210);
      id = debt(
        {car, phone, rated, gone},
        name: 'A long name for paying everything off',
        extra: 23456,
      );
      repay(rated, 56789);
      repay(car, 12345);
      repay(phone, 76543, principal: 76543);
      goals.confirmSettled(phone);
      goals.removeLoan(id, gone);
      ledger.setLoanInstallments(
        loanId: rated,
        amountMinor: 10000,
        firstDueOn: calendarDay(2026, 11, 5),
      );
    });

    tearDown(() => RangaColors.use(lightPalette));

    for (final scale in [1.0, 2.0]) {
      for (final dark in [false, true]) {
        testWidgets('a small phone at ${scale}x${dark ? ', dark' : ''}', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          if (dark) RangaColors.use(darkPalette);
          for (final screen in <Widget>[
            list(),
            detail(id),
            one(id, car),
            form(id),
          ]) {
            await pump(
              tester,
              screen,
              size: const Size(320, 640),
              scale: scale,
            );
            expect(tester.takeException(), isNull, reason: '$screen');
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
            final scrollable = find.byType(Scrollable).first;
            for (var i = 0; i < 12; i++) {
              await tester.drag(scrollable, const Offset(0, -300));
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: '$screen');
            }
          }
          semantics.dispose();
        });
      }
    }
  });
}
