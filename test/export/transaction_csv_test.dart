import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/export/transaction_csv.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';

import '../support/test_database.dart';

List<Map<String, String>> records(TransactionCsv csv) {
  final rows = utf8
      .decode(csv.bytes)
      .replaceFirst(RegExp(r'^\uFEFF'), '')
      .trimRight()
      .split('\r\n')
      .map((row) => row.substring(1, row.length - 1).split('","'))
      .toList();
  return [for (final row in rows.skip(1)) Map.fromIterables(rows.first, row)];
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String dollars;
  final when = DateTime(2026, 11, 10, 12);
  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 100000,
      openedAt: DateTime(2026, 11, 1),
    );
    dollars = ledger.createAccount(
      name: 'Dollars',
      type: TrackedAccountType.cash,
      currency: 'USD',
      openingBalanceMinor: 10000,
      openedAt: DateTime(2026, 11, 1),
    );
  });
  tearDown(() {
    expect(ledger.integrityProblems(), isEmpty);
    database.dispose();
  });

  test(
    'payments and fees have separate exact signed amounts and references',
    () {
      final category = ledger.categories(LedgerAccountKind.expense).first.id;
      final id = ledger.recordManualPayment(
        accountId: dollars,
        amountMinor: 1234,
        feeMinor: 56,
        categoryId: category,
        counterpartyName: 'Shop',
        counterpartyIdentifier: '001234',
        note: 'Lunch',
        description: 'Purchase',
        occurredAt: when,
        idempotencyKey: 'pay',
      );
      final before = ledger.balanceOf(dollars);
      final csv = buildTransactionCsv([ledger.activityItem(id)], {dollars});
      final rows = records(csv);
      expect(csv.transactions, 1);
      expect(csv.entries, 2);
      expect(rows.map((r) => r['Amount']), ['-12.34', '-0.56']);
      expect(rows.map((r) => r['Entry']), ['Principal', 'Fee']);
      expect(rows.last['Category'], 'Fees');
      expect(rows.first['Ranga reference'], ledger.activityItem(id).reference);
      expect(rows.first['Destination'], '001234');
      expect(rows.first['Date and time (UTC)'], when.toUtc().toIso8601String());
      expect(rows.first['Evidence'], 'USER_RECORDED');
      expect(ledger.balanceOf(dollars), before);
    },
  );

  test('cross-currency transfers never combine currencies or repeat fees', () {
    final id = ledger.recordTransfer(
      fromAccountId: dollars,
      toAccountId: wallet,
      amountMinor: 1000,
      receivedMinor: 14500,
      feeMinor: 25,
      occurredAt: when,
      idempotencyKey: 'transfer',
    );
    final item = ledger.activityItem(id);
    final all = records(buildTransactionCsv([item], {wallet, dollars}));
    expect(all.length, 3);
    expect(all.where((r) => r['Currency'] == 'USD').map((r) => r['Amount']), [
      '-10.00',
      '-0.25',
    ]);
    expect(all.singleWhere((r) => r['Currency'] == 'RWF')['Amount'], '14500');
    final selected = records(buildTransactionCsv([item], {wallet}));
    expect(selected.length, 1);
    expect(selected.single['Account'], 'Wallet');
    expect(selected.single['Amount'], '14500');
    expect(buildTransactionCsv([item], {}).entries, 0);
  });

  test('archived accounts and reversal history remain exportable', () {
    final id = ledger.recordExpense(
      accountId: wallet,
      amountMinor: 2500,
      occurredAt: when,
      idempotencyKey: 'expense',
    );
    final reverse = ledger.reverse(
      transactionId: id,
      occurredAt: when,
      idempotencyKey: 'reverse',
    );
    ledger.archiveAccount(wallet);
    final csv = buildTransactionCsv(
      [ledger.activityItem(id), ledger.activityItem(reverse)],
      {wallet},
    );
    final rows = records(csv);
    expect(rows.map((r) => r['Amount']), ['-2500', '2500']);
    expect(rows.last['Reverses transaction ID'], id);
    expect(rows.last['Type'], 'REVERSAL');
  });

  test('stored incoming FT IDs appear as provider references', () {
    final id = ledger.recordFromMessage(
      amountMinor: 160000,
      idempotencyKey: 'message:31820971849',
      toAccountId: wallet,
      feeAccountId: wallet,
      occurredAt: when,
    );
    final rows = records(
      buildTransactionCsv([ledger.activityItem(id)], {wallet}),
    );
    expect(rows.single['Provider reference'], '31820971849');
    expect(rows.single['Evidence'], 'CONFIRMED_BY_MESSAGE');
  });

  test('UTF-8 quotes, commas, newlines, and spreadsheet formulas are safe', () {
    final id = ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 25,
      counterpartyName: '=1+2',
      counterpartyIdentifier: '+250788123456',
      description: 'Café, "Bobs"\nDesk',
      note: '\t=SUM(A1)',
      occurredAt: when,
      idempotencyKey: 'special',
    );
    final csv = buildTransactionCsv([ledger.activityItem(id)], {wallet});
    final text = utf8.decode(csv.bytes);
    expect(csv.bytes.take(3), [0xef, 0xbb, 0xbf]);
    expect(text, contains('"Café, ""Bobs""\nDesk"'));
    expect(text, contains('"\'=1+2"'));
    expect(text, contains('"\'+250788123456"'));
    expect(text, contains('"\'\t=SUM(A1)"'));
    expect(text, contains('"-25"'));
    expect(text, endsWith('\r\n'));
  });

  test('large exports include every record across ledger query chunks', () {
    for (var i = 0; i < 1001; i++) {
      ledger.recordIncome(
        accountId: wallet,
        amountMinor: 1,
        occurredAt: when,
        idempotencyKey: 'income-$i',
      );
    }
    final items = ledger.activities(
      accountId: wallet,
      types: {TransactionType.income},
    );
    final csv = buildTransactionCsv(items, {wallet});
    expect(csv.transactions, 1001);
    expect(records(csv).map((r) => r['Transaction ID']).toSet().length, 1001);
  });

  test('background encoding receives only detached ledger data', () async {
    final items = ledger.activities(accountId: dollars);
    final csv = await encodeTransactionCsv(items, {dollars});
    expect(csv.entries, 1);
    expect(records(csv).single['Amount'], '100.00');
  });
}
