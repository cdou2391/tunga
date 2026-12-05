import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/backup/backup.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/data/database/schema_v29.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/auto_link.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

const String _otherKey =
    'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
const String _password = 'made up password';

/// The version before automatic links.
const int _before = 28;

void main() {
  late Directory directory;
  late String path;
  late String backupPath;
  late DateTime now;
  final due = calendarDay(2026, 11, 25);

  setUp(() {
    now = DateTime.utc(2026, 11, 1, 10);
    directory = Directory.systemTemp.createTempSync('tunga_links_');
    path = p.join(directory.path, 'tunga.db');
    backupPath = p.join(directory.path, 'backup.tunga');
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

  Map<String, String> everything(Database db) => {
    for (final row in db.select(
      "SELECT name FROM sqlite_master WHERE type = 'table' "
      "AND name NOT LIKE 'sqlite%' ORDER BY name",
    ))
      row['name'] as String: db
          .select('SELECT * FROM ${row['name']}')
          .rows
          .toString(),
  };

  Map<String, String> structure(Database db) => {
    for (final row in db.select(
      'SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL',
    ))
      '${row['type']} ${row['name']}': row['sql'] as String,
  };

  /// A wallet, a plan, a text that fits it, a payment linked by hand, and a
  /// goal with money reserved.
  String fill(Database db) {
    final ledger = Ledger(db, now: () => now);
    final wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 500000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
    // Written as that version wrote plans, since today's code writes
    // columns it didn't have yet.
    String plan(String id, String title, int amount, {String? account}) {
      final at = now.toIso8601String();
      db.execute(
        'INSERT INTO planned_payments (id, kind, title, currency, '
        'source_account_id, status, created_at, updated_at) '
        "VALUES (?, 'ONE_TIME', ?, 'RWF', ?, 'ACTIVE', ?, ?)",
        [id, title, account, at, at],
      );
      db.execute(
        'INSERT INTO planned_schedules (plan_id, starts_on, repeat, '
        "amount_minor, created_at) VALUES (?, ?, 'ONCE', ?, ?)",
        [id, dayKey(due), amount, at],
      );
      return id;
    }

    final rent = plan('plan:rent', 'Rent', 150000, account: wallet);
    final school = plan('plan:school', 'School', 20000);
    now = DateTime.utc(2026, 11, 25, 12);
    final byHand = ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 20000,
      idempotencyKey: 'hand',
      occurredAt: now,
    );
    ledger.plans.settle(
      planId: school,
      dueOn: due,
      transactionId: byHand,
      amountMinor: 20000,
    );
    ledger.recordFromMessage(
      fromAccountId: wallet,
      feeAccountId: wallet,
      amountMinor: 150000,
      idempotencyKey: 'message:1',
      occurredAt: now,
      needsReview: true,
    );
    final goal = ledger.goals.create(
      name: 'Laptop',
      targetMinor: 100000,
      currency: 'RWF',
    );
    ledger.goals.allocate(
      goalId: goal,
      accountId: wallet,
      amountMinor: 50000,
      operationId: 'a',
    );
    return rent;
  }

  test('automatic links are version 29, right after 28', () {
    expect(appMigrations[28], schemaV29);
  });

  test('upgrading keeps every row, then links what fits', () {
    final old = open(version: _before);
    final rent = fill(old);
    final rows = everything(old);
    final was = structure(old);
    old.close();

    final db = open(version: 29);
    addTearDown(db.close);
    final after = everything(db);
    for (final MapEntry(key: table, value: before) in rows.entries) {
      expect(after[table], before, reason: table);
    }
    for (final MapEntry(key: name, value: before) in was.entries) {
      expect(structure(db)[name], before, reason: name);
    }
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(db.select('PRAGMA quick_check').single.values.single, 'ok');

    final ledger = Ledger(db, now: () => now);
    final worth = ledger.netWorth();
    expect(linkPlannedFromTexts(ledger), 1);
    expect(ledger.plans.occurrence(rent, due).status, OccurrenceStatus.paid);
    expect(ledger.netWorth(), worth);
  });

  test('if it fails part way, nothing of it stays', () {
    final old = open(version: _before);
    fill(old);
    final rows = everything(old);
    old.close();
    expect(
      () => openAppDatabase(
        path: path,
        keyHex: testKey,
        migrations: [
          ...appMigrations.take(_before),
          [...schemaV29, 'CREATE TABLE not valid sql'],
        ],
      ),
      throwsA(anything),
    );
    final db = open(version: _before);
    addTearDown(db.close);
    expect(db.userVersion, _before);
    expect(everything(db), rows);
  });

  test('0.51\'s version refuses the data, and leaves it as it was', () {
    final db = open();
    fill(db);
    final rows = everything(db);
    db.close();
    expect(() => open(version: _before), throwsA(isA<DatabaseOpenException>()));
    final again = open();
    addTearDown(again.close);
    expect(everything(again), rows);
  });

  test('a backup keeps links, and unlinking still works after it', () {
    final db = open();
    final rent = fill(db);
    linkPlannedFromTexts(Ledger(db, now: () => now));
    final rows = everything(db);
    writeBackup(db, backupPath, _password);
    db.close();

    final live = p.join(directory.path, 'other.db');
    stageRestore(
      backupPath: backupPath,
      password: _password,
      stagedPath: stagedRestorePath(live),
      keyHex: _otherKey,
    );
    commitStagedRestore(live);
    applyStagedRestore(live, keyHex: _otherKey);
    final restored = open(key: _otherKey, at: live);
    addTearDown(restored.close);
    expect(everything(restored), rows);

    final ledger = Ledger(restored, now: () => now);
    final settled = ledger.plans.settlementsOf(rent, due).single;
    expect(
      ledger.plans.autoLinkOf(rent, due, settled.transactionId),
      isNotNull,
    );
    unlinkPlanned(
      ledger,
      planId: rent,
      dueOn: due,
      transactionId: settled.transactionId,
    );
    expect(linkPlannedFromTexts(ledger), 0);
  });

  test('a backup from before restores; one with links needs this version', () {
    final old = open(version: _before);
    fill(old);
    writeBackup(old, backupPath, _password);
    old.close();
    final live = p.join(directory.path, 'other.db');
    stageRestore(
      backupPath: backupPath,
      password: _password,
      stagedPath: stagedRestorePath(live),
      keyHex: _otherKey,
    );
    commitStagedRestore(live);
    applyStagedRestore(live, keyHex: _otherKey);
    final restored = open(key: _otherKey, at: live);
    addTearDown(restored.close);
    expect(restored.userVersion, appMigrations.length);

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
