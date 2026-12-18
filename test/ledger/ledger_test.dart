import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:sqlite3/sqlite3.dart';

import 'package:tunga/data/database/app_database.dart';

import '../support/test_database.dart';

const String _opening = 'system:opening_balances';
const String _adjustments = 'system:balance_adjustments';
const String _exchange = 'system:currency_exchange';
const String _uncategorizedExpense = 'system:uncategorized_expense';
const String _uncategorizedIncome = 'system:uncategorized_income';
const String _fees = 'system:fees';

void main() {
  late TestDatabase test_;
  late Ledger ledger;
  late String wallet;
  late String bank;
  var keyNumber = 0;

  String key() => 'key-${keyNumber++}';

  Database db() => test_.db;

  int internalTotal(String accountId, [String currency = 'RWF']) =>
      db().select(
            'SELECT COALESCE(SUM(amount_minor), 0) AS total '
            'FROM ledger_entries WHERE ledger_account_id = ? AND currency = ?',
            [accountId, currency],
          ).first['total']
          as int;

  int entryCount() =>
      db().select('SELECT COUNT(*) AS n FROM ledger_entries').first['n'] as int;

  String categoryAccount(String categoryId) =>
      db().select(
            'SELECT ledger_account_id AS id FROM categories WHERE id = ?',
            [categoryId],
          ).first['id']
          as String;

  Matcher ledgerError(LedgerErrorCode code) => throwsA(
    isA<LedgerException>().having((error) => error.code, 'code', code),
  );

  Matcher databaseError(String message) => throwsA(
    isA<SqliteException>().having(
      (error) => error.message,
      'message',
      contains(message),
    ),
  );

  setUp(() {
    test_ = TestDatabase();
    ledger = Ledger(test_.db);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 200000,
    );
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 500000,
    );
  });

  tearDown(() {
    expect(ledger.integrityProblems(), isEmpty);
    test_.dispose();
  });

  /// Writes raw rows, skipping the [Ledger] rules so the triggers are tested.
  void rawPost(List<(String, int, String)> entries, {String? id}) {
    final transactionId = id ?? key();
    db().execute('BEGIN');
    try {
      for (final (account, amount, currency) in entries) {
        db().execute(
          'INSERT INTO ledger_entries (id, transaction_id, ledger_account_id, '
          'amount_minor, currency) VALUES (?, ?, ?, ?, ?)',
          [key(), transactionId, account, amount, currency],
        );
      }
      db().execute(
        "INSERT INTO transactions (id, reference, type, occurred_at, origin, evidence, "
        "idempotency_key, created_at, updated_at) VALUES "
        "(?, hex(randomblob(8)), 'EXPENSE', 'now', 'MANUAL', 'USER_RECORDED', ?, 'now', 'now')",
        [transactionId, key()],
      );
      db().execute('COMMIT');
    } catch (_) {
      db().execute('ROLLBACK');
      rethrow;
    }
  }

  group('money links', () {
    test('are read once until something is written', () {
      final links = ledger.moneyLinks();
      expect(ledger.moneyLinks(), same(links));

      ledger.createAccount(
        name: 'Cash',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 1000,
      );
      expect(ledger.moneyLinks(), isNot(same(links)));
    });

    test('are read again after another connection writes', () {
      final links = ledger.moneyLinks();
      final other = openAppDatabase(path: test_.path, keyHex: testKey);
      addTearDown(other.close);
      Ledger(other).createAccount(
        name: 'Cash',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 1000,
      );

      expect(ledger.moneyLinks(), isNot(same(links)));
    });

    test('cannot be changed by whoever reads them', () {
      expect(
        () => ledger.moneyLinks().corrected.clear(),
        throwsUnsupportedError,
      );
    });
  });

  group('accounts and opening balances', () {
    test('an opening balance posts once against the internal account', () {
      expect(ledger.balanceOf(wallet), 200000);
      expect(internalTotal(_opening), -700000);

      final rows = db().select(
        "SELECT COUNT(*) AS n FROM transactions WHERE type = 'OPENING_BALANCE'",
      );
      expect(rows.first['n'], 2);
    });

    test('a zero opening balance posts nothing', () {
      final before = entryCount();
      final empty = ledger.createAccount(
        openingBalanceMinor: 0,
        name: 'Cash',
        type: TrackedAccountType.cash,
      );

      expect(ledger.balanceOf(empty), 0);
      expect(entryCount(), before);
    });

    test('accounts lists balances and leaves out archived accounts', () {
      ledger.archiveAccount(bank);

      expect(ledger.accounts().map((a) => a.id), [wallet]);
      expect(ledger.accounts().single.balanceMinor, 200000);
      expect(ledger.accounts(includeArchived: true), hasLength(2));
    });
  });

  group('balancing', () {
    test('a balanced transaction is accepted', () {
      rawPost([(wallet, -100, 'RWF'), (_uncategorizedExpense, 100, 'RWF')]);
      expect(ledger.balanceOf(wallet), 199900);
    });

    test('an unbalanced transaction is rejected', () {
      expect(
        () => rawPost([
          (wallet, -100, 'RWF'),
          (_uncategorizedExpense, 90, 'RWF'),
        ]),
        databaseError('does not balance'),
      );
      expect(ledger.balanceOf(wallet), 200000);
    });

    test('a single-entry transaction is rejected', () {
      expect(
        () => rawPost([(wallet, -100, 'RWF')]),
        databaseError('does not balance'),
      );
    });

    test('a transaction with no entries is rejected', () {
      expect(() => rawPost([]), databaseError('does not balance'));
    });

    test('balancing only across currencies is rejected', () {
      expect(
        () => rawPost([(_exchange, -100, 'USD'), (_exchange, 100, 'RWF')]),
        databaseError('does not balance'),
      );
    });

    test('a zero entry is rejected', () {
      expect(
        () => rawPost([(wallet, 0, 'RWF'), (_uncategorizedExpense, 0, 'RWF')]),
        throwsA(isA<SqliteException>()),
      );
    });
  });

  group('sealing and permanence', () {
    late String posted;
    late String entryId;

    setUp(() {
      posted = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );
      entryId = ledger.transaction(posted).entries.first.id;
    });

    test('a posted transaction can\'t gain entries', () {
      expect(
        () => db().execute(
          'INSERT INTO ledger_entries (id, transaction_id, ledger_account_id, '
          "amount_minor, currency) VALUES ('new', ?, ?, 1, 'RWF')",
          [posted, wallet],
        ),
        databaseError('sealed'),
      );
    });

    test('an amount can\'t change', () {
      expect(
        () => db().execute(
          'UPDATE ledger_entries SET amount_minor = 1 WHERE id = ?',
          [entryId],
        ),
        databaseError('permanent'),
      );
    });

    test('an entry can\'t be deleted', () {
      expect(
        () =>
            db().execute('DELETE FROM ledger_entries WHERE id = ?', [entryId]),
        databaseError('permanent'),
      );
    });

    test('a transaction can\'t be deleted', () {
      expect(
        () => db().execute('DELETE FROM transactions WHERE id = ?', [posted]),
        databaseError('permanent'),
      );
    });

    test('a transaction\'s type can\'t change', () {
      expect(
        () => db().execute(
          "UPDATE transactions SET type = 'INCOME' WHERE id = ?",
          [posted],
        ),
        databaseError('permanent'),
      );
    });

    test('an entry can\'t point at a transaction that doesn\'t exist', () {
      expect(() {
        db().execute('BEGIN');
        try {
          db().execute(
            'INSERT INTO ledger_entries (id, transaction_id, '
            'ledger_account_id, amount_minor, currency) '
            "VALUES ('orphan', 'missing', ?, 1, 'RWF')",
            [wallet],
          );
          db().execute('COMMIT');
        } catch (_) {
          db().execute('ROLLBACK');
          rethrow;
        }
      }, throwsA(isA<SqliteException>()));
    });
  });

  group('posting', () {
    test('income raises the account and records income once', () {
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 100000,
        idempotencyKey: key(),
      );

      expect(ledger.balanceOf(wallet), 300000);
      expect(internalTotal(_uncategorizedIncome), -100000);
    });

    test('an expense lowers the account and records spending once', () {
      ledger.recordExpense(
        accountId: bank,
        amountMinor: 25000,
        idempotencyKey: key(),
      );

      expect(ledger.balanceOf(bank), 475000);
      expect(internalTotal(_uncategorizedExpense), 25000);
    });

    test('a manual payment keeps a copy of who it went to', () {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 50000,
        idempotencyKey: key(),
        counterpartyName: 'Test Recipient',
        counterpartyIdentifier: '0780000000',
      );

      final posted = ledger.transaction(id);
      expect(posted.type, TransactionType.payment);
      expect(posted.counterpartyName, 'Test Recipient');
      expect(posted.counterpartyIdentifier, '0780000000');
      expect(posted.entries, hasLength(2));
    });

    test('a known fee posts in the same transaction', () {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 50000,
        feeMinor: 250,
        idempotencyKey: key(),
      );

      expect(ledger.transaction(id).entries, hasLength(4));
      expect(ledger.balanceOf(wallet), 149750);
      expect(internalTotal(_fees), 250);
      expect(internalTotal(_uncategorizedExpense), 50000);
    });

    test('a fee learned later is a linked transaction', () {
      final payment = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 50000,
        idempotencyKey: key(),
      );
      final fee = ledger.recordLateFee(
        relatedTransactionId: payment,
        accountId: wallet,
        amountMinor: 250,
        idempotencyKey: key(),
      );

      expect(ledger.transaction(fee).relatedTransactionId, payment);
      expect(ledger.balanceOf(wallet), 149750);
    });

    test('a transfer moves money without income, spending, or net worth', () {
      final before = ledger.netWorth();
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 50000,
        idempotencyKey: key(),
      );

      expect(ledger.balanceOf(bank), 450000);
      expect(ledger.balanceOf(wallet), 250000);
      expect(ledger.netWorth(), before);
      expect(internalTotal(_uncategorizedExpense), 0);
      expect(internalTotal(_uncategorizedIncome), 0);
    });

    test('an adjustment changes the balance but isn\'t income or spending', () {
      ledger.recordAdjustment(
        accountId: wallet,
        deltaMinor: -3000,
        idempotencyKey: key(),
      );

      expect(ledger.balanceOf(wallet), 197000);
      expect(internalTotal(_adjustments), 3000);
      expect(internalTotal(_uncategorizedExpense), 0);
    });

    test('invalid amounts are rejected', () {
      for (final amount in [0, -1]) {
        expect(
          () => ledger.recordExpense(
            accountId: wallet,
            amountMinor: amount,
            idempotencyKey: key(),
          ),
          ledgerError(LedgerErrorCode.invalidAmount),
        );
      }
      expect(
        () => ledger.recordAdjustment(
          accountId: wallet,
          deltaMinor: 0,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.invalidAmount),
      );
    });

    test('a transfer to the same account is rejected', () {
      expect(
        () => ledger.recordTransfer(
          fromAccountId: wallet,
          toAccountId: wallet,
          amountMinor: 1,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.sameAccount),
      );
    });

    test('an unknown account is rejected', () {
      expect(
        () => ledger.recordExpense(
          accountId: 'missing',
          amountMinor: 1,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.accountNotFound),
      );
    });

    test('an internal account can\'t be used as a tracked account', () {
      expect(
        () => ledger.recordExpense(
          accountId: _fees,
          amountMinor: 1,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.accountNotFound),
      );
    });

    test('money stays exact at large amounts', () {
      const large = 9000000000000000;
      final rich = ledger.createAccount(
        name: 'Large',
        type: TrackedAccountType.savings,
        openingBalanceMinor: large,
      );
      ledger.recordExpense(
        accountId: rich,
        amountMinor: 1,
        idempotencyKey: key(),
      );

      expect(ledger.balanceOf(rich), large - 1);
    });
  });

  group('idempotency', () {
    test('repeating a key returns the original and posts nothing', () {
      final repeated = key();
      final first = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: repeated,
      );
      final entries = entryCount();
      final second = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: repeated,
      );

      expect(second, first);
      expect(entryCount(), entries);
      expect(ledger.balanceOf(wallet), 195000);
    });

    test('a repeated reversal doesn\'t reverse twice', () {
      final expense = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );
      final repeated = key();
      final first = ledger.reverse(
        transactionId: expense,
        idempotencyKey: repeated,
      );

      expect(
        ledger.reverse(transactionId: expense, idempotencyKey: repeated),
        first,
      );
      expect(ledger.balanceOf(wallet), 200000);
    });
  });

  group('categories', () {
    late String rent;
    late String food;
    late String salary;

    setUp(() {
      rent = ledger.createCategory(
        name: 'Rent',
        kind: LedgerAccountKind.expense,
      );
      food = ledger.createCategory(
        name: 'Food',
        kind: LedgerAccountKind.expense,
      );
      salary = ledger.createCategory(
        name: 'Other salary',
        kind: LedgerAccountKind.income,
      );
    });

    test('changing a category leaves tracked balances alone', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        categoryId: rent,
        idempotencyKey: key(),
      );

      ledger.changeCategory(transactionId: id, categoryId: food);

      expect(ledger.balanceOf(wallet), 195000);
      expect(internalTotal(categoryAccount(rent)), 0);
      expect(internalTotal(categoryAccount(food)), 5000);
    });

    test('changing a category is recorded in the audit log', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        categoryId: rent,
        idempotencyKey: key(),
      );

      ledger.changeCategory(transactionId: id, categoryId: food);

      final audit = db().select(
        "SELECT * FROM audit_log WHERE entity_id = ? AND field = 'category'",
        [id],
      );
      expect(audit, hasLength(1));
      expect(audit.first['old_value'], categoryAccount(rent));
      expect(audit.first['new_value'], categoryAccount(food));
    });

    test('a linked reversal moves with its original', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        categoryId: rent,
        idempotencyKey: key(),
      );
      ledger.reverse(
        transactionId: id,
        amountMinor: 2000,
        idempotencyKey: key(),
      );

      ledger.changeCategory(transactionId: id, categoryId: food);

      expect(internalTotal(categoryAccount(rent)), 0);
      expect(internalTotal(categoryAccount(food)), 3000);
    });

    test('a fee stays in Fees when the category changes', () {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 5000,
        feeMinor: 100,
        categoryId: rent,
        idempotencyKey: key(),
      );

      ledger.changeCategory(transactionId: id, categoryId: food);

      expect(internalTotal(_fees), 100);
      expect(internalTotal(categoryAccount(food)), 5000);
    });

    test('an expense can\'t use an income category', () {
      expect(
        () => ledger.recordExpense(
          accountId: wallet,
          amountMinor: 1,
          categoryId: salary,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.categoryKindMismatch),
      );
    });

    test('a transfer has no category to change', () {
      final id = ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 1,
        idempotencyKey: key(),
      );

      expect(
        () => ledger.changeCategory(transactionId: id, categoryId: food),
        ledgerError(LedgerErrorCode.cannotRecategorize),
      );
    });

    test('the database refuses to move an entry to a tracked account', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        categoryId: rent,
        idempotencyKey: key(),
      );
      final internal = ledger
          .transaction(id)
          .entries
          .firstWhere((entry) => entry.ledgerAccountId != wallet);

      expect(
        () => db().execute(
          'UPDATE ledger_entries SET ledger_account_id = ? WHERE id = ?',
          [bank, internal.id],
        ),
        databaseError('only a category'),
      );
    });

    test('the database refuses to move an entry to another kind', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        categoryId: rent,
        idempotencyKey: key(),
      );
      final internal = ledger
          .transaction(id)
          .entries
          .firstWhere((entry) => entry.ledgerAccountId != wallet);

      expect(
        () => db().execute(
          'UPDATE ledger_entries SET ledger_account_id = ? WHERE id = ?',
          [categoryAccount(salary), internal.id],
        ),
        databaseError('only a category'),
      );
    });

    test('the database refuses to move a tracked account\'s entry', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );
      final tracked = ledger
          .transaction(id)
          .entries
          .firstWhere((entry) => entry.ledgerAccountId == wallet);

      expect(
        () => db().execute(
          'UPDATE ledger_entries SET ledger_account_id = ? WHERE id = ?',
          [bank, tracked.id],
        ),
        databaseError('only a category'),
      );
    });
  });

  group('editing details', () {
    test('updates the description and records the change', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        description: 'Old',
        idempotencyKey: key(),
      );

      ledger.updateDetails(transactionId: id, description: 'New');

      expect(ledger.transaction(id).description, 'New');
      final audit = db().select(
        "SELECT old_value, new_value FROM audit_log "
        "WHERE entity_id = ? AND field = 'description'",
        [id],
      );
      expect(audit.single['old_value'], 'Old');
      expect(audit.single['new_value'], 'New');
    });
  });

  group('currency', () {
    late String usd;

    setUp(() {
      usd = ledger.createAccount(
        name: 'USD bank',
        type: TrackedAccountType.bank,
        currency: 'USD',
        openingBalanceMinor: 100000,
      );
    });

    test('a tracked account rejects other currencies', () {
      expect(
        () => rawPost([
          (wallet, -100, 'USD'),
          (_uncategorizedExpense, 100, 'USD'),
        ]),
        databaseError('does not match'),
      );
    });

    test('a transfer between currencies balances per currency', () {
      final id = ledger.recordTransfer(
        fromAccountId: usd,
        toAccountId: wallet,
        amountMinor: 10000,
        receivedMinor: 145000,
        idempotencyKey: key(),
      );

      expect(ledger.transaction(id).entries, hasLength(4));
      expect(ledger.balanceOf(usd), 90000);
      expect(ledger.balanceOf(wallet), 345000);
      expect(internalTotal(_exchange, 'USD'), 10000);
      expect(internalTotal(_exchange, 'RWF'), -145000);
    });

    test('a transfer between currencies needs the amount received', () {
      expect(
        () => ledger.recordTransfer(
          fromAccountId: usd,
          toAccountId: wallet,
          amountMinor: 10000,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.currencyMismatch),
      );
    });

    test('a same-currency transfer can\'t receive a different amount', () {
      expect(
        () => ledger.recordTransfer(
          fromAccountId: bank,
          toAccountId: wallet,
          amountMinor: 100,
          receivedMinor: 90,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.currencyMismatch),
      );
    });

    test('net worth keeps currencies separate', () {
      expect(ledger.netWorth(), {'RWF': 700000, 'USD': 100000});
    });

    test('one category can hold more than one currency', () {
      final food = ledger.createCategory(
        name: 'Food',
        kind: LedgerAccountKind.expense,
      );
      ledger.recordExpense(
        accountId: wallet,
        amountMinor: 1000,
        categoryId: food,
        idempotencyKey: key(),
      );
      ledger.recordExpense(
        accountId: usd,
        amountMinor: 200,
        categoryId: food,
        idempotencyKey: key(),
      );

      expect(internalTotal(categoryAccount(food)), 1000);
      expect(internalTotal(categoryAccount(food), 'USD'), 200);
    });

    test('an amount in one currency reads as that currency', () {
      expect(
        ledger.accounts().map((a) => (a.currency, a.balanceMinor)),
        containsAll([('RWF', 200000), ('USD', 100000)]),
      );
    });
  });

  group('reversals and refunds', () {
    late String expense;

    setUp(() {
      expense = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 50000,
        idempotencyKey: key(),
      );
    });

    test('a full reversal restores the balance and keeps the original', () {
      final reversal = ledger.reverse(
        transactionId: expense,
        idempotencyKey: key(),
      );

      expect(ledger.balanceOf(wallet), 200000);
      expect(internalTotal(_uncategorizedExpense), 0);
      expect(ledger.transaction(expense).entries, hasLength(2));
      expect(ledger.transaction(reversal).reversesTransactionId, expense);
      expect(ledger.transaction(reversal).type, TransactionType.reversal);
    });

    test('partial reversals work up to the original amount', () {
      ledger.reverse(
        transactionId: expense,
        amountMinor: 20000,
        idempotencyKey: key(),
      );
      expect(ledger.balanceOf(wallet), 170000);

      ledger.reverse(transactionId: expense, idempotencyKey: key());
      expect(ledger.balanceOf(wallet), 200000);
    });

    test('a reversal can\'t exceed what remains', () {
      ledger.reverse(
        transactionId: expense,
        amountMinor: 20000,
        idempotencyKey: key(),
      );

      expect(
        () => ledger.reverse(
          transactionId: expense,
          amountMinor: 30001,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.reversalExceedsOriginal),
      );
    });

    test('a fully reversed transaction can\'t be reversed again', () {
      ledger.reverse(transactionId: expense, idempotencyKey: key());

      expect(
        () => ledger.reverse(transactionId: expense, idempotencyKey: key()),
        ledgerError(LedgerErrorCode.reversalExceedsOriginal),
      );
    });

    test('refunds and reversals share the same limit', () {
      ledger.refund(
        transactionId: expense,
        amountMinor: 30000,
        idempotencyKey: key(),
      );

      expect(
        () => ledger.reverse(
          transactionId: expense,
          amountMinor: 30000,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.reversalExceedsOriginal),
      );
    });

    test('a refund reduces spending and returns the money', () {
      final refund = ledger.refund(
        transactionId: expense,
        amountMinor: 20000,
        idempotencyKey: key(),
      );

      expect(ledger.transaction(refund).type, TransactionType.refund);
      expect(ledger.balanceOf(wallet), 170000);
      expect(internalTotal(_uncategorizedExpense), 30000);
    });

    test('only expenses and payments can be refunded', () {
      final income = ledger.recordIncome(
        accountId: wallet,
        amountMinor: 100,
        idempotencyKey: key(),
      );

      expect(
        () => ledger.refund(transactionId: income, idempotencyKey: key()),
        ledgerError(LedgerErrorCode.cannotReverse),
      );
    });

    test('a correction can\'t itself be reversed', () {
      final reversal = ledger.reverse(
        transactionId: expense,
        idempotencyKey: key(),
      );

      expect(
        () => ledger.reverse(transactionId: reversal, idempotencyKey: key()),
        ledgerError(LedgerErrorCode.cannotReverse),
      );
    });

    test('a transfer reverses on both accounts', () {
      final transfer = ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 50000,
        idempotencyKey: key(),
      );
      ledger.reverse(transactionId: transfer, idempotencyKey: key());

      expect(ledger.balanceOf(bank), 500000);
      expect(ledger.balanceOf(wallet), 150000);
    });

    test('a payment with a fee reverses in full, including the fee', () {
      final payment = ledger.recordManualPayment(
        accountId: bank,
        amountMinor: 1000,
        feeMinor: 100,
        idempotencyKey: key(),
      );
      ledger.reverse(transactionId: payment, idempotencyKey: key());

      expect(ledger.balanceOf(bank), 500000);
      expect(internalTotal(_fees), 0);
    });

    test('a payment with a fee can\'t reverse partially', () {
      final payment = ledger.recordManualPayment(
        accountId: bank,
        amountMinor: 1000,
        feeMinor: 100,
        idempotencyKey: key(),
      );

      expect(
        () => ledger.reverse(
          transactionId: payment,
          amountMinor: 10,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.partialReversalNotSupported),
      );
    });

    test('a zero or negative reversal is rejected', () {
      for (final amount in [0, -5]) {
        expect(
          () => ledger.reverse(
            transactionId: expense,
            amountMinor: amount,
            idempotencyKey: key(),
          ),
          ledgerError(LedgerErrorCode.invalidAmount),
        );
      }
    });
  });

  group('archiving', () {
    test('an archived account leaves net worth', () {
      expect(ledger.netWorth(), {'RWF': 700000});

      ledger.archiveAccount(bank);

      expect(ledger.netWorth(), {'RWF': 200000});
    });

    test('its balance and history stay intact', () {
      final expense = ledger.recordExpense(
        accountId: bank,
        amountMinor: 1000,
        idempotencyKey: key(),
      );
      ledger.archiveAccount(bank);

      expect(ledger.balanceOf(bank), 499000);
      expect(ledger.transaction(expense).entries, hasLength(2));
    });

    test('unarchiving restores it to net worth', () {
      ledger.archiveAccount(bank);
      ledger.unarchiveAccount(bank);

      expect(ledger.netWorth(), {'RWF': 700000});
    });

    test('an archived account can\'t take new transactions', () {
      ledger.archiveAccount(bank);

      expect(
        () => ledger.recordExpense(
          accountId: bank,
          amountMinor: 1,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.accountArchived),
      );
      expect(
        () => ledger.recordTransfer(
          fromAccountId: wallet,
          toAccountId: bank,
          amountMinor: 1,
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.accountArchived),
      );
    });

    test('a past transaction can still be corrected', () {
      final expense = ledger.recordExpense(
        accountId: bank,
        amountMinor: 1000,
        idempotencyKey: key(),
      );
      ledger.archiveAccount(bank);

      ledger.reverse(transactionId: expense, idempotencyKey: key());

      expect(ledger.balanceOf(bank), 500000);
    });

    test('archiving twice is rejected, and is recorded in the audit log', () {
      ledger.archiveAccount(bank);

      expect(
        () => ledger.archiveAccount(bank),
        ledgerError(LedgerErrorCode.accountAlreadyArchived),
      );
      expect(
        db().select(
          "SELECT id FROM audit_log WHERE entity_id = ? "
          "AND field = 'archived_at'",
          [bank],
        ),
        hasLength(1),
      );
    });
  });

  group('payments in the schema', () {
    late String intent;

    String createIntent(String clientKey) {
      final id = key();
      db().execute(
        '''
        INSERT INTO payment_intents (id, reference, status, provider,
          source_account_id, destination_kind, destination_identifier,
          amount_minor, currency, client_key, created_at, updated_at)
        VALUES (?, hex(randomblob(8)), 'AWAITING_CONFIRMATION', 'MTN', ?, 'PHONE',
          '0780000000', 5000, 'RWF', ?, 'now', 'now')
        ''',
        [id, wallet, clientKey],
      );
      return id;
    }

    void postIntent(String intentId) {
      final transactionId = key();
      db().execute('BEGIN');
      try {
        db().execute(
          'INSERT INTO ledger_entries (id, transaction_id, ledger_account_id, '
          "amount_minor, currency) VALUES (?, ?, ?, -5000, 'RWF')",
          [key(), transactionId, wallet],
        );
        db().execute(
          'INSERT INTO ledger_entries (id, transaction_id, ledger_account_id, '
          "amount_minor, currency) VALUES (?, ?, ?, 5000, 'RWF')",
          [key(), transactionId, _uncategorizedExpense],
        );
        db().execute(
          "INSERT INTO transactions (id, reference, type, occurred_at, origin, evidence, "
          "payment_intent_id, idempotency_key, created_at, updated_at) VALUES "
          "(?, hex(randomblob(8)), 'PAYMENT', 'now', 'INITIATED', 'USER_REPORTED', ?, ?, 'now', 'now')",
          [transactionId, intentId, key()],
        );
        db().execute('COMMIT');
      } catch (_) {
        db().execute('ROLLBACK');
        rethrow;
      }
    }

    void messageEvent(String intentId, String reference) {
      db().execute(
        "INSERT INTO payment_status_events (id, intent_id, to_status, "
        "evidence_kind, provider_reference, occurred_at, recorded_at) VALUES "
        "(?, ?, 'CONFIRMED_BY_MESSAGE', 'MESSAGE', ?, 'now', 'now')",
        [key(), intentId, reference],
      );
    }

    setUp(() {
      db().execute(
        "INSERT INTO funding_sources (ledger_account_id, provider, updated_at) "
        "VALUES (?, 'MTN', 'now')",
        [wallet],
      );
      intent = createIntent('client-1');
    });

    test('an unresolved payment doesn\'t change any balance', () {
      expect(ledger.balanceOf(wallet), 200000);
    });

    test('a repeated client key can\'t create a second payment', () {
      expect(() => createIntent('client-1'), throwsA(isA<SqliteException>()));
    });

    test('one payment can\'t post twice', () {
      postIntent(intent);

      expect(() => postIntent(intent), throwsA(isA<SqliteException>()));
      expect(ledger.balanceOf(wallet), 195000);
    });

    test('a later message upgrades the evidence without posting again', () {
      postIntent(intent);
      messageEvent(intent, 'REF-1');
      db().execute(
        "UPDATE transactions SET evidence = 'CONFIRMED_BY_MESSAGE' "
        'WHERE payment_intent_id = ?',
        [intent],
      );

      expect(ledger.balanceOf(wallet), 195000);
      final posted = db().select(
        'SELECT evidence FROM transactions WHERE payment_intent_id = ?',
        [intent],
      );
      expect(posted.single['evidence'], 'CONFIRMED_BY_MESSAGE');
    });

    test('the same provider message can\'t apply twice', () {
      messageEvent(intent, 'REF-1');

      expect(
        () => messageEvent(intent, 'REF-1'),
        throwsA(isA<SqliteException>()),
      );
    });

    test('a retry is a new attempt, with a unique number', () {
      void attempt(int number) => db().execute(
        "INSERT INTO payment_attempts (id, intent_id, attempt_number, rail, "
        "started_at) VALUES (?, ?, ?, 'ussd', 'now')",
        [key(), intent, number],
      );

      attempt(1);
      attempt(2);
      expect(() => attempt(2), throwsA(isA<SqliteException>()));
    });

    test('status events can\'t be edited or deleted', () {
      messageEvent(intent, 'REF-1');

      expect(
        () => db().execute("UPDATE payment_status_events SET to_status = 'x'"),
        databaseError('append-only'),
      );
      expect(
        () => db().execute('DELETE FROM payment_status_events'),
        databaseError('append-only'),
      );
    });
  });

  group('reconciliation', () {
    void activity() {
      final expense = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 12345,
        feeMinor: 100,
        idempotencyKey: key(),
      );
      ledger.recordIncome(
        accountId: bank,
        amountMinor: 99999,
        idempotencyKey: key(),
      );
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 777,
        idempotencyKey: key(),
      );
      ledger.recordAdjustment(
        accountId: wallet,
        deltaMinor: -5,
        idempotencyKey: key(),
      );
      ledger.reverse(transactionId: expense, idempotencyKey: key());
    }

    test('all entries sum to zero per currency', () {
      activity();

      final rows = db().select(
        'SELECT currency, SUM(amount_minor) AS total FROM ledger_entries '
        'GROUP BY currency',
      );
      expect(rows.every((row) => row['total'] == 0), isTrue);
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('totals are identical after an app restart', () {
      activity();
      final walletBefore = ledger.balanceOf(wallet);
      final worthBefore = ledger.netWorth();

      test_.reopen();
      ledger = Ledger(test_.db);

      expect(ledger.balanceOf(wallet), walletBefore);
      expect(ledger.netWorth(), worthBefore);
    });

    test('a failed operation leaves nothing behind', () {
      final before = entryCount();

      expect(
        () => ledger.recordExpense(
          accountId: wallet,
          amountMinor: 1,
          categoryId: 'missing',
          idempotencyKey: key(),
        ),
        ledgerError(LedgerErrorCode.categoryNotFound),
      );

      expect(entryCount(), before);
      expect(db().autocommit, isTrue);
    });
  });
}
