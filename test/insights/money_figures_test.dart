import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/insights/money_figures.dart';
import 'package:tunga/insights/month_bounds.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String bank;
  // Midday in Rwanda on 14 Nov 2026.
  final now = DateTime.utc(2026, 11, 14, 10);
  final november = DateTime(2026, 11);

  DateTime on(int day, [int hour = 12, int month = 11]) =>
      DateTime(2026, month, day, hour);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 500000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'My bank',
      openingBalanceMinor: 900000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  MoneyFigures figures([DateTime? month, String? accountId]) {
    final bounds = monthBounds(month ?? november);
    return MoneyFigures.of(
      ledger.activities(from: bounds.from, until: bounds.until),
      ledger.moneyLinks(),
      accountId: accountId,
    );
  }

  /// Every tracked account's lines for the month, apart from transfers between
  /// the person's own accounts (their fees still count), opening balances and
  /// adjustments: worked out straight from the entries, apart from the figures.
  Map<String, int> movements([DateTime? month]) {
    final bounds = monthBounds(month ?? november);
    return {
      for (final row in database.db.select(
        '''
        SELECT e.currency, SUM(e.amount_minor) AS total
        FROM ledger_entries e
        JOIN tracked_accounts ta ON ta.ledger_account_id = e.ledger_account_id
        JOIN transactions t ON t.id = e.transaction_id
        LEFT JOIN transactions o ON o.id = t.reverses_transaction_id
        WHERE t.occurred_at >= ? AND t.occurred_at < ?
          AND t.type NOT IN ('OPENING_BALANCE', 'ADJUSTMENT')
          AND COALESCE(o.type, t.type) NOT IN ('OPENING_BALANCE', 'ADJUSTMENT')
          AND NOT (COALESCE(o.type, t.type) = 'TRANSFER'
                   AND e.line = 'PRINCIPAL'
                   AND NOT EXISTS (
                     SELECT 1 FROM ledger_entries le
                     JOIN loans l ON l.ledger_account_id = le.ledger_account_id
                     WHERE le.transaction_id = COALESCE(o.id, t.id)))
        GROUP BY e.currency
        ''',
        [
          bounds.from.toUtc().toIso8601String(),
          bounds.until.toUtc().toIso8601String(),
        ],
      ))
        if (row['total'] as int != 0)
          row['currency'] as String: row['total'] as int,
    };
  }

  /// Nothing disappears: Net is what the accounts moved, in each currency.
  void expectReconciles([DateTime? month]) {
    final net = figures(month).net..removeWhere((_, value) => value == 0);
    expect(net, movements(month));
  }

  group('everyday money', () {
    test('income, payments and their fees', () {
      ledger.recordIncome(
        accountId: bank,
        amountMinor: 850000,
        idempotencyKey: 'salary',
        occurredAt: on(2),
      );
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 30000,
        feeMinor: 250,
        counterpartyName: 'Market',
        categoryId: 'category:food',
        idempotencyKey: 'food',
        occurredAt: on(3),
      );
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        categoryId: 'category:transport',
        idempotencyKey: 'moto',
        occurredAt: on(4),
      );

      final month = figures();
      expect(month.received, {'RWF': 850000});
      expect(month.spent, {'RWF': 35250});
      expect(month.fees, {'RWF': 250});
      expect(month.borrowed, isEmpty);
      expect(month.loanPayments, isEmpty);
      expect(month.net, {'RWF': 814750});
      expect(month.feeTransactionCount, 1);
      expectReconciles();
    });

    test('a month with no income has a real zero, and Net below it', () {
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: 'moto',
        occurredAt: on(4),
      );

      final month = figures();
      expect(month.received['RWF'] ?? 0, 0);
      expect(month.net, {'RWF': -5000});
      expectReconciles();
    });

    test('every figure lists the transactions behind it', () {
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 3000,
        feeMinor: 100,
        counterpartyName: 'Shop',
        idempotencyKey: 'shop',
        occurredAt: on(5),
      );

      final parts = figures().parts;
      expect(parts.map((part) => part.transactionId).toSet(), {paid});
      // A payment's fee stays in its category.
      expect(parts.map((part) => part.categoryKey).toSet(), {
        'category:uncategorized_expense',
      });
    });
  });

  group('transfers', () {
    test("between the person's own accounts, only the fee counts", () {
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 100000,
        feeMinor: 1500,
        idempotencyKey: 'move',
        occurredAt: on(6),
      );

      final month = figures();
      expect(month.received['RWF'] ?? 0, 0);
      expect(month.spent, {'RWF': 1500});
      expect(month.fees, {'RWF': 1500});
      expect(month.net, {'RWF': -1500});
      expect(month.feeTransactionCount, 1);
      expect(month.parts.single.categoryKey, feeLinesKey);
      expectReconciles();
    });

    test('a month with only transfers has only their fees', () {
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 20000,
        idempotencyKey: 'move',
        occurredAt: on(6),
      );

      expect(figures().isEmpty, isTrue);
      expectReconciles();
    });

    test('between currencies, the amounts moved never count', () {
      final dollars = ledger.createAccount(
        name: 'Dollars',
        type: TrackedAccountType.bank,
        institution: 'My bank',
        currency: 'USD',
        openingBalanceMinor: 100000,
        openedAt: DateTime.utc(2026, 1, 1),
      );
      ledger.recordTransfer(
        fromAccountId: dollars,
        toAccountId: wallet,
        amountMinor: 10000,
        receivedMinor: 145000,
        feeMinor: 200,
        idempotencyKey: 'exchange',
        occurredAt: on(7),
      );

      final month = figures();
      expect(month.spent, {'USD': 200});
      expect(month.received, isEmpty);
      expect(month.net, {'USD': -200});
      expectReconciles();
    });

    test('for one account, a transfer is money in or out of it', () {
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 20000,
        feeMinor: 300,
        idempotencyKey: 'move',
        occurredAt: on(6),
      );

      expect(figures(null, wallet).received, {'RWF': 20000});
      expect(figures(null, bank).spent, {'RWF': 20300});
    });

    test('reversing a transfer gives its fee back', () {
      final move = ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 20000,
        feeMinor: 300,
        idempotencyKey: 'move',
        occurredAt: on(6),
      );
      ledger.reverse(
        transactionId: move,
        idempotencyKey: 'undo',
        occurredAt: on(7),
      );

      final month = figures();
      expect(month.spent, isEmpty);
      expect(month.fees, isEmpty);
      expect(month.feeTransactionCount, 0);
      expect(figures(null, bank).spent, isEmpty);
      expectReconciles();
    });
  });

  group('loans', () {
    test('money received into an account is Borrowed, not Received', () {
      ledger.addLoan(
        name: 'Car loan',
        lender: 'My bank',
        currency: 'RWF',
        outstandingMinor: 2000000,
        receivedIntoAccountId: bank,
        occurredAt: on(1),
      );

      final month = figures();
      expect(month.borrowed, {'RWF': 2000000});
      expect(month.received, isEmpty);
      expect(month.net, {'RWF': 2000000});
      expectReconciles();
    });

    test('a payout read from a text is Borrowed, once', () {
      final payments = PaymentOrchestrator(
        database.db,
        ledger,
        const RailRegistry([]),
        now: () => now,
      );
      // Made up, in M-Money's format.
      payments.receiveMessage(
        'You have received 100000 RWF from Test Loan (*********001) on your '
        'mobile money account at 2026-11-14 15:04:02. Message from sender: . '
        'Your new balance:600000 RWF. Financial Transaction Id: 31600000101.',
      );
      final payout = ledger.loanPayouts().single;
      expect(figures().received, {'RWF': 100000});

      ledger.addLoan(
        name: 'Test Loan',
        lender: 'Test Loan',
        currency: 'RWF',
        outstandingMinor: payout.amountMinor,
        payoutTransactionId: payout.transactionId,
      );

      final month = figures();
      expect(month.borrowed, {'RWF': 100000});
      expect(month.received['RWF'] ?? 0, 0);
      expectReconciles();
    });

    group('a repayment', () {
      late String loan;

      setUp(() {
        loan = ledger.addLoan(
          name: 'Car loan',
          lender: 'My bank',
          currency: 'RWF',
          outstandingMinor: 3750000,
          rate: '14',
          interestFrom: DateTime.utc(2026, 10, 1),
          occurredAt: DateTime.utc(2026, 10, 1),
        );
      });

      test('with a given split counts in full as a loan payment', () {
        ledger.recordLoanRepayment(
          loanId: loan,
          accountId: bank,
          amountMinor: 150000,
          feeMinor: 500,
          principalMinor: 120000,
          idempotencyKey: 'repay',
          occurredAt: on(8),
        );

        final month = figures();
        expect(month.loanPayments, {'RWF': 150000});
        expect(month.spent, {'RWF': 500});
        expect(month.fees, {'RWF': 500});
        expect(month.net, {'RWF': -150500});
        expectReconciles();
      });

      test('with a worked-out split, the same', () {
        ledger.recordLoanRepayment(
          loanId: loan,
          accountId: bank,
          amountMinor: 150000,
          idempotencyKey: 'repay',
          occurredAt: on(8),
        );
        expect(ledger.loanRepayments(loan).single.isEstimated, isTrue);

        expect(figures().loanPayments, {'RWF': 150000});
        expect(figures().spent, isEmpty);
        expectReconciles();
      });

      test('with no split, the same, and the loan stays as it was', () {
        final noRate = ledger.addLoan(
          name: 'Phone loan',
          lender: 'Shop',
          currency: 'RWF',
          outstandingMinor: 50000,
        );
        ledger.recordLoanRepayment(
          loanId: noRate,
          accountId: wallet,
          amountMinor: 20000,
          idempotencyKey: 'repay',
          occurredAt: on(8),
        );
        expect(ledger.loanRepayments(noRate).single.principalMinor, isNull);

        expect(figures().loanPayments, {'RWF': 20000});
        expect(ledger.loan(noRate).outstandingMinor, 50000);
        expectReconciles();
      });

      test('in the category but linked to no loan, the same', () {
        ledger.recordManualPayment(
          accountId: wallet,
          amountMinor: 10000,
          categoryId: loanRepaymentCategoryId,
          counterpartyName: 'Friend',
          idempotencyKey: 'repay',
          occurredAt: on(8),
        );

        expect(figures().loanPayments, {'RWF': 10000});
        expect(figures().spent, isEmpty);
        expectReconciles();
      });

      test('reversed, it takes back the loan payment, not spending', () {
        final paid = ledger.recordLoanRepayment(
          loanId: loan,
          accountId: bank,
          amountMinor: 150000,
          principalMinor: 120000,
          idempotencyKey: 'repay',
          occurredAt: on(8),
        );
        ledger.reverse(
          transactionId: paid,
          idempotencyKey: 'undo',
          occurredAt: on(9),
        );

        final month = figures();
        // Undone in full, it never happened.
        expect(month.loanPayments, isEmpty);
        expect(month.spent, isEmpty);
        expectReconciles();
      });
    });
  });

  group('corrections', () {
    test('a refund takes back spending in the month it happens', () {
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 40000,
        counterpartyName: 'Shop',
        categoryId: 'category:shopping',
        idempotencyKey: 'shop',
        occurredAt: on(20, 12, 10),
      );
      ledger.refund(
        transactionId: paid,
        amountMinor: 15000,
        idempotencyKey: 'back',
        occurredAt: on(3),
      );

      expect(figures(DateTime(2026, 10)).spent, {'RWF': 40000});
      expect(figures().spent, {'RWF': -15000});
      expect(figures().parts.single.categoryKey, 'category:shopping');
      expectReconciles();
      expectReconciles(DateTime(2026, 10));
    });

    test('reversed income takes back Received', () {
      final salary = ledger.recordIncome(
        accountId: bank,
        amountMinor: 850000,
        idempotencyKey: 'salary',
        occurredAt: on(2),
      );
      ledger.reverse(
        transactionId: salary,
        idempotencyKey: 'undo',
        occurredAt: on(3),
      );

      expect(figures().received, isEmpty);
      expectReconciles();
    });

    test('a payment reversed the next month leaves both months', () {
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 30000,
        feeMinor: 200,
        counterpartyName: 'Test Shop',
        categoryId: 'category:food',
        idempotencyKey: 'food',
        occurredAt: on(28),
      );
      final next = DateTime(2026, 12, 2);
      ledger.reverse(
        transactionId: paid,
        idempotencyKey: 'undo',
        occurredAt: next,
      );

      expect(figures().spent, isEmpty);
      expect(figures().fees, isEmpty);
      // The money back isn't counted in December either: the payment it
      // undid is gone from October instead.
      expect(figures(next).spent, isEmpty);
      expect(figures(next).received, isEmpty);
    });

    test('part reversed later counts what stuck, in its own month', () {
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 30000,
        counterpartyName: 'Test Shop',
        categoryId: 'category:food',
        idempotencyKey: 'food',
        occurredAt: on(28),
      );
      final next = DateTime(2026, 12, 2);
      ledger.reverse(
        transactionId: paid,
        idempotencyKey: 'undo',
        amountMinor: 10000,
        occurredAt: next,
      );

      expect(figures().spent, {'RWF': 20000});
      expect(figures().parts.single.categoryKey, 'category:food');
      expect(figures(next).spent, isEmpty);
    });

    test('a refund the next month still counts when it comes', () {
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 30000,
        counterpartyName: 'Test Shop',
        categoryId: 'category:food',
        idempotencyKey: 'food',
        occurredAt: on(28),
      );
      final next = DateTime(2026, 12, 2);
      ledger.refund(
        transactionId: paid,
        idempotencyKey: 'back',
        amountMinor: 5000,
        occurredAt: next,
      );

      expect(figures().spent, {'RWF': 30000});
      expect(figures(next).spent, {'RWF': -5000});
    });
  });

  group('fees', () {
    test('a fee read from a text on its own is its own fee transaction', () {
      ledger.recordFeeFromMessage(
        accountId: wallet,
        feeMinor: 100,
        idempotencyKey: 'fee',
        occurredAt: on(5),
      );

      final month = figures();
      expect(month.fees, {'RWF': 100});
      expect(month.spent, {'RWF': 100});
      expect(month.feeTransactionCount, 1);
      expectReconciles();
    });

    test("one linked to a payment counts with that payment's, once", () {
      final paid = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 10000,
        feeMinor: 100,
        counterpartyName: 'Shop',
        idempotencyKey: 'shop',
        occurredAt: on(5),
      );
      ledger.recordFeeFromMessage(
        accountId: wallet,
        feeMinor: 50,
        idempotencyKey: 'fee',
        relatedTransactionId: paid,
        occurredAt: on(5),
      );

      expect(figures().fees, {'RWF': 150});
      expect(figures().feeTransactionCount, 1);
    });
  });

  group('in one currency', () {
    late String dollars;

    setUp(() {
      dollars = ledger.createAccount(
        name: 'Dollars',
        type: TrackedAccountType.bank,
        institution: 'My bank',
        currency: 'USD',
        openingBalanceMinor: 100000,
        openedAt: DateTime.utc(2026, 1, 1),
      );
    });

    MoneyReport report() => MoneyReport.of(figures(), 'RWF', ledger.rates);

    test("uses the rate for the transaction's day, never a later one", () {
      ledger.recordIncome(
        accountId: dollars,
        amountMinor: 10000,
        idempotencyKey: 'pay',
        occurredAt: on(3),
      );
      ledger.rates.save(
        provider: 'test',
        base: 'USD',
        effectiveAt: DateTime.utc(2026, 11, 2),
        rates: {'RWF': '1400'},
      );
      ledger.rates.save(
        provider: 'test',
        base: 'USD',
        effectiveAt: DateTime.utc(2026, 11, 10),
        rates: {'RWF': '1500'},
      );

      expect(report().received.total!.minor, 140000);
    });

    test('without a rate for that day, says which currency is missing', () {
      ledger.recordIncome(
        accountId: dollars,
        amountMinor: 10000,
        idempotencyKey: 'pay',
        occurredAt: on(3),
      );
      ledger.rates.save(
        provider: 'test',
        base: 'USD',
        effectiveAt: DateTime.utc(2026, 11, 10),
        rates: {'RWF': '1500'},
      );
      ledger.recordIncome(
        accountId: bank,
        amountMinor: 5000,
        idempotencyKey: 'rwf',
        occurredAt: on(3),
      );

      final reported = report();
      expect(reported.received.isAvailable, isFalse);
      expect(reported.received.missing, {'USD'});
      expect(reported.net.isAvailable, isFalse);
      expect(reported.spent.total!.minor, 0);
    });

    test("uses the transaction's own rate when it has one", () {
      ledger.recordTransfer(
        fromAccountId: dollars,
        toAccountId: wallet,
        amountMinor: 10000,
        receivedMinor: 145000,
        feeMinor: 100,
        idempotencyKey: 'exchange',
        occurredAt: on(7),
      );

      // 1 USD fee at the transfer's own 1,450.
      expect(report().spent.total!.minor, 1450);
      expect(report().fees.total!.minor, 1450);
    });
  });

  group('months', () {
    test('a transaction at the edge of a month falls in its own', () {
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 1000,
        idempotencyKey: 'late',
        occurredAt: DateTime(2026, 10, 31, 23, 59, 59),
      );
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 2000,
        idempotencyKey: 'early',
        occurredAt: DateTime(2026, 11),
      );

      expect(figures(DateTime(2026, 10)).spent, {'RWF': 1000});
      expect(figures().spent, {'RWF': 2000});
    });

    test('have 28, 29, 30 or 31 days', () {
      expect(monthBounds(DateTime(2027, 2)).days, 28);
      expect(monthBounds(DateTime(2028, 2)).days, 29);
      expect(monthBounds(DateTime(2026, 11)).days, 30);
      expect(monthBounds(DateTime(2026, 12)).days, 31);
      expect(monthBounds(DateTime(2026, 12)).until, DateTime(2027));
    });

    test('a leap day counts in February', () {
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 700,
        idempotencyKey: 'leap',
        occurredAt: DateTime(2028, 2, 29, 23, 30),
      );

      expect(figures(DateTime(2028, 2)).spent, {'RWF': 700});
      final report = MoneyReport.of(
        figures(DateTime(2028, 2)),
        'RWF',
        ledger.rates,
      );
      expect(report.spentByDay, {29: 700});
      expect(report.spentThrough(28), 0);
    });
  });
}
