import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:ranga/backup/backup.dart';
import 'package:ranga/data/database/app_database.dart';
import 'package:ranga/data/database/migrations.dart';
import 'package:ranga/data/database/schema_v30.dart';
import 'package:ranga/goals/debt_types.dart';
import 'package:ranga/goals/goal_book.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

const String _otherKey =
    'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
const String _password = 'made up password';

/// The version before debt goals.
const int _before = 29;

void main() {
  late Directory directory;
  late String path;
  late String backupPath;
  late DateTime now;

  setUp(() {
    now = DateTime.utc(2026, 11, 10, 8);
    directory = Directory.systemTemp.createTempSync('ranga_debts_');
    path = p.join(directory.path, 'ranga.db');
    backupPath = p.join(directory.path, 'backup.ranga');
  });

  tearDown(() => directory.deleteSync(recursive: true));

  Database open({int? version, String key = testKey, String? at}) =>
      openAppDatabase(
        path: at ?? path,
        keyHex: key,
        migrations: version == null
            ? appMigrations
            : appMigrations.take(version).toList(),
      );

  Ledger book(Database db) => Ledger(db, now: () => now);

  /// Every row of every table, by table, without columns added since.
  Map<String, String> everything(Database db) => {
    for (final row in db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite%' ORDER BY name",
    ))
      row['name'] as String: [
        for (final found in db.select('SELECT * FROM ${row['name']}'))
          {
            for (final MapEntry(:key, :value) in found.entries)
              if (!const {
                'repayment_strategy',
                'extra_repayment_minor',
                'extra_repayment_currency',
              }.contains(key))
                key: value,
          },
      ].toString(),
  };

  Map<String, String> structure(Database db) => {
    for (final row in db.select(
      'SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL',
    ))
      '${row['type']} ${row['name']}': row['sql'] as String,
  };

  /// An account, two loans with repayments, and a savings goal.
  ({String car, String phone}) fill(Database db) {
    final ledger = book(db);
    final bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 500000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
    String loan(String name, int owed) => ledger.addLoan(
      name: name,
      lender: 'Lender',
      currency: 'RWF',
      outstandingMinor: owed,
    );
    final car = loan('Car', 300000);
    final phone = loan('Phone', 80000);
    ledger.recordLoanRepayment(
      loanId: car,
      accountId: bank,
      amountMinor: 30000,
      principalMinor: 25000,
      idempotencyKey: 'repay',
      occurredAt: now,
    );
    final goal = ledger.goals.create(
      name: 'Laptop',
      targetMinor: 100000,
      currency: 'RWF',
    );
    ledger.goals.allocate(
      goalId: goal,
      accountId: bank,
      amountMinor: 50000,
      operationId: 'a',
    );
    return (car: car, phone: phone);
  }

  /// A debt goal with a repayment, a loan removed, and one settled.
  String fillDebt(Database db) {
    final loans = fill(db);
    final ledger = book(db);
    now = now.add(const Duration(days: 1));
    final id = ledger.goals.createDebt(
      name: 'Debts',
      loanIds: {loans.car, loans.phone},
      extraMinor: 20000,
      extraCurrency: 'RWF',
    );
    ledger.recordLoanRepayment(
      loanId: loans.car,
      accountId: ledger.accounts().single.id,
      amountMinor: 55000,
      principalMinor: 55000,
      idempotencyKey: 'repay 2',
      occurredAt: now,
    );
    ledger.goals.removeLoan(id, loans.phone);
    ledger.goals.confirmSettled(loans.car);
    return id;
  }

  void restore(String live) {
    stageRestore(
      backupPath: backupPath,
      password: _password,
      stagedPath: stagedRestorePath(live),
      keyHex: _otherKey,
    );
    commitStagedRestore(live);
    applyStagedRestore(live, keyHex: _otherKey);
  }

  test('debt goals are version 30, right after 29', () {
    expect(appMigrations[29], schemaV30);
  });

  test('upgrading keeps every row and everything already there', () {
    final old = open(version: _before);
    fill(old);
    final rows = everything(old);
    final was = structure(old);
    final worth = book(old).netWorth();
    old.close();

    final db = open();
    addTearDown(db.close);
    expect(db.userVersion, appMigrations.length);
    final after = everything(db);
    for (final MapEntry(key: table, value: before) in rows.entries) {
      expect(after[table], before, reason: table);
    }
    for (final MapEntry(key: name, value: before) in was.entries) {
      if (name == 'table goals') continue;
      expect(structure(db)[name], before, reason: name);
    }
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(db.select('PRAGMA quick_check').single.values.single, 'ok');
    expect(File(migrationBackupPath(path, _before + 1)).existsSync(), isTrue);

    final ledger = book(db);
    expect(ledger.netWorth(), worth);
    expect(ledger.goals.load().goals.single.reservedMinor, 50000);
    expect(ledger.goals.loadDebts(), isEmpty);
    final id = ledger.goals.createDebt(
      name: 'Debts',
      loanIds: {ledger.loans().first.id},
    );
    expect(ledger.goals.debt(id).total!.baselineMinor, 275000);
  });

  test('the first version upgrades all the way', () {
    open(version: 1).close();
    final db = open();
    addTearDown(db.close);
    expect(db.userVersion, appMigrations.length);
    expect(book(db).goals.loadDebts(), isEmpty);
  });

  test('if it fails part way, nothing of it stays', () {
    final old = open(version: _before);
    fill(old);
    final rows = everything(old);
    final was = structure(old);
    old.close();
    expect(
      () => openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: [
          ...appMigrations.take(_before),
          [...schemaV30, 'CREATE TABLE not valid sql'],
        ],
      ),
      throwsA(anything),
    );
    final db = open(version: _before);
    addTearDown(db.close);
    expect(db.userVersion, _before);
    expect(everything(db), rows);
    expect(structure(db), was);
  });

  test('0.52\'s version refuses the data, and leaves it as it was', () {
    final db = open();
    fillDebt(db);
    final rows = everything(db);
    db.close();
    expect(() => open(version: _before), throwsA(isA<DatabaseOpenException>()));
    final again = open();
    addTearDown(again.close);
    expect(everything(again), rows);
  });

  test('a backup keeps debt goals, baselines and confirmations', () {
    final db = open();
    final id = fillDebt(db);
    final rows = everything(db);
    final was = structure(db);
    writeBackup(db, backupPath, _password);
    db.close();

    final live = p.join(directory.path, 'other.db');
    restore(live);
    final restored = open(key: _otherKey, at: live);
    addTearDown(restored.close);
    expect(everything(restored), rows);
    expect(structure(restored), was);
    final progress = book(restored).goals.debt(id);
    expect(progress.goal.extraMinor, 20000);
    final car = progress.loans.single;
    expect(car.baselineMinor, 275000);
    expect(car.figures.percent, 20);
    expect(car.isSettled, isTrue);
    expect(car.state, DebtState.settled);
    expect(progress.removed.single.baselineMinor, 80000);
  });

  test('a backup from before restores; one with debts needs this version', () {
    final old = open(version: _before);
    fill(old);
    writeBackup(old, backupPath, _password);
    old.close();
    final live = p.join(directory.path, 'other.db');
    restore(live);
    final restored = open(key: _otherKey, at: live);
    addTearDown(restored.close);
    expect(restored.userVersion, appMigrations.length);
    expect(book(restored).goals.loadDebts(), isEmpty);

    File(backupPath).deleteSync();
    writeBackup(restored, backupPath, _password);
    expect(
      () => stageRestore(
        backupPath: backupPath,
        password: _password,
        stagedPath: p.join(directory.path, 'staged.db'),
        keyHex: _otherKey,
        latestVersion: _before,
      ),
      throwsA(
        isA<BackupException>().having(
          (e) => e.error,
          'error',
          BackupError.newerVersion,
        ),
      ),
    );
  });
}
