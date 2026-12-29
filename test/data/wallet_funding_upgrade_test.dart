import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

class _NeverDial implements UssdDialer {
  @override
  Future<bool> open(String code) => throw StateError('This test must not dial');
}

void main() {
  late Directory directory;
  late String path;
  late Database db;
  late Ledger ledger;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('tunga_wallet_upgrade_');
    path = p.join(directory.path, 'old.db');
    db = openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: appMigrations.take(26).toList(),
    );
    ledger = Ledger(db);
  });
  tearDown(() {
    db.close();
    directory.deleteSync(recursive: true);
  });

  String account(
    String name, {
    String? institution = 'MTN MoMo',
    String currency = 'RWF',
    TrackedAccountType type = TrackedAccountType.mobileWallet,
    String? fundingProvider,
  }) => ledger.createAccount(
    name: name,
    type: type,
    currency: currency,
    institution: institution,
    fundingProvider: fundingProvider,
    openingBalanceMinor: 100000,
  );

  List<Map<String, Object?>> rows(String table) => [
    for (final row in db.select('SELECT * FROM $table ORDER BY rowid'))
      Map<String, Object?>.from(row),
  ];

  test(
    'version 26 provider inconsistencies are repaired without losing history',
    () {
      final airtel = account('Edited to Airtel', fundingProvider: 'MTN MoMo');
      final payments = PaymentOrchestrator(
        db,
        ledger,
        RailRegistry([UssdRail(_NeverDial())]),
      );
      final intent = payments.create(
        PaymentRequest(
          sourceAccountId: airtel,
          destinationKind: DestinationKind.phone,
          destinationIdentifier: '250788123456',
          amountMinor: 5000,
        ),
        clientKey: 'historical-intent',
      );
      // Reproduce the old edit, which changed only the displayed provider.
      db.execute(
        "UPDATE tracked_accounts SET institution = 'Airtel Money' "
        'WHERE ledger_account_id = ?',
        [airtel],
      );
      final mtn = account('Edited to MTN');
      final disabled = account('Disabled MTN', fundingProvider: 'MTN MoMo');
      db.execute(
        'UPDATE funding_sources SET enabled = 0 WHERE ledger_account_id = ?',
        [disabled],
      );
      final wrongProvider = account(
        'Wrong funding provider',
        fundingProvider: 'Airtel Money',
      );
      final dollars = account(
        'USD wallet',
        currency: 'USD',
        fundingProvider: 'MTN MoMo',
      );
      final bank = account(
        'Bank',
        type: TrackedAccountType.bank,
        fundingProvider: 'MTN MoMo',
      );
      final otherBank = account(
        'Other bank rail',
        type: TrackedAccountType.bank,
        institution: 'Test Bank',
        fundingProvider: 'Test Bank',
      );
      final archived = account('Archived MTN');
      ledger.archiveAccount(archived);
      final valid = account('Valid MTN', fundingProvider: 'MTN MoMo');
      final before = {
        for (final table in [
          'ledger_accounts',
          'tracked_accounts',
          'ledger_entries',
          'transactions',
          'payment_intents',
          'payment_status_events',
        ])
          table: rows(table),
      };
      final validFunding = db.select(
        'SELECT * FROM funding_sources WHERE ledger_account_id = ?',
        [valid],
      ).single;

      db.close();
      db = openAppDatabase(path: path, keyHex: testKey);
      ledger = Ledger(db);

      expect(db.userVersion, appMigrations.length);
      for (final id in [mtn, disabled, wrongProvider, valid]) {
        expect(ledger.account(id).fundingProvider, 'MTN MoMo');
      }
      for (final id in [airtel, dollars, bank]) {
        expect(ledger.account(id).fundingProvider, isNull);
        expect(
          db.select(
            'SELECT enabled FROM funding_sources WHERE ledger_account_id = ?',
            [id],
          ).single['enabled'],
          0,
        );
      }
      expect(ledger.account(otherBank).fundingProvider, 'Test Bank');
      expect(ledger.account(archived).isArchived, isTrue);
      expect(
        db.select('SELECT * FROM funding_sources WHERE ledger_account_id = ?', [
          valid,
        ]).single,
        validFunding,
      );
      // Version 31 adds the built-in Money lent and Loan repaid to you, and
      // version 35 Electricity and Water, renaming Utilities, and version 41
      // Taxes.
      const addedSince = {
        'category_account:loan_lent',
        'category_account:loan_collected',
        'category_account:electricity',
        'category_account:water',
        'category_account:taxes',
      };
      for (final entry in before.entries) {
        expect(
          rows(entry.key)
              .where((row) => !addedSince.contains(row['id']))
              .map(
                (row) => row['id'] == 'category_account:utilities'
                    ? {...row, 'name': 'Utilities'}
                    : row,
              ),
          entry.value,
          reason: entry.key,
        );
      }
      expect(
        db.select(
          'SELECT source_account_id FROM payment_intents WHERE id = ?',
          [intent.id],
        ).single['source_account_id'],
        airtel,
      );
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
      expect(ledger.integrityProblems(), isEmpty);
      expect(
        File(migrationBackupPath(path, appMigrations.length)).existsSync(),
        isTrue,
      );
    },
  );

  test(
    'a failed repair rolls back all funding changes and keeps version 26',
    () {
      final airtel = account(
        'Airtel',
        institution: 'Airtel Money',
        fundingProvider: 'MTN MoMo',
      );
      final mtn = account('MTN without funding');
      db.execute('''
      CREATE TRIGGER reject_repair BEFORE INSERT ON funding_sources
      BEGIN SELECT RAISE(ABORT, 'disk full'); END
    ''');
      db.close();

      expect(
        () => openAppDatabase(path: path, keyHex: testKey),
        throwsA(isA<SqliteException>()),
      );
      db = openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: appMigrations.take(26).toList(),
      );
      expect(db.userVersion, 26);
      expect(
        db.select(
          'SELECT enabled FROM funding_sources WHERE ledger_account_id = ?',
          [airtel],
        ).single['enabled'],
        1,
      );
      expect(
        db.select('SELECT * FROM funding_sources WHERE ledger_account_id = ?', [
          mtn,
        ]),
        isEmpty,
      );
      expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    },
  );
}
