import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;

  Matcher ledgerError(LedgerErrorCode code) => throwsA(
    isA<LedgerException>().having((error) => error.code, 'code', code),
  );

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });

  tearDown(() => database.dispose());

  test('a blank account name is rejected, and nothing is written', () {
    expect(
      () => ledger.createAccount(
        name: '   ',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100,
      ),
      ledgerError(LedgerErrorCode.invalidName),
    );
    expect(ledger.accounts(includeArchived: true), isEmpty);
  });

  test('a name is stored without surrounding spaces', () {
    final id = ledger.createAccount(
      openingBalanceMinor: 0,
      name: '  Wallet  ',
      type: TrackedAccountType.cash,
    );
    expect(ledger.account(id).name, 'Wallet');
  });

  test('an account reads back with all of its details', () {
    final id = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      maskedIdentifier: '1234',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 5000,
    );

    final account = ledger.account(id);
    expect(account.type, TrackedAccountType.mobileWallet);
    expect(account.institution, 'MTN MoMo');
    expect(account.maskedIdentifier, '1234');
    expect(account.fundingProvider, 'MTN MoMo');
    expect(account.balanceMinor, 5000);
  });

  test('a tracked account isn\'t automatically payment-eligible', () {
    final id = ledger.createAccount(
      openingBalanceMinor: 0,
      name: 'Bank',
      type: TrackedAccountType.bank,
    );
    expect(ledger.account(id).fundingProvider, isNull);
  });

  test('an unknown account is rejected', () {
    expect(
      () => ledger.account('missing'),
      ledgerError(LedgerErrorCode.accountNotFound),
    );
  });

  group('updateAccount', () {
    late String id;

    setUp(() {
      id = ledger.createAccount(
        name: 'Old',
        type: TrackedAccountType.bank,
        institution: 'Old Bank',
        openingBalanceMinor: 7000,
      );
    });

    test('changes details and leaves the balance alone', () {
      ledger.updateAccount(
        accountId: id,
        name: 'New',
        institution: 'New Bank',
        maskedIdentifier: '9876',
      );

      final account = ledger.account(id);
      expect(account.name, 'New');
      expect(account.institution, 'New Bank');
      expect(account.maskedIdentifier, '9876');
      expect(account.balanceMinor, 7000);
    });

    test('records only what changed in the audit log', () {
      ledger.updateAccount(accountId: id, name: 'New', institution: 'Old Bank');

      final rows = database.db.select(
        'SELECT field, old_value, new_value FROM audit_log WHERE entity_id = ?',
        [id],
      );
      expect(rows.single['field'], 'name');
      expect(rows.single['old_value'], 'Old');
      expect(rows.single['new_value'], 'New');
    });

    test('can clear an optional detail', () {
      ledger.updateAccount(
        accountId: id,
        name: 'Old',
        institution: 'Old Bank',
        maskedIdentifier: '1111',
      );
      ledger.updateAccount(accountId: id, name: 'Old', institution: 'Old Bank');

      expect(ledger.account(id).maskedIdentifier, isNull);
    });

    test('changes the type and records it in the audit log', () {
      ledger.updateAccount(
        accountId: id,
        name: 'Old',
        institution: 'Old Bank',
        type: TrackedAccountType.savings,
      );

      expect(ledger.account(id).type, TrackedAccountType.savings);
      expect(ledger.account(id).balanceMinor, 7000);
      final rows = database.db.select(
        'SELECT field, old_value, new_value FROM audit_log WHERE entity_id = ?',
        [id],
      );
      expect(rows.single['field'], 'account_type');
      expect(rows.single['old_value'], 'BANK');
      expect(rows.single['new_value'], 'SAVINGS');
    });

    test('won\'t turn money held into money owed, or back', () {
      expect(
        () => ledger.updateAccount(
          accountId: id,
          name: 'Old',
          institution: 'Old Bank',
          type: TrackedAccountType.creditCard,
        ),
        ledgerError(LedgerErrorCode.cannotChangeKind),
      );
      final card = ledger.createAccount(
        name: 'Card',
        type: TrackedAccountType.creditCard,
        openingBalanceMinor: 0,
      );
      expect(
        () => ledger.updateAccount(
          accountId: card,
          name: 'Card',
          type: TrackedAccountType.bank,
        ),
        ledgerError(LedgerErrorCode.cannotChangeKind),
      );
      expect(ledger.account(id).type, TrackedAccountType.bank);
      expect(ledger.account(card).type, TrackedAccountType.creditCard);
    });

    test('a wallet that stops being one can no longer pay', () {
      final wallet = ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 0,
      );
      ledger.updateAccount(
        accountId: wallet,
        name: 'MoMo',
        institution: 'MTN MoMo',
        type: TrackedAccountType.savings,
      );

      expect(ledger.account(wallet).fundingProvider, isNull);
    });

    test('a bank that becomes Bank of Kigali current can pay', () {
      ledger.updateAccount(
        accountId: id,
        name: 'Old',
        institution: 'Bank of Kigali',
        type: TrackedAccountType.savings,
      );
      expect(ledger.account(id).fundingProvider, isNull);

      ledger.updateAccount(
        accountId: id,
        name: 'Old',
        institution: 'Bank of Kigali',
        type: TrackedAccountType.bank,
      );
      expect(ledger.account(id).fundingProvider, 'Bank of Kigali');
    });

    test('rejects a blank name', () {
      expect(
        () => ledger.updateAccount(accountId: id, name: ' '),
        ledgerError(LedgerErrorCode.invalidName),
      );
      expect(ledger.account(id).name, 'Old');
    });
  });

  group('activityOf', () {
    test('lists an account\'s movements, newest first', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 1000,
        openedAt: DateTime.utc(2026, 1, 1),
      );
      ledger.recordAdjustment(
        accountId: wallet,
        deltaMinor: -300,
        idempotencyKey: 'a',
        occurredAt: DateTime.utc(2026, 2, 1),
      );

      final activity = ledger.activityOf(wallet);
      expect(activity.map((item) => item.type), [
        TransactionType.adjustment,
        TransactionType.openingBalance,
      ]);
      expect(activity.map((item) => item.amountMinor), [-300, 1000]);
    });

    test('a fee in the same transaction is one line with the full amount', () {
      final wallet = ledger.createAccount(
        openingBalanceMinor: 0,
        name: 'Wallet',
        type: TrackedAccountType.cash,
      );
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 1000,
        feeMinor: 50,
        idempotencyKey: 'a',
      );

      expect(ledger.activityOf(wallet).single.amountMinor, -1050);
    });

    test('only includes this account\'s side of a transfer', () {
      final bank = ledger.createAccount(
        name: 'Bank',
        type: TrackedAccountType.bank,
        openingBalanceMinor: 1000,
      );
      final cash = ledger.createAccount(
        openingBalanceMinor: 0,
        name: 'Cash',
        type: TrackedAccountType.cash,
      );
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: cash,
        amountMinor: 400,
        idempotencyKey: 'a',
      );

      expect(ledger.activityOf(cash).single.amountMinor, 400);
    });
  });
}
