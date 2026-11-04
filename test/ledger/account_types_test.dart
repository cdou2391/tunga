import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:ranga/data/database/app_database.dart';
import 'package:ranga/data/database/migrations.dart';
import 'package:ranga/data/database/schema_v1.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  group('every account type', () {
    late TestDatabase database;
    late Ledger ledger;

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db);
    });

    tearDown(() {
      expect(ledger.integrityProblems(), isEmpty);
      database.dispose();
    });

    test('can be created and read back', () {
      for (final type in TrackedAccountType.values) {
        final id = ledger.createAccount(
          name: type.name,
          type: type,
          openingBalanceMinor: 1000,
        );

        final account = ledger.account(id);
        expect(account.type, type);
        expect(account.balanceMinor, 1000);
        expect(account.kind, type.kind);
      }
    });

    test('only a credit card is money owed', () {
      expect(TrackedAccountType.values.where((type) => type.isLiability), [
        TrackedAccountType.creditCard,
      ]);
    });

    group('a credit card', () {
      late String card;
      late String bank;

      setUp(() {
        card = ledger.createAccount(
          name: 'Card',
          type: TrackedAccountType.creditCard,
          openingBalanceMinor: 100000,
        );
        bank = ledger.createAccount(
          name: 'Bank',
          type: TrackedAccountType.bank,
          openingBalanceMinor: 500000,
        );
      });

      test('shows what is owed as a positive amount', () {
        expect(ledger.balanceOf(card), 100000);
        expect(ledger.account(card).kind, LedgerAccountKind.liability);
      });

      test('reduces net worth and stays out of the total balance', () {
        expect(ledger.netWorth(), {'RWF': 400000});
        expect(ledger.totalBalance(), {'RWF': 500000});
      });

      test('spending on it raises what is owed', () {
        ledger.recordExpense(
          accountId: card,
          amountMinor: 25000,
          idempotencyKey: 'a',
        );

        expect(ledger.balanceOf(card), 125000);
        expect(ledger.netWorth(), {'RWF': 375000});
      });

      test('a repayment moves money without changing net worth', () {
        final before = ledger.netWorth();
        ledger.recordTransfer(
          fromAccountId: bank,
          toAccountId: card,
          amountMinor: 40000,
          idempotencyKey: 'a',
        );

        expect(ledger.balanceOf(card), 60000);
        expect(ledger.balanceOf(bank), 460000);
        expect(ledger.netWorth(), before);
      });

      test('an adjustment changes what is owed by that amount', () {
        ledger.recordAdjustment(
          accountId: card,
          deltaMinor: 5000,
          idempotencyKey: 'a',
        );

        expect(ledger.balanceOf(card), 105000);
      });

      test('history shows spending as money out', () {
        ledger.recordExpense(
          accountId: card,
          amountMinor: 25000,
          idempotencyKey: 'a',
        );

        expect(ledger.activityOf(card).first.amountMinor, -25000);
      });

      test('archiving removes it from net worth', () {
        ledger.archiveAccount(card);

        expect(ledger.netWorth(), {'RWF': 500000});
        expect(ledger.balanceOf(card), 100000);
      });
    });

    test('total balance leaves out archived accounts', () {
      final id = ledger.createAccount(
        name: 'Prepaid',
        type: TrackedAccountType.prepaidCard,
        openingBalanceMinor: 700,
      );
      expect(ledger.totalBalance(), {'RWF': 700});

      ledger.archiveAccount(id);

      expect(ledger.totalBalance(), isEmpty);
    });
  });

  group('upgrading a version 1 database', () {
    late Directory directory;
    late String path;

    setUp(() {
      directory = Directory.systemTemp.createTempSync('ranga_upgrade_');
      path = p.join(directory.path, 'test.db');
    });

    tearDown(() => directory.deleteSync(recursive: true));

    test('keeps every account, balance, and link', () {
      final old = openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: const [schemaV1],
      );
      final oldLedger = Ledger(old);
      final wallet = oldLedger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        maskedIdentifier: '1234',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 200000,
      );
      final archived = oldLedger.createAccount(
        name: 'Old savings',
        type: TrackedAccountType.savings,
        openingBalanceMinor: 900,
      );
      // Written directly, because today's archiving code expects newer columns.
      old.execute(
        'UPDATE tracked_accounts SET archived_at = ? '
        'WHERE ledger_account_id = ?',
        ['2026-01-01T00:00:00.000Z', archived],
      );
      oldLedger.recordExpense(
        accountId: wallet,
        amountMinor: 3000,
        idempotencyKey: 'a',
      );
      old.close();

      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);
      final ledger = Ledger(db);

      final account = ledger.account(wallet);
      expect(account.name, 'MoMo');
      expect(account.institution, 'MTN MoMo');
      expect(account.maskedIdentifier, '1234');
      expect(account.fundingProvider, 'MTN MoMo');
      expect(account.balanceMinor, 197000);
      expect(ledger.account(archived).isArchived, isTrue);
      expect(ledger.activityOf(wallet), hasLength(2));
      expect(ledger.integrityProblems(), isEmpty);

      expect(db.userVersion, appMigrations.length);
      expect(db.select('PRAGMA foreign_keys').first.values.first, 1);
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
      expect(
        File(migrationBackupPath(path, appMigrations.length)).existsSync(),
        isTrue,
      );
    });

    test('foreign keys into the rebuilt table still work', () {
      final old = openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: const [schemaV1],
      );
      old.close();

      final db = openAppDatabase(path: path, keyHex: testKey);
      addTearDown(db.close);

      expect(
        () => db.execute(
          "INSERT INTO funding_sources (ledger_account_id, provider, "
          "updated_at) VALUES ('missing', 'MTN', 'now')",
        ),
        throwsA(anything),
      );

      final card = Ledger(db).createAccount(
        name: 'Card',
        type: TrackedAccountType.creditCard,
        openingBalanceMinor: 1,
      );
      expect(Ledger(db).balanceOf(card), 1);
    });
  });
}
