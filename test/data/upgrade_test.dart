import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/backup/backup.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/profile/user_profile.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../support/test_database.dart';

const String _otherKey =
    'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
const String _password = "correct horse's battery";

/// A year of everyday use from before planned payments and loans (version
/// 17), brought up to date, then backed up and restored on another phone.
void main() {
  late Directory directory;
  late String path;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('tunga_upgrade_');
    path = p.join(directory.path, 'tunga.db');
  });

  tearDown(() {
    try {
      directory.deleteSync(recursive: true);
    } on FileSystemException {
      // Still open after a failure; the system clears its temp folder.
    }
  });

  String account(
    Database db,
    String name,
    TrackedAccountType type, {
    String currency = 'RWF',
  }) {
    final id = const Uuid().v7();
    const at = '2025-11-01T00:00:00.000Z';
    db.execute(
      'INSERT INTO ledger_accounts (id, kind, name, currency, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [id, type.kind.wire, name, currency, at],
    );
    db.execute(
      'INSERT INTO tracked_accounts (ledger_account_id, account_type, '
      'updated_at) VALUES (?, ?, ?)',
      [id, type.wire, at],
    );
    return id;
  }

  var references = 0;
  String reference() {
    const letters = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    var n = references++;
    final code = List.generate(8, (_) {
      final letter = letters[n % 32];
      n ~/= 32;
      return letter;
    }).join();
    return 'RNG-$code';
  }

  void post(
    Database db, {
    required String type,
    required List<(String, int)> lines,
    required DateTime at,
    String currency = 'RWF',
  }) {
    final id = const Uuid().v7();
    final time = at.toIso8601String();
    for (final (account, amount) in lines) {
      db.execute(
        'INSERT INTO ledger_entries (id, transaction_id, ledger_account_id, '
        'amount_minor, currency) VALUES (?, ?, ?, ?, ?)',
        [const Uuid().v7(), id, account, amount, currency],
      );
    }
    db.execute(
      'INSERT INTO transactions (id, type, occurred_at, origin, evidence, '
      'idempotency_key, reference, created_at, updated_at) '
      "VALUES (?, ?, ?, 'MANUAL', 'USER_RECORDED', ?, ?, ?, ?)",
      [id, type, time, id, reference(), time, time],
    );
  }

  /// Every account's total, straight from the entries.
  Map<String, int> totals(Database db) => {
    for (final row in db.select(
      'SELECT ledger_account_id AS id, SUM(amount_minor) AS total '
      'FROM ledger_entries GROUP BY ledger_account_id',
    ))
      row['id'] as String: row['total'] as int,
  };

  int count(Database db, String table) =>
      db.select('SELECT count(*) AS n FROM $table').first['n'] as int;

  test(
    'a year of use upgrades and restores with every balance the same',
    () async {
      final old = openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: appMigrations.take(17).toList(),
      );
      expect(old.userVersion, 17);

      final momo = account(old, 'MoMo', TrackedAccountType.mobileWallet);
      final bank = account(old, 'BK', TrackedAccountType.bank);
      final cash = account(old, 'Cash', TrackedAccountType.cash);
      final card = account(old, 'Card', TrackedAccountType.creditCard);
      final dollars = account(
        old,
        'Dollars',
        TrackedAccountType.savings,
        currency: 'USD',
      );
      const opening = 'system:opening_balances';
      const spent = 'system:uncategorized_expense';
      const earned = 'system:uncategorized_income';
      const fees = 'system:fees';

      old.execute('BEGIN');
      final start = DateTime.utc(2025, 11, 1, 8);
      post(
        old,
        type: 'OPENING_BALANCE',
        lines: [(opening, -2000000), (bank, 2000000)],
        at: start,
      );
      post(
        old,
        type: 'OPENING_BALANCE',
        lines: [(opening, -150000), (momo, 150000)],
        at: start,
      );
      post(
        old,
        type: 'OPENING_BALANCE',
        lines: [(opening, 40000), (card, -40000)],
        at: start,
      );
      post(
        old,
        type: 'OPENING_BALANCE',
        lines: [(opening, -50000), (dollars, 50000)],
        at: start,
        currency: 'USD',
      );
      for (var day = 0; day < 365; day++) {
        final at = start.add(Duration(days: day, hours: day % 10));
        if (day % 30 == 0) {
          post(
            old,
            type: 'INCOME',
            lines: [(earned, -850000), (bank, 850000)],
            at: at,
          );
          post(
            old,
            type: 'TRANSFER',
            lines: [(bank, -200000), (momo, 200000)],
            at: at,
          );
        }
        // Most days, something from MoMo with its fee.
        final amount = 1500 + (day * 37) % 9000;
        post(
          old,
          type: 'PAYMENT',
          lines: [(momo, -amount - 100), (spent, amount), (fees, 100)],
          at: at,
        );
        if (day % 3 == 0) {
          post(
            old,
            type: 'EXPENSE',
            lines: [(cash, -500), (spent, 500)],
            at: at,
          );
        }
        if (day % 7 == 0) {
          post(
            old,
            type: 'PAYMENT',
            lines: [(card, -12000), (spent, 12000)],
            at: at,
          );
        }
        if (day % 45 == 0) {
          post(
            old,
            type: 'TRANSFER',
            lines: [(bank, -60000), (cash, 60000)],
            at: at,
          );
        }
      }
      old.execute('COMMIT');
      final before = totals(old);
      final transactions = count(old, 'transactions');
      final entries = count(old, 'ledger_entries');
      old.close();
      expect(transactions, greaterThan(500));

      // Upgraded, as the next app start would.
      final upgraded = openAppDatabase(path: path, keyHex: testKey);
      expect(upgraded.userVersion, appMigrations.length);
      expect(totals(upgraded), before);
      expect(count(upgraded, 'transactions'), transactions);
      expect(count(upgraded, 'ledger_entries'), entries);
      expect(
        File(migrationBackupPath(path, appMigrations.length)).existsSync(),
        isTrue,
      );

      final ledger = Ledger(upgraded, now: () => DateTime.utc(2026, 11, 14));
      expect(ledger.integrityProblems(), isEmpty);
      expect(ledger.balanceOf(momo), before[momo]);
      expect(ledger.balanceOf(bank), before[bank]);
      expect(ledger.balanceOf(cash), before[cash]);
      // A card shows what's owed.
      expect(ledger.balanceOf(card), -before[card]!);
      expect(ledger.balanceOf(dollars), 50000);

      // What came with the upgrade works on the old data.
      final loan = ledger.addLoan(
        name: 'Staff loan',
        lender: 'Test Bank',
        currency: 'RWF',
        outstandingMinor: 1000000,
        installmentMinor: 100000,
      );
      ledger.setLoanInstallments(
        loanId: loan,
        amountMinor: 100000,
        firstDueOn: calendarDay(2026, 11, 25),
      );
      ledger.recordLoanRepayment(
        loanId: loan,
        accountId: bank,
        amountMinor: 100000,
        principalMinor: 100000,
        idempotencyKey: 'repay:1',
      );
      expect(ledger.loan(loan).outstandingMinor, 900000);
      expect(ledger.integrityProblems(), isEmpty);
      ledger.places.setOn(true);
      upgraded.execute(
        "INSERT INTO merchant_places (id, merchant_code, latitude, longitude, "
        "accuracy_m, recorded_at) VALUES ('p1', '000123', -1.95, 30.06, 20, "
        "'2026-11-14T00:00:00.000Z')",
      );
      await DatabaseProfileStore(upgraded)
          .save(const UserProfile(name: 'Test Person', phone: '250788000111'));
      final upToDate = totals(upgraded);
      final transactionsNow = count(upgraded, 'transactions');

      // Backed up, then restored on a phone with another key.
      final backup = p.join(directory.path, 'backup.tunga');
      writeBackup(upgraded, backup, _password);
      upgraded.close();

      final livePath = p.join(directory.path, 'other.db');
      stageRestore(
        backupPath: backup,
        password: _password,
        stagedPath: stagedRestorePath(livePath),
        keyHex: _otherKey,
      );
      commitStagedRestore(livePath);
      applyStagedRestore(livePath, keyHex: _otherKey);
      final restored = openAppDatabase(path: livePath, keyHex: _otherKey);
      addTearDown(restored.close);

      expect(totals(restored), upToDate);
      expect(count(restored, 'transactions'), transactionsNow);
      final again = Ledger(restored, now: () => DateTime.utc(2026, 11, 14));
      expect(again.integrityProblems(), isEmpty);
      expect(again.loan(loan).outstandingMinor, 900000);
      expect(again.plans.plans(), hasLength(1));
      expect(again.places.isOn, isTrue);
      expect(again.places.count, 1);
      final profile = await DatabaseProfileStore(restored).read();
      expect(profile?.name, 'Test Person');
      expect(profile?.phone, '250788000111');
    },
  );
}
