import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String bank;
  final now = DateTime.utc(2026, 11, 14, 10);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    bank = ledger.createAccount(
      name: 'BK',
      type: TrackedAccountType.bank,
      institution: 'Bank of Kigali',
      openingBalanceMinor: 2000000,
      openedAt: DateTime.utc(2025, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  // Made up, with the amounts of a real staff loan.
  String staffLoan() => ledger.addLoan(
    name: 'Staff loan',
    lender: 'Test Bank',
    currency: 'RWF',
    outstandingMinor: 28859157,
    originalMinor: 28859157,
    rate: '7.5',
    installmentMinor: 569669,
  );

  /// Spending under Loan repayment.
  int repaymentSpending() =>
      database.db
              .select(
                'SELECT COALESCE(SUM(amount_minor), 0) AS total '
                'FROM ledger_entries '
                "WHERE ledger_account_id = 'category_account:loan_repayment'",
              )
              .first['total']
          as int;

  group('adding a loan', () {
    test('one already had owes what\'s left, with no income or cash', () {
      final activities = ledger.activities().length;
      final id = staffLoan();

      final loan = ledger.loan(id);
      expect(loan.outstandingMinor, 28859157);
      expect(ledger.balanceOf(bank), 2000000);
      expect(ledger.netWorth()['RWF'], 2000000 - 28859157);
      // Its opening balance isn't something the person did.
      expect(ledger.activities(), hasLength(activities));
      expect(
        ledger.accounts().map((a) => a.name),
        isNot(contains('Staff loan')),
      );
    });

    test('one received now raises the account and the loan, not income', () {
      final id = ledger.addLoan(
        name: 'Car loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 490000,
        feeMinor: 10000,
        receivedIntoAccountId: bank,
      );

      expect(ledger.balanceOf(bank), 2000000 + 490000);
      final loan = ledger.loan(id);
      expect(loan.outstandingMinor, 500000);
      expect(loan.originalMinor, 500000);
      final received = ledger.activities().first;
      expect(received.type, TransactionType.transfer);
      expect(received.description, 'Loan from Test Bank');
    });
  });

  group('repaying', () {
    test(
      'counts in full as spending, and lowers the loan by the principal',
      () {
        final id = staffLoan();
        final worth = ledger.netWorth()['RWF']!;

        final paid = ledger.recordLoanRepayment(
          loanId: id,
          accountId: bank,
          amountMinor: 569669,
          balanceAfterMinor: 28431807,
          idempotencyKey: 'repay:1',
          occurredAt: DateTime.utc(2025, 9, 25, 8),
        );

        expect(ledger.balanceOf(bank), 2000000 - 569669);
        expect(repaymentSpending(), 569669);
        expect(ledger.loan(id).outstandingMinor, 28431807);
        // Only the interest makes the person poorer.
        expect(ledger.netWorth()['RWF'], worth - 142319);
        final item = ledger.activityItem(paid);
        expect(item.categoryId, 'category:loan_repayment');
        expect(
          ledger.activities().where(
            (a) => a.type == TransactionType.adjustment,
          ),
          isEmpty,
        );
        final repayment = ledger.loanRepayments(id).single;
        expect(repayment.principalMinor, 427350);
        expect(repayment.interestMinor, 142319);
      },
    );

    test('without the split it waits, and the loan doesn\'t move', () {
      final id = staffLoan();
      final paid = ledger.recordLoanRepayment(
        loanId: id,
        accountId: bank,
        amountMinor: 569669,
        idempotencyKey: 'repay:1',
      );

      expect(ledger.loanRepayments(id).single.needsSplit, isTrue);
      expect(ledger.loan(id).outstandingMinor, 28859157);

      ledger.splitLoanRepayment(transactionId: paid, principalMinor: 427350);
      expect(ledger.loan(id).outstandingMinor, 28431807);
      expect(ledger.loanRepayments(id).single.needsSplit, isFalse);
    });

    test('the principal can\'t be more than the payment', () {
      final id = staffLoan();
      final paid = ledger.recordLoanRepayment(
        loanId: id,
        accountId: bank,
        amountMinor: 569669,
        idempotencyKey: 'repay:1',
      );

      expect(
        () => ledger.splitLoanRepayment(
          transactionId: paid,
          balanceAfterMinor: 20000000,
        ),
        throwsA(isA<LedgerException>()),
      );
      expect(ledger.loan(id).outstandingMinor, 28859157);
    });

    test('an existing payment can be counted as a repayment', () {
      final id = staffLoan();
      final paid = ledger.recordManualPayment(
        accountId: bank,
        amountMinor: 569669,
        idempotencyKey: 'transfer',
        counterpartyName: 'Test Bank',
      );

      ledger.linkLoanRepayment(
        loanId: id,
        transactionId: paid,
        balanceAfterMinor: 28431807,
      );

      expect(ledger.activityItem(paid).categoryId, 'category:loan_repayment');
      expect(ledger.loan(id).outstandingMinor, 28431807);
      expect(ledger.loanRepaidBy(paid), id);
      expect(
        () => ledger.linkLoanRepayment(loanId: id, transactionId: paid),
        throwsA(isA<LedgerException>()),
      );
    });

    test('reversing a repayment puts the loan and the account back', () {
      final id = staffLoan();
      final paid = ledger.recordLoanRepayment(
        loanId: id,
        accountId: bank,
        amountMinor: 569669,
        balanceAfterMinor: 28431807,
        idempotencyKey: 'repay:1',
      );

      ledger.reverse(transactionId: paid, idempotencyKey: 'undo:1');

      expect(ledger.loan(id).outstandingMinor, 28859157);
      expect(ledger.balanceOf(bank), 2000000);
      expect(ledger.loanRepayments(id), isEmpty);
    });
  });

  group('working out the interest from the rate', () {
    String rated() => ledger.addLoan(
      name: 'Staff loan',
      lender: 'Test Bank',
      currency: 'RWF',
      outstandingMinor: 28859157,
      rate: '7.5',
      interestFrom: DateTime.utc(2025, 9, 1),
    );

    String repay(String loanId, int month, {String? key}) =>
        ledger.recordLoanRepayment(
          loanId: loanId,
          accountId: bank,
          amountMinor: 569669,
          idempotencyKey: key ?? 'repay:$month',
          // Morning in Rwanda on the 25th.
          occurredAt: DateTime.utc(2025, month, 25, 7),
        );

    test('matches the lender, day by day since the last repayment', () {
      final id = rated();

      repay(id, 9);
      // 24 days from 1 Sep at 7.5% on 28,859,157 is 142,319.
      final first = ledger.loanRepayments(id).single;
      expect(first.interestMinor, 142319);
      expect(first.principalMinor, 427350);
      expect(first.isEstimated, isTrue);
      expect(ledger.loan(id).outstandingMinor, 28431807);

      repay(id, 10);
      repay(id, 11);
      // The lender's figure after November is 27,646,409.
      expect(ledger.loan(id).outstandingMinor, closeTo(27646409, 200));
      // Spending is the whole payment each time.
      expect(repaymentSpending(), 3 * 569669);
    });

    test('the lender\'s figure replaces a worked-out split', () {
      final id = rated();
      final paid = repay(id, 9);

      ledger.splitLoanRepayment(
        transactionId: paid,
        balanceAfterMinor: 28431800,
      );

      final corrected = ledger.loanRepayments(id).single;
      expect(corrected.isEstimated, isFalse);
      expect(corrected.principalMinor, 427357);
      expect(ledger.loan(id).outstandingMinor, 28431800);

      // Reversing it still puts the whole principal back.
      ledger.reverse(transactionId: paid, idempotencyKey: 'undo:1');
      expect(ledger.loan(id).outstandingMinor, 28859157);
    });

    test('without a day to count from, it waits for the split', () {
      final id = ledger.addLoan(
        name: 'Staff loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 28859157,
        rate: '7.5',
      );

      repay(id, 9);
      expect(ledger.loanRepayments(id).single.needsSplit, isTrue);
    });
  });

  test('a closed loan leaves net worth', () {
    final id = staffLoan();

    ledger.closeLoan(id);
    expect(ledger.loans(), isEmpty);
    expect(ledger.netWorth()['RWF'], 2000000);

    ledger.reopenLoan(id);
    expect(ledger.loans().single.id, id);
  });
}
