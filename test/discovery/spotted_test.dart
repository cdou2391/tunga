import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/discovery/spotted.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  final now = DateTime(2026, 12, 15, 10);
  var keys = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 5000000,
      openedAt: DateTime(2026, 8, 1),
    );
  });

  tearDown(() => database.dispose());

  void spend(int amount, String category, DateTime at) =>
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: amount,
        categoryId: 'category:$category',
        counterpartyName: 'Test Shop',
        occurredAt: at,
        idempotencyKey: 'pay:${keys++}',
      );

  List<SpottedSpending> spending() =>
      spotSpending(ledger, now: now, currency: 'RWF');

  group('spending', () {
    test('averages each category over the last three whole months', () {
      for (final (month, food) in [(9, 150000), (10, 180000), (11, 210000)]) {
        spend(food, 'food', DateTime(2026, month, 10));
        spend(30000, 'transport', DateTime(2026, month, 12));
      }
      // This month isn't over, so it doesn't count.
      spend(900000, 'shopping', DateTime(2026, 12, 3));

      final found = spending();
      expect(found.map((s) => s.categoryId), [
        'category:food',
        'category:transport',
      ]);
      expect(found.first.monthlyMinor, 180000);
      expect(found.first.months, 3);
      expect(found.last.monthlyMinor, 30000);
    });

    test('only months the records cover from their first day', () {
      // The first record is mid-October, so October isn't whole.
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 1000,
        counterpartyName: 'Test Shop',
        categoryId: 'category:food',
        occurredAt: DateTime(2026, 10, 20),
        idempotencyKey: 'first',
      );
      database.db.execute(
        "UPDATE transactions SET occurred_at = ? WHERE type = 'OPENING_BALANCE'",
        [DateTime(2026, 10, 20).toUtc().toIso8601String()],
      );
      spend(60000, 'food', DateTime(2026, 11, 8));

      final found = spending().single;
      expect(found.months, 1);
      expect(found.monthlyMinor, 60000);
    });

    test('the three biggest, and nothing without a whole month', () {
      expect(spending(), isEmpty);
      for (final (category, amount) in [
        ('food', 100000),
        ('transport', 20000),
        ('shopping', 50000),
        ('health', 10000),
      ]) {
        spend(amount, category, DateTime(2026, 11, 5));
      }
      expect(spending().map((s) => s.categoryId), [
        'category:food',
        'category:shopping',
        'category:transport',
      ]);
    });
  });

  group('saving', () {
    late String savings;

    setUp(() {
      savings = ledger.createAccount(
        name: 'Test Savings',
        type: TrackedAccountType.savings,
        institution: 'Made up',
        openingBalanceMinor: 0,
        openedAt: DateTime(2026, 8, 1),
      );
    });

    String move(int amount, DateTime at) => ledger.recordTransfer(
      fromAccountId: wallet,
      toAccountId: savings,
      amountMinor: amount,
      idempotencyKey: 'move:${keys++}',
      occurredAt: at,
    );

    test('moves into savings more than once lately', () {
      move(50000, DateTime(2026, 10, 1));
      expect(spotSaving(ledger, now: now), isEmpty);

      move(70000, DateTime(2026, 11, 1));
      final found = spotSaving(ledger, now: now).single;
      expect(found.accountName, 'Test Savings');
      expect(found.totalMinor, 120000);
      expect(found.times, 2);
    });

    test('not moves reversed since, nor ones long ago', () {
      move(50000, DateTime(2026, 6, 1));
      move(50000, DateTime(2026, 11, 1));
      final undone = move(50000, DateTime(2026, 11, 20));
      ledger.reverse(transactionId: undone, idempotencyKey: 'undo');

      expect(spotSaving(ledger, now: now), isEmpty);
    });
  });
}
