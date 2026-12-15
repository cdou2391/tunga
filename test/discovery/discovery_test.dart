import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/discovery/suggestions.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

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

  /// Receives [amount] from [name] on [day] of each of the four whole months
  /// before November.
  void received(String name, int amount, {int day = 25}) {
    for (final month in [7, 8, 9, 10]) {
      ledger.recordFromMessage(
        toAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: amount,
        idempotencyKey: 'message:in:$name:$month',
        occurredAt: DateTime.utc(2026, month, day, 9),
        counterpartyName: name,
      );
    }
  }

  /// Sends money to [number] [count] times over the last weeks.
  void sendTo(String number, int count, {String? name = 'Test Jess'}) {
    for (var i = 1; i <= count; i++) {
      ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 5000,
        idempotencyKey: 'message:to:$number:$i',
        occurredAt: now.subtract(Duration(days: i * 5)),
        counterpartyName: name,
        counterpartyIdentifier: number,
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

      expect([for (final s in found()) s.name], ['Test Internet', 'Test Gym']);
      expect(found().first.amountMinor, 35000);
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

  group('regular income', () {
    test('comes first, with the day it usually arrives', () {
      monthly('Test Internet', 35000);
      received('Test Employer', 500000, day: 26);

      final first = found().first;
      expect(first.kind, SuggestionKind.planIncome);
      expect(first.key, 'income:name:Test Employer');
      expect(first.amountMinor, 500000);
      expect(first.usualDay, 26);
      expect(found()[1].kind, SuggestionKind.planPayment);
    });

    test('not when it changes a lot, or is planned already', () {
      for (final (month, amount) in [(7, 100000), (8, 300000), (9, 90000)]) {
        ledger.recordFromMessage(
          toAccountId: wallet,
          feeAccountId: wallet,
          amountMinor: amount,
          idempotencyKey: 'message:odd:$month',
          occurredAt: DateTime.utc(2026, month, 3, 9),
          counterpartyName: 'Test Odd Jobs',
        );
      }
      expect(found(), isEmpty);

      received('Test Employer', 500000);
      ledger.plans.add(
        title: 'Test Employer',
        amountMinor: 500000,
        firstDueOn: calendarDay(2026, 11, 25),
        repeat: Repeat.monthly,
        direction: PlanDirection.income,
      );
      expect(found(), isEmpty);
    });

    test('a move from another of their own accounts isn\'t income', () {
      final bank = ledger.createAccount(
        name: 'Bank',
        type: TrackedAccountType.bank,
        openingBalanceMinor: 10000000,
        openedAt: DateTime.utc(2026, 1, 1),
      );
      for (final month in [7, 8, 9, 10]) {
        ledger.recordFromMessage(
          fromAccountId: bank,
          toAccountId: wallet,
          feeAccountId: bank,
          amountMinor: 200000,
          idempotencyKey: 'message:move:$month',
          occurredAt: DateTime.utc(2026, month, 25, 9),
          counterpartyName: 'Test Bank',
        );
      }
      expect(found(), isEmpty);
    });
  });

  group('numbers paid often', () {
    test('three payments to a number not saved', () {
      sendTo('0788123456', 3);
      final suggestion = found().single;
      expect(suggestion.kind, SuggestionKind.saveRecipient);
      expect(suggestion.key, 'save:250788123456');
      expect(suggestion.name, 'Test Jess');
      expect(suggestion.times, 3);
    });

    test('not twice, masked, or saved even for someone archived', () {
      sendTo('0788123456', 2);
      sendTo('25078****456', 4);
      expect(found(), isEmpty);

      sendTo('0722000111', 3, name: null);
      expect(found().single.name, '+250 722 000 111');
      final id = ledger.beneficiaries.add(
        name: 'Test Ann',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'Airtel Money',
        identifier: '0722000111',
      );
      ledger.beneficiaries.archive(id);
      expect(found(), isEmpty);
    });
  });

  group('merchant codes paid often', () {
    test('three payments to a merchant code not saved', () {
      sendTo('1234567', 3, name: 'Test Shop');
      final suggestion = found().single;
      expect(suggestion.kind, SuggestionKind.saveRecipient);
      expect(suggestion.isMerchant, isTrue);
      expect(suggestion.key, 'save:merchant:1234567');
      expect(suggestion.identifier, '1234567');
      expect(suggestion.name, 'Test Shop');
    });

    test('saving it keeps a business paid by merchant code', () {
      sendTo('1234567', 3, name: 'Test Shop');
      addSuggestion(ledger, found().single, now: () => now);

      final saved = ledger.beneficiaries.active().single;
      expect(saved.displayName, 'Test Shop');
      expect(saved.partyType, PartyType.business);
      expect(saved.kind, DestinationKind.merchantCode);
      expect(saved.identifier, '1234567');
      expect(found(), isEmpty);
    });

    test('not a bank account number, nor a code already saved', () {
      sendTo('0004000000999', 4, name: 'Test Bank Account');
      expect(found(), isEmpty);

      sendTo('7654321', 3, name: 'Test Cafe');
      ledger.beneficiaries.add(
        name: 'Test Cafe',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '7654321',
      );
      expect(found(), isEmpty);
    });

    testWidgets('the banner says it is a merchant code', (tester) async {
      sendTo('1234567', 3, name: 'Test Shop');
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: Scaffold(
            body: SuggestionBanner(
              suggestion: found().single,
              isHidden: false,
              onAct: () {},
              onSnooze: () {},
              onDismiss: () {},
            ),
          ),
        ),
      );

      expect(find.text('Pay Test Shop faster next time'), findsOneWidget);
      expect(
        find.text("You've paid merchant code 1234567 3 times lately."),
        findsOneWidget,
      );
      expect(find.text('Save merchant'), findsOneWidget);
    });
  });

  group('helpers', () {
    test('day of the month as an ordinal', () {
      expect(
        [
          for (final d in [1, 2, 3, 4, 11, 12, 13, 21, 22, 23, 25])
            ordinalDay(d),
        ],
        [
          '1st',
          '2nd',
          '3rd',
          '4th',
          '11th',
          '12th',
          '13th',
          '21st',
          '22nd',
          '23rd',
          '25th',
        ],
      );
    });

    test('next day of the month, on a short month\'s last day', () {
      expect(
        nextDayOfMonth(calendarDay(2026, 11, 20), 25),
        calendarDay(2026, 11, 25),
      );
      expect(
        nextDayOfMonth(calendarDay(2026, 11, 26), 25),
        calendarDay(2026, 12, 25),
      );
      expect(
        nextDayOfMonth(calendarDay(2027, 2, 1), 31),
        calendarDay(2027, 2, 28),
      );
      expect(
        nextDayOfMonth(calendarDay(2026, 12, 31), 30),
        calendarDay(2027, 1, 30),
      );
    });

    test('payday months suit income from the 25th to the 28th', () {
      expect([24, 25, 28, 29].map(suitsPaydayMonth), [
        false,
        true,
        true,
        false,
      ]);
    });
  });

  group('Home', () {
    test('shows only the most important one, and keeps showing it', () {
      monthly('Test Internet', 35000);
      monthly('Test Gym', 20000);

      expect(home()?.name, 'Test Internet');
      now = now.add(const Duration(days: 3));
      expect(home()?.name, 'Test Internet');
    });

    test('after an answer, the next waits a day', () {
      monthly('Test Internet', 35000);
      monthly('Test Gym', 20000);
      final first = home()!;

      ledger.discovery.snooze(first.key);
      expect(home(), isNull);
      now = now.add(const Duration(hours: 25));
      expect(home()?.name, 'Test Gym');
    });

    test('put off comes back after a week; turned down never does', () {
      monthly('Test Internet', 35000);
      ledger.discovery.snooze(home()!.key);

      now = now.add(const Duration(days: 6));
      expect(home(), isNull);
      now = now.add(const Duration(days: 2));
      final back = home()!;
      expect(back.name, 'Test Internet');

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
      expect(home()?.name, 'Test Internet');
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
