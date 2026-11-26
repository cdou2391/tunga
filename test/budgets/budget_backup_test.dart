import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/backup/backup.dart';
import 'package:tunga/budgets/budget_types.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

const String _otherKey =
    'ffeeddccbbaa99887766554433221100ffeeddccbbaa99887766554433221100';

void main() {
  test('a backup carries budgets, their history, plans and cushions', () {
    final source = TestDatabase();
    final other = Directory.systemTemp.createTempSync('tunga_budget_backup_');
    addTearDown(() {
      source.dispose();
      other.deleteSync(recursive: true);
    });
    var now = DateTime(2026, 11, 14, 10);
    final ledger = Ledger(source.db, now: () => now);
    final wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 1, 1),
    );
    final id = ledger.budgets.create(
      name: 'Food',
      currency: 'RWF',
      amountMinor: 200000,
      categoryIds: ['category:food', 'category:restaurants'],
      kind: BudgetKind.essential,
    );
    ledger.budgets.includePlan(
      id,
      ledger.plans.add(
        title: 'Market day',
        amountMinor: 20000,
        firstDueOn: DateTime(2026, 11, 20),
        categoryId: 'category:food',
      ),
    );
    ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 30000,
      categoryId: 'category:restaurants',
      counterpartyName: 'Test Cafe',
      occurredAt: DateTime(2026, 11, 10),
      idempotencyKey: 'pay:1',
    );
    now = DateTime(2026, 12, 3);
    ledger.budgets.setCategories(id, ['category:food']);
    ledger.budgets.setCycleAmount(id, '2026-12', 150000);
    ledger.cushions.set('RWF', 50000);
    ledger.cushions.set('USD', 0);

    final backupPath = p.join(other.path, 'backup.tunga');
    final staged = p.join(other.path, 'staged.db');
    writeBackup(source.db, backupPath, 'made up password');
    stageRestore(
      backupPath: backupPath,
      password: 'made up password',
      stagedPath: staged,
      keyHex: _otherKey,
    );
    final restored = openAppDatabase(path: staged, keyHex: _otherKey);
    addTearDown(restored.close);
    final copy = Ledger(restored, now: () => now);

    final november = copy.budgets.cycleOf(id, '2026-11');
    expect(november.budget.categoryIds, hasLength(2));
    expect(november.spentMinor, 30000);
    final december = copy.budgets.cycleOf(id, '2026-12');
    expect(december.budget.categoryIds, ['category:food']);
    expect(december.limitMinor, 150000);
    expect(december.budget.kind, BudgetKind.essential);
    expect(december.budget.planIds, hasLength(1));
    // Safety cushions, zero included, for To spend.
    expect(copy.cushions.all(), {'RWF': 50000, 'USD': 0});
  });
}
