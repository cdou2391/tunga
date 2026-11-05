import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:ranga/accounts/account_period.dart';
import 'package:ranga/data/database/app_database.dart';
import 'package:ranga/data/database/migrations.dart';
import 'package:ranga/data/database/schema_v1.dart';
import 'package:ranga/data/database/schema_v2.dart';
import 'package:ranga/data/database/schema_v3.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';

import '../support/legacy_data.dart';
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String bank;
  late String wallet;
  var keyNumber = 0;

  String key() => 'key-${keyNumber++}';

  String categoryNamed(String name, LedgerAccountKind kind) =>
      ledger.categories(kind).firstWhere((c) => c.name == name).id;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    bank = ledger.createAccount(
      name: 'Main bank',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 1, 1),
    );
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 100000,
      openedAt: DateTime(2026, 1, 1),
    );
  });

  tearDown(() {
    expect(ledger.integrityProblems(), isEmpty);
    database.dispose();
  });

  group('default categories', () {
    test('every person starts with income and expense categories', () {
      expect(
        ledger.categories(LedgerAccountKind.income).map((c) => c.name),
        containsAll(['Salary', 'Business', 'Gift received']),
      );
      expect(
        ledger.categories(LedgerAccountKind.expense).map((c) => c.name),
        containsAll(['Food and groceries', 'Transport', 'Family support']),
      );
    });

    test('Uncategorized comes last, and Fees is not offered', () {
      final expense = ledger.categories(LedgerAccountKind.expense);
      expect(expense.last.name, 'Uncategorized');
      expect(expense.map((c) => c.name), isNot(contains('Fees')));
    });

    test('a default category can be used', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 3000,
        categoryId: categoryNamed('Transport', LedgerAccountKind.expense),
        idempotencyKey: key(),
      );

      expect(ledger.activityItem(id).categoryName, 'Transport');
    });

    test('upgrading keeps accounts and adds the categories', () {
      final directory = Directory.systemTemp.createTempSync('ranga_cats_');
      addTearDown(() => directory.deleteSync(recursive: true));
      final path = p.join(directory.path, 'test.db');
      final old = openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: const [schemaV1, schemaV2, schemaV3],
      );
      final kept = legacyAccount(
        old,
        name: 'Kept',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 700,
      );
      old.close();

      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);

      expect(db.userVersion, appMigrations.length);
      expect(Ledger(db).balanceOf(kept), 700);
      expect(
        Ledger(db).categories(LedgerAccountKind.income).map((c) => c.name),
        contains('Salary'),
      );
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    });
  });

  group('filters', () {
    late String lunch;
    late String salary;
    late String transfer;

    setUp(() {
      lunch = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        description: 'Team lunch',
        categoryId: categoryNamed(
          'Food and groceries',
          LedgerAccountKind.expense,
        ),
        occurredAt: DateTime(2026, 3, 10),
        idempotencyKey: key(),
      );
      salary = ledger.recordIncome(
        accountId: bank,
        amountMinor: 200000,
        categoryId: categoryNamed('Salary', LedgerAccountKind.income),
        occurredAt: DateTime(2026, 3, 25),
        idempotencyKey: key(),
      );
      transfer = ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 30000,
        occurredAt: DateTime(2026, 4, 2),
        idempotencyKey: key(),
      );
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 8000,
        counterpartyName: 'Annette 100%_done',
        occurredAt: DateTime(2026, 4, 5),
        idempotencyKey: key(),
      );
    });

    List<String> titles(List<ActivityItem> items) =>
        items.map((item) => item.id).toList();

    test('newest comes first', () {
      final items = ledger.activities();
      expect(items.first.counterpartyName, 'Annette 100%_done');
      expect(items.last.type, TransactionType.openingBalance);
    });

    test('filter by account, including both sides of a transfer', () {
      expect(titles(ledger.activities(accountId: bank)), contains(transfer));
      expect(titles(ledger.activities(accountId: wallet)), contains(transfer));
      expect(
        titles(ledger.activities(accountId: bank)),
        isNot(contains(lunch)),
      );
    });

    test('filter by type', () {
      final items = ledger.activities(types: {TransactionType.income});
      expect(titles(items), [salary]);
    });

    test('filter by date, including the start and excluding the end', () {
      final march = ledger.activities(
        from: DateTime(2026, 3, 10),
        until: DateTime(2026, 4, 2),
      );
      expect(titles(march), unorderedEquals([lunch, salary]));
    });

    test('search by description, recipient, category, and account', () {
      expect(titles(ledger.activities(search: 'lunch')), [lunch]);
      expect(ledger.activities(search: 'annette'), hasLength(1));
      expect(titles(ledger.activities(search: 'groceries')), [lunch]);
      expect(ledger.activities(search: 'Main bank'), hasLength(3));
    });

    test('search treats % and _ as plain characters', () {
      expect(ledger.activities(search: '100%_done'), hasLength(1));
      expect(ledger.activities(search: '%'), hasLength(1));
      expect(ledger.activities(search: '_'), hasLength(1));
    });

    test('search is safe from SQL in the text', () {
      expect(
        ledger.activities(search: "'; DROP TABLE transactions; --"),
        isEmpty,
      );
      expect(ledger.activities(), isNotEmpty);
    });

    test('filters combine', () {
      expect(
        ledger.activities(accountId: wallet, types: {TransactionType.payment}),
        hasLength(1),
      );
      expect(
        ledger.activities(accountId: bank, types: {TransactionType.payment}),
        isEmpty,
      );
    });

    test('pages through results without gaps or repeats', () {
      final all = titles(ledger.activities());
      final first = titles(ledger.activities(limit: 3));
      final second = titles(ledger.activities(limit: 3, offset: 3));
      expect([...first, ...second], all);
    });
  });

  group('activity items', () {
    test('a transfer lists only the tracked sides', () {
      final id = ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 1000,
        idempotencyKey: key(),
      );

      final item = ledger.activityItem(id);
      expect(item.amountOn(bank), -1000);
      expect(item.amountOn(wallet), 1000);
    });

    test('internal accounts never appear as lines', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 1000,
        idempotencyKey: key(),
      );

      expect(ledger.activityItem(id).lines.map((l) => l.accountId), [wallet]);
    });

    test('a payment with a fee totals both', () {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 1000,
        feeMinor: 100,
        idempotencyKey: key(),
      );

      expect(ledger.activityItem(id).amountOn(wallet), -1100);
    });

    test('the account history names the other side of a transfer', () {
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: wallet,
        amountMinor: 1000,
        idempotencyKey: key(),
      );

      expect(ledger.activityOf(bank).first.otherAccountName, 'Wallet');
      expect(ledger.activityOf(wallet).first.otherAccountName, 'Main bank');
    });
  });

  group('correction options', () {
    test('an expense can be partly reversed or refunded', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );

      final options = ledger.correctionOptions(id);
      expect(options.remainingMinor, 5000);
      expect(options.allowsPartial, isTrue);
      expect(options.canRefund, isTrue);
      expect(options.canReverse, isTrue);
    });

    test('what remains shrinks with each correction', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );
      ledger.reverse(
        transactionId: id,
        amountMinor: 2000,
        idempotencyKey: key(),
      );

      expect(ledger.correctionOptions(id).remainingMinor, 3000);
      expect(ledger.activityItem(id).reversedMinor, 2000);
    });

    test('a fully corrected transaction offers nothing more', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );
      ledger.reverse(transactionId: id, idempotencyKey: key());

      final options = ledger.correctionOptions(id);
      expect(options.canReverse, isFalse);
      expect(options.canRefund, isFalse);
    });

    test('a correction can\'t itself be corrected', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );
      final reversal = ledger.reverse(transactionId: id, idempotencyKey: key());

      expect(ledger.correctionOptions(reversal).canReverse, isFalse);
    });

    test('income can be reversed but not refunded', () {
      final id = ledger.recordIncome(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );

      expect(ledger.correctionOptions(id).canReverse, isTrue);
      expect(ledger.correctionOptions(id).canRefund, isFalse);
    });

    test('a payment with a fee reverses only in full', () {
      final id = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 5000,
        feeMinor: 100,
        idempotencyKey: key(),
      );

      final options = ledger.correctionOptions(id);
      expect(options.allowsPartial, isFalse);
      expect(options.remainingMinor, 5100);
    });

    test('corrections are listed against the original', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        idempotencyKey: key(),
      );
      final refund = ledger.refund(
        transactionId: id,
        amountMinor: 1000,
        idempotencyKey: key(),
      );

      expect(ledger.correctionsOf(id).map((item) => item.id), [refund]);
    });
  });

  group('money in and out', () {
    final now = DateTime(2026, 11, 20);

    test('a reversal cancels the original instead of counting as income', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        occurredAt: DateTime(2026, 11, 3),
        idempotencyKey: key(),
      );
      ledger.reverse(
        transactionId: id,
        amountMinor: 2000,
        occurredAt: DateTime(2026, 11, 4),
        idempotencyKey: key(),
      );

      final flow = MoneyFlow.of(
        ledger.activityOf(wallet),
        AccountPeriod.thisMonth,
        now,
      );
      expect(flow.inMinor, 0);
      expect(flow.outMinor, 3000);
    });

    test('a correction in a later month never shows a negative amount', () {
      final id = ledger.recordExpense(
        accountId: wallet,
        amountMinor: 5000,
        occurredAt: DateTime(2026, 10, 3),
        idempotencyKey: key(),
      );
      ledger.reverse(
        transactionId: id,
        occurredAt: DateTime(2026, 11, 4),
        idempotencyKey: key(),
      );

      final flow = MoneyFlow.of(
        ledger.activityOf(wallet),
        AccountPeriod.thisMonth,
        now,
      );
      expect(flow.outMinor, 0);
    });
  });
}
