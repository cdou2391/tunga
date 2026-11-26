import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String loan;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 50000,
    );
    loan = ledger.createAccount(
      name: 'Loan',
      type: TrackedAccountType.creditCard,
      openingBalanceMinor: 20000,
    );
  });

  tearDown(() => database.dispose());

  test('every account counts by default', () {
    expect(ledger.account(wallet).countsInNetWorth, isTrue);
    expect(ledger.netWorth(), {'RWF': 30000});
    expect(ledger.totalBalance(), {'RWF': 50000});
  });

  test('an account can be added without counting', () {
    ledger.createAccount(
      name: 'Family savings',
      type: TrackedAccountType.savings,
      openingBalanceMinor: 900000,
      countsInNetWorth: false,
    );

    expect(ledger.netWorth(), {'RWF': 30000});
    expect(ledger.totalBalance(), {'RWF': 50000});
  });

  test('leaving out an asset or a liability changes net worth', () {
    ledger.updateAccount(
      accountId: loan,
      name: 'Loan',
      countsInNetWorth: false,
    );
    expect(ledger.netWorth(), {'RWF': 50000});

    ledger.updateAccount(
      accountId: wallet,
      name: 'Wallet',
      countsInNetWorth: false,
    );
    expect(ledger.netWorth(), isEmpty);
    expect(ledger.totalBalance(), isEmpty);
  });

  test('an account left out keeps its balance and history', () {
    ledger.updateAccount(
      accountId: wallet,
      name: 'Wallet',
      countsInNetWorth: false,
    );

    final account = ledger.account(wallet);
    expect(account.countsInNetWorth, isFalse);
    expect(account.balanceMinor, 50000);
    expect(ledger.accounts().map((a) => a.id), contains(wallet));
  });

  test('editing other details leaves the choice as it was', () {
    ledger.updateAccount(
      accountId: wallet,
      name: 'Wallet',
      countsInNetWorth: false,
    );
    ledger.updateAccount(accountId: wallet, name: 'Main wallet');

    expect(ledger.account(wallet).countsInNetWorth, isFalse);
  });

  test('counting it again brings it back', () {
    ledger.updateAccount(
      accountId: wallet,
      name: 'Wallet',
      countsInNetWorth: false,
    );
    ledger.updateAccount(
      accountId: wallet,
      name: 'Wallet',
      countsInNetWorth: true,
    );

    expect(ledger.netWorth(), {'RWF': 30000});
  });
}
