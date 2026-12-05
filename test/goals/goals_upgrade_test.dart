import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/backup/backup.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/data/database/schema_v28.dart';
import 'package:tunga/goals/goal_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/later_schema.dart';
import '../support/test_database.dart';

const String _otherKey =
    'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';
const String _password = 'made up password';

/// The version before goals.
const int _before = 27;

void main() {
  late Directory directory;
  late String path;
  late String backupPath;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('tunga_goals_');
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

  /// Every row of every table, by table.
  /// Every row of every table, by table, without what was added since.
  Map<String, String> everything(Database db) => rowsBeforeLaterMigrations(db);

  Map<String, String> structure(Database db) => {
    for (final row in db.select(
      'SELECT type, name, sql FROM sqlite_master WHERE sql IS NOT NULL',
    ))
      '${row['type']} ${row['name']}': row['sql'] as String,
  };

  /// Made-up data touching every part goals read: accounts, payments with a
  /// fee, a transfer, a refund, a loan with a repayment, and a plan.
  void fill(Database db) {
    final ledger = Ledger(db);
    final bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 500000,
    );
    final cash = ledger.createAccount(
      name: 'Cash',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 20000,
    );
    ledger.createAccount(
      name: 'Card',
      type: TrackedAccountType.creditCard,
      institution: 'Made up',
      openingBalanceMinor: 1000,
    );
    ledger.recordIncome(
      accountId: bank,
      amountMinor: 300000,
      idempotencyKey: 'income',
    );
    final paid = ledger.recordManualPayment(
      accountId: bank,
      amountMinor: 40000,
      feeMinor: 250,
      categoryId: 'category:food',
      counterpartyName: 'Shop',
      idempotencyKey: 'payment',
    );
    ledger.refund(transactionId: paid, idempotencyKey: 'refund');
    ledger.recordTransfer(
      fromAccountId: bank,
      toAccountId: cash,
      amountMinor: 5000,
      idempotencyKey: 'transfer',
    );
    final loan = ledger.addLoan(
      name: 'Loan',
      lender: 'Lender',
      currency: 'RWF',
      outstandingMinor: 100000,
    );
    ledger.recordLoanRepayment(
      loanId: loan,
      accountId: bank,
      amountMinor: 10000,
      principalMinor: 9000,
      idempotencyKey: 'repayment',
    );
    // Written as that version wrote plans, since today's code writes
    // columns it didn't have yet.
    const at = '2026-11-01T00:00:00.000Z';
    db.execute(
      'INSERT INTO planned_payments (id, kind, title, currency, status, '
      "created_at, updated_at) VALUES ('plan:rent', 'RECURRING', 'Rent', "
      "'RWF', 'ACTIVE', ?, ?)",
      [at, at],
    );
    db.execute(
      'INSERT INTO planned_schedules (plan_id, starts_on, repeat, '
      "amount_minor, created_at) VALUES ('plan:rent', '2026-12-01', "
      "'MONTHLY', 150000, ?)",
      [at],
    );
    ledger.archiveAccount(cash);
  }

  ({Map<String, int> netWorth, List<(String, int)> balances}) totals(
    Ledger ledger,
  ) => (
    netWorth: ledger.netWorth(),
    balances: [
      for (final account in ledger.accounts(includeArchived: true))
        (account.name, account.balanceMinor),
    ],
  );

  test('goals are version 28, right after 27', () {
    expect(appMigrations.length, greaterThanOrEqualTo(28));
    expect(appMigrations[27], schemaV28);
  });

  test('upgrading keeps every row and everything already there', () {
    final old = open(version: _before);
    fill(old);
    final rows = everything(old);
    final was = structure(old);
    old.close();

    final db = open();
    addTearDown(db.close);
    expect(db.userVersion, appMigrations.length);
    final after = everything(db);
    for (final MapEntry(key: table, value: before) in rows.entries) {
      expect(after[table], before, reason: table);
    }
    final now = structure(db);
    for (final MapEntry(key: name, value: before) in was.entries) {
      if (tablesChangedLater.contains(name)) continue;
      expect(now[name], before, reason: name);
    }
    expect(
      after.keys.toSet().difference(rows.keys.toSet()),
      containsAll(['goals', 'goal_allocation_events', 'goal_usage_links']),
    );
    expect(db.select('PRAGMA foreign_key_check'), isEmpty);
    expect(db.select('PRAGMA quick_check').single.values.single, 'ok');
    expect(
      File(migrationBackupPath(path, appMigrations.length)).existsSync(),
      isTrue,
    );
  });

  test('balances and net worth are the same after upgrading, and usable', () {
    final old = open(version: _before);
    fill(old);
    final before = totals(Ledger(old));
    old.close();

    final db = open();
    addTearDown(db.close);
    final ledger = Ledger(db);
    final after = totals(ledger);
    expect(after.netWorth, before.netWorth);
    expect(after.balances, before.balances);
    final bank = ledger.accounts().firstWhere((a) => a.name == 'Bank').id;
    final goal = ledger.goals.create(
      name: 'Laptop',
      targetMinor: 1000,
      currency: 'RWF',
    );
    ledger.goals.allocate(
      goalId: goal,
      accountId: bank,
      amountMinor: 1000,
      operationId: 'a',
    );
    expect(ledger.goals.load().of(goal)!.isTargetReached, isTrue);
    expect(totals(ledger).netWorth, before.netWorth);
  });

  test('the first version upgrades all the way', () {
    open(version: 1).close();
    final db = open();
    addTearDown(db.close);
    expect(db.userVersion, appMigrations.length);
    expect(Ledger(db).goals.load().goals, isEmpty);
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
          [...schemaV28, 'CREATE TABLE not valid sql'],
        ],
      ),
      throwsA(anything),
    );
    final db = open(version: _before);
    addTearDown(db.close);
    expect(db.userVersion, _before);
    expect(everything(db), rows);
  });

  test('a version without goals refuses the data, and leaves it as it was', () {
    final db = open();
    fill(db);
    final rows = everything(db);
    db.close();
    expect(() => open(version: _before), throwsA(isA<DatabaseOpenException>()));
    final again = open();
    addTearDown(again.close);
    expect(everything(again), rows);
  });

  group('backups', () {
    /// Two goals on one short account: used, linked, undone, moved, completed
    /// and archived between them.
    ({String short, String done}) fillGoals(Database db) {
      fill(db);
      final ledger = Ledger(db);
      final goals = ledger.goals;
      final bank = ledger.accounts().firstWhere((a) => a.name == 'Bank').id;
      final savings = ledger.createAccount(
        name: 'Savings',
        type: TrackedAccountType.savings,
        institution: 'Made up',
        openingBalanceMinor: 90000,
      );
      final short = goals.create(
        name: 'House',
        targetMinor: 900000,
        currency: 'RWF',
        targetOn: DateTime(2027, 6, 1),
      );
      final done = goals.create(
        name: 'Laptop',
        targetMinor: 50000,
        currency: 'RWF',
      );
      final put = goals.create(
        name: 'Trip',
        targetMinor: 50000,
        currency: 'RWF',
      );
      goals.allocate(
        goalId: short,
        accountId: bank,
        amountMinor: 600000,
        operationId: '1',
      );
      goals.allocate(
        goalId: done,
        accountId: bank,
        amountMinor: 50000,
        operationId: '2',
      );
      goals.move(
        goalId: done,
        fromAccountId: bank,
        toAccountId: savings,
        amountMinor: 20000,
        operationId: '3',
      );
      final payment = ledger.recordManualPayment(
        accountId: bank,
        amountMinor: 30000,
        feeMinor: 0,
        categoryId: 'category:shopping',
        counterpartyName: 'Shop',
        idempotencyKey: 'laptop',
      );
      goals.use(
        goalId: done,
        accountId: bank,
        amountMinor: 30000,
        operationId: '4',
        transactionId: payment,
      );
      goals.complete(done);
      goals.allocate(
        goalId: put,
        accountId: savings,
        amountMinor: 1000,
        operationId: '5',
      );
      goals.use(
        goalId: put,
        accountId: savings,
        amountMinor: 1000,
        operationId: '6',
      );
      goals.undoUse(usageOperationId: '6', operationId: '7');
      goals.archive(put, releaseReserved: true);
      ledger.recordManualPayment(
        accountId: bank,
        amountMinor: 300000,
        feeMinor: 0,
        categoryId: 'category:shopping',
        counterpartyName: 'Owner',
        idempotencyKey: 'rent',
      );
      return (short: short, done: done);
    }

    Database restoreTo(String livePath) {
      stageRestore(
        backupPath: backupPath,
        password: _password,
        stagedPath: stagedRestorePath(livePath),
        keyHex: _otherKey,
      );
      commitStagedRestore(livePath);
      expect(applyStagedRestore(livePath, keyHex: _otherKey), isTrue);
      return open(key: _otherKey, at: livePath);
    }

    test('keep goals, their money, history and links', () {
      final db = open();
      final ids = fillGoals(db);
      final rows = everything(db);
      final before = Ledger(db).goals.load();
      writeBackup(db, backupPath, _password);
      db.close();

      final restored = restoreTo(p.join(directory.path, 'other.db'));
      addTearDown(restored.close);
      expect(everything(restored), rows);
      expect(restored.select('PRAGMA foreign_key_check'), isEmpty);

      final goals = Ledger(restored).goals;
      final after = goals.load();
      for (final id in [ids.short, ids.done]) {
        expect(after.of(id)!.progress, before.of(id)!.progress);
        expect(after.of(id)!.backed, before.of(id)!.backed);
        expect(after.of(id)!.usedMinor, before.of(id)!.usedMinor);
      }
      expect(after.of(ids.short)!.isUnderfunded, isTrue);
      expect(after.of(ids.done)!.goal.status, GoalStatus.completed);
      expect(after.of(ids.done)!.usages.single.isLinked, isTrue);
      expect(goals.history(ids.done), hasLength(3));
      // The rules came too: events still can't be changed.
      expect(
        () => restored.execute('DELETE FROM goal_allocation_events'),
        throwsA(isA<SqliteException>()),
      );
    });

    test('from before goals restore, with none', () {
      final old = open(version: _before);
      fill(old);
      final before = totals(Ledger(old));
      writeBackup(old, backupPath, _password);
      old.close();

      final restored = restoreTo(p.join(directory.path, 'other.db'));
      addTearDown(restored.close);
      expect(restored.userVersion, appMigrations.length);
      final ledger = Ledger(restored);
      expect(totals(ledger).netWorth, before.netWorth);
      expect(totals(ledger).balances, before.balances);
      expect(ledger.goals.load().goals, isEmpty);
    });

    test('with goals are refused by a version without them', () {
      final db = open();
      fillGoals(db);
      writeBackup(db, backupPath, _password);
      db.close();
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

    test('an undone restore brings the goals back', () {
      final live = p.join(directory.path, 'live.db');
      final db = open(key: _otherKey, at: live);
      fillGoals(db);
      final rows = everything(db);
      db.close();

      final old = open(version: _before);
      fill(old);
      writeBackup(old, backupPath, _password);
      old.close();
      restoreTo(live).close();

      expect(stageUndoRestore(livePath: live, keyHex: _otherKey), isTrue);
      commitStagedRestore(live);
      applyStagedRestore(live, keyHex: _otherKey);
      final back = open(key: _otherKey, at: live);
      addTearDown(back.close);
      expect(everything(back), rows);
    });
  });
}
