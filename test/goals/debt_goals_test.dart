import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/goals/debt_types.dart';
import 'package:tunga/goals/goal_book.dart';
import 'package:tunga/goals/goal_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late GoalBook goals;
  late DateTime now;
  late String bank;
  var key = 0;

  setUp(() {
    now = DateTime.utc(2026, 11, 10, 8);
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    goals = ledger.goals;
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

  void later([Duration by = const Duration(days: 1)]) => now = now.add(by);

  String loan(
    String name, {
    int owed = 100000,
    String currency = 'RWF',
    String? rate,
    DateTime? maturityOn,
    int? installment,
  }) => ledger.addLoan(
    name: name,
    lender: 'Lender',
    currency: currency,
    outstandingMinor: owed,
    rate: rate,
    interestFrom: rate == null ? null : DateTime.utc(2026, 11, 1),
    maturityOn: maturityOn,
    installmentMinor: installment,
    occurredAt: now,
  );

  String debt(Set<String> loans, {String name = 'Debts', int? extra}) =>
      goals.createDebt(
        name: name,
        loanIds: loans,
        extraMinor: extra,
        extraCurrency: extra == null ? null : 'RWF',
      );

  String repay(
    String loanId,
    int amount, {
    int? principal,
    int fee = 0,
    DateTime? at,
    String? from,
  }) => ledger.recordLoanRepayment(
    loanId: loanId,
    accountId: from ?? bank,
    amountMinor: amount,
    feeMinor: fee,
    principalMinor: principal,
    idempotencyKey: op(),
    occurredAt: at ?? now,
  );

  DebtProgress progress(String id) => goals.debt(id);
  DebtLoan link(String goalId, String loanId) =>
      progress(goalId).loans.firstWhere((link) => link.loan.id == loanId);

  void rates(Map<String, String> perDollar, {DateTime? at}) =>
      ledger.rates.save(
        provider: 'Test',
        base: 'USD',
        effectiveAt: at ?? now,
        rates: perDollar,
      );

  Matcher fails(GoalErrorCode code) =>
      throwsA(isA<GoalException>().having((e) => e.code, 'code', code));

  /// Everything a debt goal must leave alone.
  String books() => [
    for (final table in [
      'transactions',
      'ledger_entries',
      'ledger_accounts',
      'tracked_accounts',
      'loans',
      'loan_repayments',
      'planned_payments',
      'planned_settlements',
      'goal_allocation_events',
    ])
      database.db.select('SELECT * FROM $table').rows.toString(),
  ].join('\n');

  group('linking', () {
    test('records what each loan owes, and starts at nothing repaid', () {
      final car = loan('Car', owed: 300000);
      final phone = loan('Phone', owed: 80000);
      final id = debt({car, phone});
      final all = progress(id);
      expect(all.loans.map((l) => l.loan.name), ['Car', 'Phone']);
      expect(all.loans.first.baselineMinor, 300000);
      expect(all.loans.first.baselineAt, now);
      expect(all.loans.first.baselineQuality, BalanceQuality.recorded);
      expect(all.total!.baselineMinor, 380000);
      expect(all.total!.percent, 0);
      expect(all.total!.certainty, DebtCertainty.exact);
    });

    test('uses what\'s left, not what was borrowed', () {
      final car = ledger.addLoan(
        name: 'Car',
        lender: 'Lender',
        currency: 'RWF',
        outstandingMinor: 60000,
        originalMinor: 900000,
      );
      expect(link(debt({car}), car).baselineMinor, 60000);
    });

    test('needs a loan, active and with a balance', () {
      expect(() => debt({}), fails(GoalErrorCode.loanRequired));
      expect(() => debt({'none'}), fails(GoalErrorCode.notFound));
      final closed = loan('Closed');
      ledger.closeLoan(closed);
      expect(() => debt({closed}), fails(GoalErrorCode.loanNotEligible));
      final paid = loan('Paid', owed: 1000);
      repay(paid, 1000, principal: 1000);
      expect(() => debt({paid}), fails(GoalErrorCode.loanNotEligible));
      expect(goals.loadDebts(), isEmpty, reason: 'nothing half made');
    });

    test('a loan is in one goal at a time', () {
      final car = loan('Car');
      final phone = loan('Phone');
      final first = debt({car});
      expect(() => debt({car}), fails(GoalErrorCode.loanInAnotherGoal));
      expect(() => debt({phone, car}), fails(GoalErrorCode.loanInAnotherGoal));
      expect(goals.loansInGoals(), {car: first});
      goals.removeLoan(first, car);
      final second = debt({car, phone});
      expect(goals.loansInGoals(), {car: second, phone: second});
    });

    test('removed, it keeps its baseline; added back, it starts again', () {
      final car = loan('Car');
      final phone = loan('Phone');
      final id = debt({car, phone});
      later();
      repay(car, 30000, principal: 30000);
      later();
      goals.removeLoan(id, car);
      final removed = progress(id).removed.single;
      expect(removed.baselineMinor, 100000);
      expect(removed.removedLeftMinor, 70000);
      expect(removed.removedAt, now);
      expect(progress(id).total!.baselineMinor, 100000, reason: 'phone only');

      // What happens later doesn't change what it left with.
      later();
      repay(car, 10000, principal: 10000);
      expect(progress(id).removed.single.removedLeftMinor, 70000);

      later();
      goals.updateDebt(id: id, name: 'Debts', loanIds: {car, phone});
      expect(link(id, car).baselineMinor, 60000);
      expect(link(id, car).figures.percent, 0);
      expect(progress(id).removed, hasLength(1));
    });

    test('editing keeps a loan that stays, with an audit trail', () {
      final car = loan('Car');
      final phone = loan('Phone');
      final id = debt({car});
      later();
      repay(car, 30000, principal: 30000);
      goals.updateDebt(
        id: id,
        name: 'All loans',
        loanIds: {car, phone},
        targetOn: DateTime(2027, 6, 1),
        extraMinor: 20000,
        extraCurrency: 'RWF',
      );
      final edited = progress(id);
      expect(edited.goal.name, 'All loans');
      expect(edited.goal.targetOn, calendarDay(2027, 6, 1));
      expect(edited.goal.extraMinor, 20000);
      expect(link(id, car).baselineMinor, 100000);
      expect(link(id, car).figures.percent, 30);
      expect(link(id, phone).baselineMinor, 100000);
      expect(
        database.db
            .select(
              "SELECT field FROM audit_log WHERE entity_type = 'goal' "
              'AND entity_id = ?',
              [id],
            )
            .map((row) => row['field']),
        unorderedEquals([
          'name',
          'target_on',
          'extra_repayment_minor',
          'extra_repayment_currency',
        ]),
      );
      expect(
        () => goals.updateDebt(id: id, name: ' ', loanIds: {car}),
        fails(GoalErrorCode.nameRequired),
      );
      expect(
        () => goals.updateDebt(id: id, name: 'x', loanIds: {}),
        fails(GoalErrorCode.loanRequired),
      );
      expect(
        () => goals.updateDebt(
          id: id,
          name: 'x',
          loanIds: {car},
          extraMinor: 0,
          extraCurrency: 'RWF',
        ),
        fails(GoalErrorCode.invalidAmount),
      );
    });

    test('an edit that fails changes nothing', () {
      final car = loan('Car');
      final phone = loan('Phone');
      debt({phone}, name: 'Other');
      final id = debt({car});
      expect(
        () => goals.updateDebt(id: id, name: 'New', loanIds: {phone}),
        fails(GoalErrorCode.loanInAnotherGoal),
      );
      expect(progress(id).goal.name, 'Debts');
      expect(progress(id).loans.single.loan.id, car);
      expect(progress(id).removed, isEmpty);
    });

    test('savings and debt goals stay apart', () {
      final car = loan('Car');
      final id = debt({car});
      final saving = goals.create(
        name: 'Laptop',
        targetMinor: 1000,
        currency: 'RWF',
      );
      expect(goals.load().goals.single.goal.id, saving);
      expect(goals.loadDebts().single.goal.id, id);
      expect(() => goals.goal(id), fails(GoalErrorCode.notFound));
      expect(() => goals.debt(saving), fails(GoalErrorCode.notFound));
      expect(
        () => goals.allocate(
          goalId: id,
          accountId: bank,
          amountMinor: 1,
          operationId: op(),
        ),
        fails(GoalErrorCode.notFound),
      );
    });
  });

  group('progress', () {
    late String car;
    late String id;

    setUp(() {
      car = loan('Car');
      id = debt({car});
      later();
    });

    test('confirmed principal is exact, without interest or fees', () {
      repay(car, 45000, principal: 40000, fee: 500);
      final figures = link(id, car).figures;
      expect(figures.paidMinor, 45000);
      expect(figures.confirmedMinor, 40000);
      expect(figures.percent, 40);
      expect(figures.certainty, DebtCertainty.exact);
      expect(figures.outstandingMinor, 60000);
      expect(link(id, car).otherMinor, 0);
      expect(link(id, car).quality, BalanceQuality.recorded);
    });

    test('an unknown split isn\'t principal: at least what\'s confirmed', () {
      repay(car, 20000, principal: 20000);
      repay(car, 30000);
      final figures = link(id, car).figures;
      expect(figures.percent, 20);
      expect(figures.certainty, DebtCertainty.atLeast);
      expect(figures.unknownMinor, 30000);
      expect(figures.paidMinor, 50000);
      expect(figures.hasOther, isFalse);
      expect(link(id, car).quality, BalanceQuality.incomplete);
      expect(link(id, car).state, DebtState.uncertain);
    });

    test('an estimate says about, until the lender\'s figure replaces it', () {
      final rated = loan('Rated', rate: '18');
      final goal = debt({rated}, name: 'Rated');
      later();
      final payment = repay(rated, 30000);
      final estimated = link(goal, rated).figures;
      expect(estimated.confirmedMinor, 0);
      expect(estimated.estimatedMinor, inInclusiveRange(29000, 29999));
      expect(estimated.percent, 29);
      expect(estimated.certainty, DebtCertainty.about);
      expect(link(goal, rated).quality, BalanceQuality.estimated);
      expect(link(goal, rated).otherMinor, 0);

      ledger.splitLoanRepayment(transactionId: payment, principalMinor: 25000);
      final confirmed = link(goal, rated).figures;
      expect(confirmed.estimatedMinor, 0);
      expect(confirmed.percent, 25);
      expect(confirmed.certainty, DebtCertainty.exact);
    });

    test('estimated beside unknown: only confirmed principal counts', () {
      final rated = loan('Rated', rate: '18');
      final goal = debt({rated}, name: 'Rated');
      later();
      repay(rated, 30000);
      final unsplit = repay(rated, 10000, principal: 10000);
      ledger.updateLoan(id: rated, name: 'Rated', lender: 'Lender');
      repay(rated, 5000);
      final figures = link(goal, rated).figures;
      expect(unsplit, isNotEmpty);
      expect(figures.certainty, DebtCertainty.atLeast);
      expect(figures.percent, 10);
      expect(figures.repaidMinor, 10000);
    });

    test('a hundred only when all of it is repaid', () {
      repay(car, 99999, principal: 99999);
      expect(link(id, car).figures.percent, 99);
      repay(car, 1, principal: 1);
      expect(link(id, car).figures.percent, 100);
    });

    test('a repayment from before doesn\'t count', () {
      repay(car, 10000, principal: 10000, at: DateTime.utc(2026, 11, 5));
      final figures = link(id, car).figures;
      expect(figures.paidMinor, 0);
      expect(figures.percent, isNull);
      expect(figures.certainty, DebtCertainty.unknown);
      expect(link(id, car).otherMinor, 10000);
    });

    test('one from before, split later, is another change', () {
      final old = loan('Old');
      final payment = repay(old, 20000);
      later();
      final goal = debt({old}, name: 'Old');
      expect(link(goal, old).baselineQuality, BalanceQuality.incomplete);
      expect(link(goal, old).figures.percent, 0);
      later();
      ledger.splitLoanRepayment(transactionId: payment, principalMinor: 15000);
      expect(link(goal, old).figures.percent, isNull);
      expect(link(goal, old).otherMinor, 15000);
      expect(link(goal, old).figures.confirmedMinor, 0);
    });

    test('made the day it was added, but recorded after, it counts', () {
      final phone = loan('Phone');
      final payment = repay(
        phone,
        5000,
        principal: 5000,
        at: now.subtract(const Duration(hours: 2)),
      );
      later(const Duration(minutes: 5));
      final goal = debt({phone}, name: 'Phone');
      expect(payment, isNotEmpty);
      expect(link(goal, phone).figures.paidMinor, 0, reason: 'in the baseline');
      expect(link(goal, phone).baselineMinor, 95000);
      later(const Duration(minutes: 5));
      repay(
        phone,
        9500,
        principal: 9500,
        at: now.subtract(const Duration(hours: 1)),
      );
      expect(link(goal, phone).figures.percent, 10);
      expect(link(goal, phone).otherMinor, 0);
    });

    test('a full reversal or refund takes the progress back', () {
      final first = repay(car, 30000, principal: 30000);
      final second = repay(car, 20000, principal: 20000, fee: 100);
      expect(link(id, car).figures.percent, 50);
      ledger.reverse(transactionId: first, idempotencyKey: op());
      expect(link(id, car).figures.percent, 20);
      expect(link(id, car).otherMinor, 0);
      ledger.refund(transactionId: second, idempotencyKey: op());
      expect(link(id, car).figures.percent, 0);
      expect(link(id, car).outstandingMinor, 100000);
    });

    test('a refund in two parts is a full one', () {
      final payment = repay(car, 30000, principal: 30000);
      ledger.refund(
        transactionId: payment,
        amountMinor: 10000,
        idempotencyKey: op(),
      );
      ledger.refund(transactionId: payment, idempotencyKey: op());
      expect(link(id, car).figures.percent, 0);
      expect(link(id, car).otherMinor, 0);
    });

    test('a partly corrected one is kept apart, with no percentage', () {
      repay(car, 20000, principal: 20000);
      final payment = repay(car, 30000, principal: 30000);
      ledger.refund(
        transactionId: payment,
        amountMinor: 10000,
        idempotencyKey: op(),
      );
      final it = link(id, car);
      expect(it.figures.confirmedMinor, 20000);
      expect(it.figures.paidMinor, 20000);
      expect(it.figures.percent, isNull);
      expect(it.quality, BalanceQuality.incomplete);
      expect(it.since.where((r) => r.isPartlyCorrected), hasLength(1));
      // Its principal is still off the loan.
      expect(it.outstandingMinor, 50000);
    });

    test('a partly corrected one with no split leaves no percentage', () {
      final payment = repay(car, 30000);
      ledger.refund(
        transactionId: payment,
        amountMinor: 10000,
        idempotencyKey: op(),
      );
      expect(link(id, car).otherMinor, 0);
      expect(link(id, car).figures.percent, isNull);
    });

    test('unlinking a payment from the loan takes it out', () {
      final payment = repay(car, 30000, principal: 30000);
      ledger.unlinkLoanRepayment(payment);
      expect(link(id, car).figures.percent, 0);
      expect(link(id, car).otherMinor, 0);
    });

    test('reads the same repayments as the loan does', () {
      repay(car, 30000, principal: 28000, fee: 100);
      repay(car, 10000);
      final reversed = repay(car, 5000, principal: 5000);
      ledger.reverse(transactionId: reversed, idempotencyKey: op());
      String of(String id, int paid, int? principal, bool estimated) =>
          '$id $paid $principal $estimated';
      expect(
        link(id, car).repayments.map(
          (r) =>
              of(r.transactionId, r.paidMinor, r.principalMinor, r.isEstimated),
        ),
        ledger
            .loanRepayments(car)
            .map(
              (r) => of(
                r.transactionId,
                r.paidMinor,
                r.principalMinor,
                r.isEstimated,
              ),
            ),
      );
    });

    test('together, the least certain loan decides', () {
      final phone = loan('Phone');
      final rated = loan('Rated', rate: '18');
      final goal = debt({phone, rated}, name: 'Both');
      later();
      repay(phone, 50000, principal: 50000);
      expect(progress(goal).total!.percent, 25);
      expect(progress(goal).total!.certainty, DebtCertainty.exact);
      repay(rated, 30000);
      expect(progress(goal).total!.certainty, DebtCertainty.about);
      expect(progress(goal).total!.percent, inInclusiveRange(39, 40));
      repay(phone, 1000);
      expect(progress(goal).total!.certainty, DebtCertainty.atLeast);
      expect(progress(goal).total!.percent, 25);
      repay(phone, 1000, principal: 1000, at: DateTime.utc(2026, 11, 2));
      expect(progress(goal).total!.certainty, DebtCertainty.unknown);
      expect(progress(goal).total!.percent, isNull);
    });

    test('changes that cancel out still leave no percentage', () {
      final phone = loan('Phone');
      final goal = debt({phone}, name: 'Phone');
      later();
      repay(phone, 1000, principal: 1000, at: DateTime.utc(2026, 11, 2));
      final total = progress(goal).total!;
      final opposite = DebtFigures(
        currency: 'RWF',
        baselineMinor: 100000,
        outstandingMinor: 101000,
        paidMinor: 0,
        confirmedMinor: 0,
        estimatedMinor: 0,
        unknownMinor: 0,
        hasUnknown: false,
        hasOther: true,
      );
      expect((total + opposite).percent, isNull);

      final clean = link(id, car).figures;
      expect(clean.percent, 0);
      expect((clean + opposite).percent, isNull);
      expect((opposite + clean).percent, isNull);
    });
  });

  group('settled', () {
    late String car;
    late String id;

    setUp(() {
      car = loan('Car');
      id = debt({car});
      later();
    });

    test('a zero balance isn\'t settled until confirmed', () {
      repay(car, 100000, principal: 100000);
      expect(link(id, car).state, DebtState.nothingLeft);
      expect(link(id, car).isFinished, isFalse);
      expect(() => goals.complete(id), fails(GoalErrorCode.targetNotReached));
      goals.confirmSettled(car);
      expect(link(id, car).state, DebtState.settled);
      expect(link(id, car).isFinished, isTrue);
      goals.complete(id);
      expect(progress(id).goal.status, GoalStatus.completed);
      expect(progress(id).goal.completedAt, now);
    });

    test('a closed loan isn\'t settled', () {
      ledger.closeLoan(car);
      expect(link(id, car).state, DebtState.closed);
      expect(progress(id).isFinished, isFalse);
      expect(progress(id).snowball.isEmpty, isTrue);
    });

    test('with a balance left, it doesn\'t finish until that\'s corrected', () {
      repay(car, 90000, principal: 90000);
      goals.confirmSettled(car);
      expect(link(id, car).state, DebtState.settled);
      expect(link(id, car).isFinished, isFalse);
      expect(link(id, car).needsCheck, isFalse);
      expect(() => goals.complete(id), fails(GoalErrorCode.targetNotReached));
      later();
      repay(car, 10000, principal: 10000);
      expect(link(id, car).isFinished, isTrue);
      expect(link(id, car).needsCheck, isFalse, reason: 'it was corrected');
      goals.complete(id);
    });

    test('a different balance left says to check it, without revoking', () {
      repay(car, 90000, principal: 90000);
      goals.confirmSettled(car);
      later();
      repay(car, 4000, principal: 4000);
      expect(link(id, car).needsCheck, isTrue);
      expect(link(id, car).isSettled, isTrue);
    });

    test('a repayment after it was settled says to check it', () {
      repay(car, 100000, principal: 100000);
      goals.confirmSettled(car);
      expect(link(id, car).needsCheck, isFalse);
      later();
      repay(car, 5000);
      expect(link(id, car).needsCheck, isTrue);
      expect(link(id, car).isFinished, isTrue);
    });

    test('a reversal after it was completed shows, and stays completed', () {
      final payment = repay(car, 100000, principal: 100000);
      goals.confirmSettled(car);
      goals.complete(id);
      later();
      ledger.reverse(transactionId: payment, idempotencyKey: op());
      expect(progress(id).goal.status, GoalStatus.completed);
      expect(progress(id).needsCheck, isTrue);
      expect(progress(id).isFinished, isFalse);
    });

    test('is confirmed once, and can be taken back', () {
      goals.confirmSettled(car);
      final first = link(id, car).settlement!.confirmedAt;
      later();
      goals.confirmSettled(car);
      expect(link(id, car).settlement!.confirmedAt, first);
      expect(link(id, car).settlement!.leftMinor, 100000);
      goals.revokeSettled(car);
      expect(link(id, car).isSettled, isFalse);
      goals.revokeSettled(car);
      goals.confirmSettled(car);
      expect(link(id, car).settlement!.confirmedAt, now);
      expect(
        database.db.select('SELECT * FROM loan_settlement_confirmations'),
        hasLength(2),
      );
    });

    test('only for a loan in a goal', () {
      final other = loan('Other');
      expect(() => goals.confirmSettled(other), fails(GoalErrorCode.notFound));
    });

    test('isn\'t principal, and changes nothing about the loan', () {
      repay(car, 40000, principal: 40000);
      final before = books();
      goals.confirmSettled(car);
      expect(link(id, car).figures.percent, 40);
      expect(link(id, car).figures.confirmedMinor, 40000);
      expect(link(id, car).figures.hasOther, isFalse);
      expect(books(), before);
    });

    test('is forgotten when the loan is being repaid again', () {
      goals.confirmSettled(car);
      goals.removeLoan(id, car);
      final again = debt({car}, name: 'Again');
      expect(link(again, car).isSettled, isFalse);
    });

    test('every loan has to be', () {
      final phone = loan('Phone', owed: 1000);
      goals.updateDebt(id: id, name: 'Debts', loanIds: {car, phone});
      later();
      repay(phone, 1000, principal: 1000);
      goals.confirmSettled(phone);
      expect(progress(id).isFinished, isFalse);
      repay(car, 100000, principal: 100000);
      goals.confirmSettled(car);
      expect(progress(id).isFinished, isTrue);
    });
  });

  group('status', () {
    test('pausing keeps everything', () {
      final car = loan('Car');
      final id = debt({car});
      goals.pause(id);
      expect(progress(id).goal.status, GoalStatus.paused);
      expect(progress(id).loans, hasLength(1));
      goals.resume(id);
      expect(progress(id).goal.status, GoalStatus.active);
    });

    test('archiving frees its loans and keeps their baselines', () {
      final car = loan('Car');
      final id = debt({car});
      later();
      repay(car, 10000, principal: 10000);
      goals.archive(id);
      expect(progress(id).loans, isEmpty);
      expect(progress(id).total, isNull);
      expect(progress(id).removed.single.baselineMinor, 100000);
      expect(progress(id).removed.single.removedLeftMinor, 90000);
      expect(
        () => goals.updateDebt(id: id, name: 'x', loanIds: {car}),
        fails(GoalErrorCode.wrongStatus),
      );
      debt({car}, name: 'Another');
      goals.restore(id);
      expect(progress(id).goal.status, GoalStatus.active);
      expect(progress(id).loans, isEmpty);
      expect(progress(id).isFinished, isFalse);
      expect(() => goals.complete(id), fails(GoalErrorCode.targetNotReached));
    });

    test('a completed goal\'s loans change only once reopened', () {
      final car = loan('Car', owed: 1000);
      final phone = loan('Phone');
      final id = debt({car});
      later();
      repay(car, 1000, principal: 1000);
      goals.confirmSettled(car);
      goals.complete(id);
      expect(
        () => goals.updateDebt(id: id, name: 'x', loanIds: {car, phone}),
        fails(GoalErrorCode.wrongStatus),
      );
      expect(() => goals.removeLoan(id, car), fails(GoalErrorCode.wrongStatus));
      goals.updateDebt(id: id, name: 'Done', loanIds: {car});
      expect(progress(id).goal.name, 'Done');
      goals.reopen(id);
      expect(progress(id).goal.completedAt, isNull);
      goals.updateDebt(id: id, name: 'Done', loanIds: {car, phone});
    });
  });

  group('snowball', () {
    List<List<String>> order(String id) => [
      for (final order in progress(id).snowball.orders)
        [for (final link in order) link.loan.name],
    ];

    test('smallest first, then the earlier end, then the name', () {
      final id = debt({
        loan('Big', owed: 300000),
        loan('Small', owed: 50000),
        loan('Beta', owed: 90000),
        loan('alpha', owed: 90000),
        loan('Ends', owed: 90000, maturityOn: DateTime.utc(2028, 1, 1)),
        loan('Soon', owed: 90000, maturityOn: DateTime.utc(2027, 1, 1)),
      });
      expect(order(id), [
        ['Small', 'Soon', 'Ends', 'alpha', 'Beta', 'Big'],
      ]);
    });

    test('the balance now decides, not the one it started with', () {
      final big = loan('Big', owed: 300000);
      final small = loan('Small', owed: 50000);
      final id = debt({big, small});
      later();
      repay(big, 260000, principal: 260000);
      expect(order(id), [
        ['Big', 'Small'],
      ]);
    });

    test('an incomplete balance isn\'t ranked, and is listed', () {
      final unsure = loan('Unsure', owed: 10000);
      final sure = loan('Sure', owed: 90000);
      final id = debt({unsure, sure});
      later();
      repay(unsure, 1000);
      expect(order(id), [
        ['Sure'],
      ]);
      expect(progress(id).snowball.unranked.single.loan.name, 'Unsure');
    });

    test('closed, settled and empty ones are left out', () {
      final closed = loan('Closed');
      final settled = loan('Settled');
      final empty = loan('Empty', owed: 1000);
      final id = debt({closed, settled, empty, loan('Left')});
      later();
      ledger.closeLoan(closed);
      goals.confirmSettled(settled);
      repay(empty, 1000, principal: 1000);
      expect(order(id), [
        ['Left'],
      ]);
      // A zero balance isn't settled, so its installment isn't free yet.
      expect(
        progress(id).loans.firstWhere((l) => l.loan.name == 'Empty').isFinished,
        isFalse,
      );
    });

    test('an overdue installment comes first', () {
      final car = loan('Car');
      final phone = loan('Phone');
      final id = debt({car, phone});
      ledger.setLoanInstallments(
        loanId: car,
        amountMinor: 10000,
        firstDueOn: calendarDay(2026, 11, 20),
      );
      expect(progress(id).snowball.overdue, isEmpty);
      now = DateTime.utc(2026, 11, 20, 12);
      expect(progress(id).snowball.overdue, isEmpty, reason: 'due today');
      now = DateTime.utc(2026, 11, 21, 12);
      expect(progress(id).snowball.overdue.single.loan.name, 'Car');
      final payment = repay(car, 10000, principal: 9000);
      ledger.plans.settle(
        planId: ledger.loanPlan(car)!.id,
        dueOn: calendarDay(2026, 11, 20),
        transactionId: payment,
        amountMinor: 10000,
      );
      expect(progress(id).snowball.overdue, isEmpty);
    });

    test('a partly paid late installment is still overdue', () {
      final car = loan('Car');
      final id = debt({car});
      ledger.setLoanInstallments(
        loanId: car,
        amountMinor: 10000,
        firstDueOn: calendarDay(2026, 11, 20),
      );
      now = DateTime.utc(2026, 11, 21, 12);
      ledger.plans.settle(
        planId: ledger.loanPlan(car)!.id,
        dueOn: calendarDay(2026, 11, 20),
        transactionId: repay(car, 4000, principal: 4000),
        amountMinor: 4000,
      );
      expect(progress(id).snowball.overdue, hasLength(1));
    });
  });

  group('several currencies', () {
    late String rwf;
    late String usd;
    late String id;
    late String dollars;

    setUp(() {
      dollars = ledger.createAccount(
        name: 'Dollars',
        type: TrackedAccountType.bank,
        institution: 'Made up',
        currency: 'USD',
        openingBalanceMinor: 1000000,
        openedAt: DateTime.utc(2026, 1, 1),
      );
      rwf = loan('Car', owed: 200000);
      // 100 dollars.
      usd = loan('School', owed: 10000, currency: 'USD');
      id = debt({rwf, usd});
    });

    test('aren\'t added without every rate', () {
      final it = progress(id);
      expect(it.total, isNull);
      expect(it.missingRates, ['USD']);
      expect(it.loans, hasLength(2));
      expect(it.snowball.orders, hasLength(2));
      expect(it.snowball.firstFor('USD')!.loan.name, 'School');
      expect(it.snowball.firstFor('RWF')!.loan.name, 'Car');
    });

    test('add up in the reporting currency, with the rate\'s date', () {
      rates({'RWF': '1500'});
      final it = progress(id);
      expect(it.total!.currency, 'RWF');
      expect(it.total!.baselineMinor, 350000);
      expect(it.ratesAsOf, now);
      expect(it.snowball.orders.single.map((l) => l.loan.name), [
        'School',
        'Car',
      ]);
      ledger.reportingCurrency = 'USD';
      expect(progress(id).total!.currency, 'USD');
      expect(progress(id).total!.baselineMinor, 23333);
    });

    test('a rate more than 7 days old isn\'t used', () {
      rates({'RWF': '1500'});
      later(const Duration(days: 7));
      expect(progress(id).total, isNotNull);
      later(const Duration(seconds: 1));
      final it = progress(id);
      expect(it.total, isNull);
      expect(it.missingRates, ['USD']);
      expect(it.snowball.orders, hasLength(2));
    });

    test('a rate change isn\'t a repayment', () {
      rates({'RWF': '1500'});
      later();
      repay(usd, 5000, principal: 5000, from: dollars);
      expect(progress(id).total!.percent, 21, reason: '75,000 of 350,000');
      final paid = progress(id).loans.last.figures.percent;
      later();
      rates({'RWF': '3000'});
      final it = progress(id);
      expect(it.loans.last.figures.percent, paid);
      expect(it.total!.certainty, DebtCertainty.exact);
      // Worked out again at one rate: 150,000 of 500,000.
      expect(it.total!.percent, 30);
    });

    test('one currency needs no rate, whatever the reporting one', () {
      ledger.reportingCurrency = 'RWF';
      goals.removeLoan(id, rwf);
      expect(progress(id).total!.currency, 'USD');
      expect(progress(id).total!.baselineMinor, 10000);
      expect(progress(id).ratesAsOf, isNull);
      expect(progress(id).snowball.orders, hasLength(1));
    });

    test('a settled loan\'s currency doesn\'t stop the order', () {
      goals.confirmSettled(usd);
      expect(progress(id).total, isNull);
      expect(progress(id).snowball.orders.single.single.loan.name, 'Car');
    });
  });

  group('the database', () {
    late String car;
    late String id;

    setUp(() {
      car = loan('Car');
      id = debt({car});
    });

    void insert(String goalId, String loanId, {String currency = 'RWF'}) =>
        database.db.execute(
          'INSERT INTO goal_loans (id, goal_id, loan_id, baseline_minor, '
          'baseline_currency, baseline_at, baseline_quality) '
          "VALUES (?, ?, ?, 1, ?, '2026-11-10', 'RECORDED')",
          [op(), goalId, loanId, currency],
        );

    final refused = throwsA(isA<SqliteException>());

    test('refuses links that make no sense', () {
      final saving = goals.create(
        name: 'Laptop',
        targetMinor: 1000,
        currency: 'RWF',
      );
      final phone = loan('Phone');
      expect(() => insert(saving, phone), refused);
      expect(() => insert(id, phone, currency: 'USD'), refused);
      expect(() => insert(id, 'none'), refused);
      expect(() => insert(id, car), refused, reason: 'already in it');
      final other = debt({loan('Other')}, name: 'Other');
      expect(() => insert(other, car), refused, reason: 'in another goal');
      insert(id, phone);
    });

    test('keeps baselines, removals and confirmations for good', () {
      goals.confirmSettled(car);
      for (final sql in [
        'UPDATE goal_loans SET baseline_minor = 5',
        "UPDATE goal_loans SET baseline_at = '2020-01-01'",
        'DELETE FROM goal_loans',
        'UPDATE loan_settlement_confirmations '
            'SET recorded_outstanding_minor = 1',
        'DELETE FROM loan_settlement_confirmations',
        "UPDATE goal_loans SET unlinked_at = '2026-11-11'",
      ]) {
        expect(() => database.db.execute(sql), refused, reason: sql);
      }
      goals.revokeSettled(car);
      expect(
        () => database.db.execute(
          'UPDATE loan_settlement_confirmations SET revoked_at = NULL',
        ),
        refused,
      );
      goals.removeLoan(id, car);
      expect(
        () => database.db.execute(
          'UPDATE goal_loans SET unlinked_at = NULL, '
          'unlinked_outstanding_minor = NULL',
        ),
        refused,
      );
    });

    test('a loan in a goal can\'t be deleted', () {
      expect(
        () => database.db.execute('DELETE FROM loans WHERE id = ?', [car]),
        refused,
      );
    });
  });

  test('nothing a debt goal does touches the books', () {
    final car = loan('Car');
    final phone = loan('Phone', owed: 5000);
    repay(phone, 5000, principal: 4000);
    repay(car, 1000);
    final before = books();
    final worth = ledger.netWorth();
    final id = debt({car, phone}, extra: 20000);
    goals.pause(id);
    goals.resume(id);
    goals.confirmSettled(car);
    goals.revokeSettled(car);
    goals.confirmSettled(phone);
    goals.removeLoan(id, car);
    goals.updateDebt(id: id, name: 'All', loanIds: {car, phone});
    goals.archive(id);
    goals.restore(id);
    goals.loadDebts();
    expect(books(), before);
    expect(ledger.netWorth(), worth);
    expect(goals.funding().every((f) => f.reservedMinor == 0), isTrue);
    expect(database.db.select('PRAGMA foreign_key_check'), isEmpty);
  });

  test('a goal and its loans are there after a restart', () {
    final car = loan('Car');
    final id = debt({car}, extra: 20000);
    goals.confirmSettled(car);
    database.reopen();
    ledger = Ledger(database.db, now: () => now);
    goals = ledger.goals;
    expect(progress(id).goal.extraMinor, 20000);
    expect(link(id, car).baselineMinor, 100000);
    expect(link(id, car).isSettled, isTrue);
  });
}
