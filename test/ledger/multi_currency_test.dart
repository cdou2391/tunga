import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/fx/exchange_rate.dart';
import 'package:tunga/ledger/currency.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/legacy_data.dart';
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String rwf;
  late String usd;
  late String kes;
  var key = 0;
  String next() => 'key-${key++}';

  Matcher ledgerError(LedgerErrorCode code) => throwsA(
    isA<LedgerException>().having((error) => error.code, 'code', code),
  );

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    rwf = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 500000,
    );
    usd = ledger.createAccount(
      name: 'Dollar account',
      type: TrackedAccountType.bank,
      currency: 'USD',
      openingBalanceMinor: 100000,
    );
    kes = ledger.createAccount(
      name: 'M-Pesa',
      type: TrackedAccountType.mobileWallet,
      currency: 'KES',
      openingBalanceMinor: 1000000,
    );
  });

  tearDown(() => database.dispose());

  /// Every transaction's entries sum to zero in each currency.
  void expectBalanced() {
    final unbalanced = database.db.select('''
      SELECT transaction_id, currency FROM ledger_entries
      GROUP BY transaction_id, currency HAVING SUM(amount_minor) <> 0
    ''');
    expect(unbalanced, isEmpty);
  }

  group('each account', () {
    test('keeps its own currency and precision', () {
      expect(ledger.account(usd).currency, 'USD');
      expect(ledger.account(usd).balanceMinor, 100000);
      expect(ledger.account(kes).currency, 'KES');
      expect(ledger.netWorth(), {'KES': 1000000, 'RWF': 500000, 'USD': 100000});
    });

    test('takes income and spending in its own currency', () {
      ledger.recordIncome(
        accountId: usd,
        amountMinor: 2550,
        idempotencyKey: next(),
      );
      ledger.recordManualPayment(
        accountId: kes,
        amountMinor: 15075,
        counterpartyName: 'Shop',
        idempotencyKey: next(),
      );

      expect(ledger.account(usd).balanceMinor, 102550);
      expect(ledger.account(kes).balanceMinor, 984925);
      expectBalanced();
    });
  });

  group('a transfer', () {
    test('in one currency moves the same amount, with a fee as spending', () {
      final other = ledger.createAccount(
        name: 'Bank',
        type: TrackedAccountType.bank,
        openingBalanceMinor: 0,
      );
      final id = ledger.recordTransfer(
        fromAccountId: rwf,
        toAccountId: other,
        amountMinor: 100000,
        feeMinor: 500,
        idempotencyKey: next(),
      );

      expect(ledger.account(rwf).balanceMinor, 399500);
      expect(ledger.account(other).balanceMinor, 100000);
      final item = ledger.activityItem(id);
      expect(item.type, TransactionType.transfer);
      expect(item.conversion, isNull);
      expect(item.lines.where((line) => line.isFee), isNotEmpty);
      expectBalanced();
    });

    test('between currencies keeps both amounts and the rate they make', () {
      final id = ledger.recordTransfer(
        fromAccountId: usd,
        toAccountId: rwf,
        amountMinor: 10000,
        receivedMinor: 145000,
        feeMinor: 150,
        idempotencyKey: next(),
      );

      expect(ledger.account(usd).balanceMinor, 89850);
      expect(ledger.account(rwf).balanceMinor, 645000);
      final conversion = ledger.activityItem(id).conversion!;
      expect(conversion.original, const Money(10000, 'USD'));
      expect(conversion.settled, const Money(145000, 'RWF'));
      expect(conversion.rate.toDecimalString(), '1450');
      expect(conversion.kind, RateKind.actual);
      expectBalanced();
    });

    test('between currencies keeps a typed rate as typed', () {
      final id = ledger.recordTransfer(
        fromAccountId: usd,
        toAccountId: rwf,
        amountMinor: 10000,
        receivedMinor: 145327,
        manualRate: '1453.27',
        idempotencyKey: next(),
      );

      final conversion = ledger.activityItem(id).conversion!;
      expect(conversion.kind, RateKind.manual);
      expect(conversion.rate.toDecimalString(), '1453.27');
    });

    test('keeps a rate typed the other way round, exactly', () {
      final id = ledger.recordTransfer(
        fromAccountId: rwf,
        toAccountId: usd,
        amountMinor: 145327,
        receivedMinor: 10000,
        manualRate: '1453.27',
        manualRateBase: 'USD',
        idempotencyKey: next(),
      );

      final rate = ledger.activityItem(id).conversion!.rate;
      expect(rate.base, 'USD');
      expect(rate.toDecimalString(), '1453.27');
      expect(rate.describe(), '1 USD = 1,453.27 RWF');
    });

    test('refuses a rate that isn\'t a number', () {
      expect(
        () => ledger.recordTransfer(
          fromAccountId: usd,
          toAccountId: rwf,
          amountMinor: 100,
          receivedMinor: 1450,
          manualRate: 'lots',
          idempotencyKey: next(),
        ),
        ledgerError(LedgerErrorCode.invalidAmount),
      );
      expect(ledger.account(usd).balanceMinor, 100000);
    });

    test('doesn\'t count as income or spending', () {
      ledger.recordTransfer(
        fromAccountId: usd,
        toAccountId: rwf,
        amountMinor: 10000,
        receivedMinor: 145000,
        idempotencyKey: next(),
      );
      final categorized = database.db.select('''
        SELECT 1 FROM ledger_entries e
        JOIN ledger_accounts a ON a.id = e.ledger_account_id
        JOIN transactions t ON t.id = e.transaction_id
        WHERE t.type = 'TRANSFER' AND a.kind IN ('INCOME', 'EXPENSE')
      ''');
      expect(categorized, isEmpty);
    });

    test('posted twice with one key happens once', () {
      String send() => ledger.recordTransfer(
        fromAccountId: usd,
        toAccountId: rwf,
        amountMinor: 10000,
        receivedMinor: 145000,
        idempotencyKey: 'once',
      );
      expect(send(), send());
      expect(ledger.account(rwf).balanceMinor, 645000);
    });

    test('between currencies reverses fully, keeping its conversion', () {
      final id = ledger.recordTransfer(
        fromAccountId: usd,
        toAccountId: rwf,
        amountMinor: 10000,
        receivedMinor: 145000,
        idempotencyKey: next(),
      );
      ledger.reverse(transactionId: id, idempotencyKey: next());

      expect(ledger.account(usd).balanceMinor, 100000);
      expect(ledger.account(rwf).balanceMinor, 500000);
      expect(ledger.activityItem(id).conversion, isNotNull);
      expectBalanced();
    });
  });

  group('a purchase in another currency', () {
    test('charges the account in its own, and keeps what it was', () {
      final id = ledger.recordManualPayment(
        accountId: rwf,
        amountMinor: 29000,
        originalAmount: const Money(2000, 'USD'),
        counterpartyName: 'Online shop',
        idempotencyKey: next(),
      );

      expect(ledger.account(rwf).balanceMinor, 471000);
      final item = ledger.activityItem(id);
      expect(item.conversion!.original, const Money(2000, 'USD'));
      expect(item.conversion!.settled, const Money(29000, 'RWF'));
      expect(item.conversion!.rate.describe(), '1 USD = 1,450 RWF');
      // The spending is in the account's currency.
      expect(item.lines.every((line) => line.currency == 'RWF'), isTrue);
      expectBalanced();
    });

    test('needs a different currency from the account\'s', () {
      expect(
        () => ledger.recordManualPayment(
          accountId: rwf,
          amountMinor: 1000,
          originalAmount: const Money(1000, 'RWF'),
          counterpartyName: 'Shop',
          idempotencyKey: next(),
        ),
        ledgerError(LedgerErrorCode.currencyMismatch),
      );
    });

    test('can be refunded, back in the account\'s currency', () {
      final id = ledger.recordManualPayment(
        accountId: rwf,
        amountMinor: 29000,
        originalAmount: const Money(2000, 'USD'),
        counterpartyName: 'Online shop',
        idempotencyKey: next(),
      );
      ledger.reverse(transactionId: id, idempotencyKey: next());

      expect(ledger.account(rwf).balanceMinor, 500000);
      expectBalanced();
    });
  });

  test('a recorded conversion can\'t be changed or removed', () {
    final id = ledger.recordManualPayment(
      accountId: rwf,
      amountMinor: 29000,
      originalAmount: const Money(2000, 'USD'),
      counterpartyName: 'Shop',
      idempotencyKey: next(),
    );
    expect(
      () => database.db.execute(
        "UPDATE transaction_conversions SET rate = '1' WHERE transaction_id = ?",
        [id],
      ),
      throwsA(anything),
    );
    expect(
      () => database.db.execute(
        'DELETE FROM transaction_conversions WHERE transaction_id = ?',
        [id],
      ),
      throwsA(anything),
    );
  });

  test('reconciling a foreign account adjusts it in its own currency', () {
    ledger.recordAdjustment(
      accountId: usd,
      deltaMinor: -1234,
      idempotencyKey: next(),
    );
    expect(ledger.account(usd).balanceMinor, 98766);
    expectBalanced();
  });

  test('upgrading keeps RWF accounts and transactions exactly', () {
    final directory = Directory.systemTemp.createTempSync('tunga_currency_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = p.join(directory.path, 'test.db');
    final old = openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: appMigrations.sublist(0, 2),
    );
    final id = legacyAccount(
      old,
      name: 'Old wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 123456,
    );
    final entriesBefore = old
        .select('SELECT COUNT(*) AS n FROM ledger_entries')
        .single['n'];
    old.close();

    final db = openAppDatabase(path: path, keyHex: testKey);
    addTearDown(db.close);
    final upgraded = Ledger(db);

    expect(db.userVersion, appMigrations.length);
    final account = upgraded.account(id);
    expect(account.currency, 'RWF');
    expect(account.balanceMinor, 123456);
    expect(account.countsInNetWorth, isTrue);
    expect(
      db.select('SELECT COUNT(*) AS n FROM ledger_entries').single['n'],
      entriesBefore,
    );
    expect(upgraded.netWorth(), {'RWF': 123456});
  });
}
