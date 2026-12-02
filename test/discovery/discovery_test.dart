import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/discovery/suggestions.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  // Midday in Rwanda on 20 Nov 2026; made-up figures throughout.
  var now = DateTime.utc(2026, 11, 20, 10);

  setUp(() {
    now = DateTime.utc(2026, 11, 20, 10);
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 10000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  /// Pays [name] [amount] on the 5th of each of the four whole months before
  /// November.
  void monthly(String name, int amount) {
    for (final month in [7, 8, 9, 10]) {
      ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: amount,
        idempotencyKey: 'message:$name:$month',
        occurredAt: DateTime.utc(2026, month, 5, 9),
        counterpartyName: name,
      );
    }
  }

  List<Suggestion> found() =>
      findSuggestions(ledger, now: now, currency: 'RWF');

  Suggestion? home() => homeSuggestion(ledger, now: now, currency: 'RWF');

  group('finding', () {
    test('a payment made about the same each month, biggest first', () {
      monthly('Test Internet', 35000);
      monthly('Test Gym', 20000);

      expect(
        [for (final s in found()) s.cost.name],
        ['Test Internet', 'Test Gym'],
      );
      expect(found().first.cost.monthlyMinor, 35000);
      expect(found().first.key, 'plan:name:Test Internet');
    });

    test('nothing from no history, or a payment already planned', () {
      expect(found(), isEmpty);
      monthly('Test Internet', 35000);
      ledger.plans.add(
        title: 'Test Internet',
        amountMinor: 35000,
        firstDueOn: calendarDay(2026, 12, 5),
        repeat: Repeat.monthly,
      );
      expect(found(), isEmpty);
    });
  });

  group('Home', () {
    test('shows only the most important one, and keeps showing it', () {
      monthly('Test Internet', 35000);
      monthly('Test Gym', 20000);

      expect(home()?.cost.name, 'Test Internet');
      now = now.add(const Duration(days: 3));
      expect(home()?.cost.name, 'Test Internet');
    });

    test('after an answer, the next waits a day', () {
      monthly('Test Internet', 35000);
      monthly('Test Gym', 20000);
      final first = home()!;

      ledger.discovery.snooze(first.key);
      expect(home(), isNull);
      now = now.add(const Duration(hours: 25));
      expect(home()?.cost.name, 'Test Gym');
    });

    test('put off comes back after a week; turned down never does', () {
      monthly('Test Internet', 35000);
      ledger.discovery.snooze(home()!.key);

      now = now.add(const Duration(days: 6));
      expect(home(), isNull);
      now = now.add(const Duration(days: 2));
      final back = home()!;
      expect(back.cost.name, 'Test Internet');

      ledger.discovery.dismiss(back.key);
      now = now.add(const Duration(days: 60));
      expect(home(), isNull);
    });

    test('acted on, it is settled', () {
      monthly('Test Internet', 35000);
      ledger.discovery.resolve(home()!.key);
      now = now.add(const Duration(days: 2));
      expect(home(), isNull);
    });

    test('none when suggestions are turned off', () {
      monthly('Test Internet', 35000);
      ledger.discovery.setOn(false);
      expect(ledger.discovery.isOn, isFalse);
      expect(home(), isNull);
      ledger.discovery.setOn(true);
      expect(home()?.cost.name, 'Test Internet');
    });

    test('answers survive reopening the data', () {
      monthly('Test Internet', 35000);
      ledger.discovery.dismiss(home()!.key);
      final reopened = Ledger(database.db, now: () => now);
      now = now.add(const Duration(days: 2));
      expect(homeSuggestion(reopened, now: now, currency: 'RWF'), isNull);
    });
  });
}
