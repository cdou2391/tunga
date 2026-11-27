import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String momo;
  final now = DateTime.parse('2026-11-20T09:00:00+02:00');
  const groceries = 'category:food';
  const transport = 'category:transport';
  var count = 0;

  setUp(() {
    count = 0;
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    momo = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      maskedIdentifier: '3783',
      openingBalanceMinor: 1000000,
      openedAt: DateTime(2026, 1, 1),
    );
  });

  tearDown(() => database.dispose());

  /// Money sent from a text, on day [day] of November.
  String paid({
    String to = '250788111111',
    String name = 'SHOP ONE',
    String? category,
    int day = 1,
    bool waiting = false,
    int amount = 1000,
  }) => ledger.recordFromMessage(
    fromAccountId: momo,
    feeAccountId: momo,
    amountMinor: amount,
    idempotencyKey: 'message:${count++}',
    occurredAt: DateTime(2026, 11, day, 12),
    counterpartyName: name,
    counterpartyIdentifier: to,
    categoryId: category,
    needsReview: waiting,
  );

  /// Money received from a text, the sender's number masked.
  String received({
    String name = 'EMPLOYER LTD',
    String? category,
    int day = 1,
  }) {
    final id = ledger.recordFromMessage(
      toAccountId: momo,
      feeAccountId: momo,
      amountMinor: 50000,
      idempotencyKey: 'message:${count++}',
      occurredAt: DateTime(2026, 11, day, 12),
      counterpartyName: name,
      counterpartyIdentifier: '*********111',
    );
    if (category != null) {
      ledger.changeCategory(transactionId: id, categoryId: category);
    }
    return id;
  }

  String? categoryOf(String id) => ledger.activityItem(id).categoryId;
  int fill() => ledger.categoryHabits.fillUncategorized();

  test('three alike give the next one their category', () {
    for (var day = 1; day <= 3; day++) {
      paid(category: groceries, day: day);
    }
    final next = paid(day: 4);

    expect(fill(), 1);
    expect(categoryOf(next), groceries);
  });

  test('the number decides, however it is written', () {
    for (var day = 1; day <= 3; day++) {
      paid(to: '0788111111', category: groceries, day: day);
    }
    final next = paid(to: '250788111111', name: 'Other name', day: 4);

    fill();
    expect(categoryOf(next), groceries);
  });

  test('two, or three that disagree, aren\'t enough', () {
    paid(category: groceries, day: 1);
    paid(category: groceries, day: 2);
    final next = paid(day: 4);
    expect(fill(), 0);

    paid(category: transport, day: 3);
    expect(fill(), 0);
    expect(categoryOf(next), 'category:uncategorized_expense');
  });

  test('only the latest three count', () {
    paid(category: transport, day: 1);
    for (var day = 2; day <= 4; day++) {
      paid(category: groceries, day: day);
    }
    final next = paid(day: 5);

    fill();
    expect(categoryOf(next), groceries);
  });

  test('a category already given is never changed', () {
    for (var day = 1; day <= 3; day++) {
      paid(category: groceries, day: day);
    }
    final airtime = paid(category: 'category:airtime', day: 4);

    expect(fill(), 0);
    expect(categoryOf(airtime), 'category:airtime');
  });

  test('past Uncategorized ones take it too', () {
    final older = paid(day: 1);
    for (var day = 2; day <= 4; day++) {
      paid(category: groceries, day: day);
    }

    expect(fill(), 1);
    expect(categoryOf(older), groceries);
  });

  test('ones still waiting for review don\'t count, but can take it', () {
    paid(category: groceries, day: 1);
    paid(category: groceries, day: 2);
    paid(category: groceries, day: 3, waiting: true);
    final next = paid(day: 4, waiting: true);
    expect(fill(), 0);

    paid(category: groceries, day: 4);
    expect(fill(), 1);
    expect(categoryOf(next), groceries);
  });

  test('corrected ones don\'t count', () {
    paid(category: groceries, day: 1);
    paid(category: groceries, day: 2);
    final mistaken = paid(category: groceries, day: 3);
    ledger.reverse(transactionId: mistaken, idempotencyKey: 'undo');
    paid(day: 4);

    expect(fill(), 0);
  });

  test('someone else\'s habit isn\'t used', () {
    for (var day = 1; day <= 3; day++) {
      paid(category: groceries, day: day);
    }
    final other = paid(to: '250788222222', name: 'SHOP TWO', day: 4);

    expect(fill(), 0);
    expect(categoryOf(other), 'category:uncategorized_expense');
  });

  test('money received goes by the name, in income categories', () {
    for (var day = 1; day <= 3; day++) {
      received(category: 'category:salary', day: day);
    }
    final next = received(day: 4);
    // Paying them isn't the same habit.
    final paidThem = paid(name: 'EMPLOYER LTD', to: '250788333333', day: 4);

    expect(fill(), 1);
    expect(categoryOf(next), 'category:salary');
    expect(categoryOf(paidThem), 'category:uncategorized_expense');
  });

  test('an archived category isn\'t given', () {
    final mine = ledger.createCategory(
      name: 'Snacks',
      kind: LedgerAccountKind.expense,
      iconKey: 'food',
    );
    for (var day = 1; day <= 3; day++) {
      paid(category: mine, day: day);
    }
    ledger.archiveCategory(mine);
    paid(day: 4);

    expect(fill(), 0);
  });

  test('loan categories aren\'t learned', () {
    for (var day = 1; day <= 3; day++) {
      final id = paid(day: day);
      ledger.changeCategory(
        transactionId: id,
        categoryId: loanRepaymentCategoryId,
      );
    }
    paid(day: 4);

    expect(fill(), 0);
  });

  test('a saved beneficiary\'s habit, for picking a category', () {
    final annette = ledger.beneficiaries.add(
      name: 'Annette',
      partyType: PartyType.person,
      kind: DestinationKind.phone,
      provider: 'MTN MoMo',
      identifier: '0788111111',
    );
    for (var day = 1; day <= 3; day++) {
      ledger.recordManualPayment(
        accountId: momo,
        amountMinor: 1000,
        idempotencyKey: 'hand:$day',
        categoryId: 'category:family',
        beneficiaryId: annette,
        occurredAt: DateTime(2026, 11, day),
      );
    }

    expect(ledger.categoryHabits.forBeneficiary(annette), 'category:family');
    expect(
      ledger.categoryHabits.forBeneficiary(annette, isIncome: true),
      isNull,
    );
  });

  test('a text is categorised once it is recorded', () {
    final payments = PaymentOrchestrator(
      database.db,
      ledger,
      const RailRegistry([]),
      now: () => now,
    );
    for (var day = 1; day <= 3; day++) {
      paid(
        to: '250788999999',
        name: 'Test PERSON',
        category: groceries,
        day: day,
      );
    }
    final result = payments.receiveMessage(
      '*165*S*500 RWF transferred to Test PERSON (250788999999) at '
      '2026-11-20 15:19:27 .Fee: 20RWF.Balance: 42230RWF.Dial *182*1*3#',
    );

    expect(result, MessageResult.recorded);
    final all = ledger.activities(accountId: momo);
    final text = all.firstWhere((item) => item.type == TransactionType.payment);
    expect(text.categoryId, groceries);
  });

  group('from the merchant\'s name', () {
    test('markets of every kind are Groceries', () {
      final names = [
        'CITY MARKET Ltd',
        'Simba Supermarket',
        'KIGALI MINI MARKET',
        'Nyamirambo Mini-Market',
        'T2000 MINIMARKET',
        'Fresh Mart',
        'Supermarché du Coin',
        'ALIMENTATION LA FAMILLE',
        'Green Grocery',
      ];
      final ids = [
        for (final (i, name) in names.indexed)
          paid(name: name, to: '25078811${1000 + i}'),
      ];

      expect(fill(), names.length);
      for (final id in ids) {
        expect(categoryOf(id), groceries);
      }
    });

    test('only whole words count', () {
      final marketing = paid(name: 'BRIGHT MARKETING LTD');
      final smart = paid(name: 'SMART SOLUTIONS', to: '250788222222');

      expect(fill(), 0);
      expect(categoryOf(marketing), 'category:uncategorized_expense');
      expect(categoryOf(smart), 'category:uncategorized_expense');
    });

    test('pharmacies are Health, cafés are Restaurants', () {
      final pharmacy = paid(name: 'PHARMACIE VINCA');
      final cafe = paid(name: 'Bourbon Coffee', to: '250788222222');

      fill();
      expect(categoryOf(pharmacy), 'category:health');
      expect(categoryOf(cafe), 'category:restaurants');
    });

    test('a category already given is never changed', () {
      final chosen = paid(name: 'CITY MARKET', category: transport);

      expect(fill(), 0);
      expect(categoryOf(chosen), transport);
    });

    test('nor one the person changes it to afterwards', () {
      final id = paid(name: 'CITY MARKET');
      fill();
      ledger.changeCategory(transactionId: id, categoryId: transport);

      expect(fill(), 0);
      expect(categoryOf(id), transport);
    });

    test('a habit with that merchant comes first', () {
      for (var day = 1; day <= 3; day++) {
        paid(name: 'CITY MARKET', category: transport, day: day);
      }
      final next = paid(name: 'CITY MARKET', day: 4);

      fill();
      expect(categoryOf(next), transport);
    });

    test('money received isn\'t given a spending category', () {
      final id = received(name: 'CITY MARKET');

      expect(fill(), 0);
      expect(categoryOf(id), 'category:uncategorized_income');
    });

    test('an archived category isn\'t given', () {
      ledger.archiveCategory(groceries);
      final id = paid(name: 'CITY MARKET');

      expect(fill(), 0);
      expect(categoryOf(id), 'category:uncategorized_expense');
    });

    test('ones still waiting for review take it too', () {
      final id = paid(name: 'CITY MARKET', waiting: true);

      expect(fill(), 1);
      expect(categoryOf(id), groceries);
    });
  });

  test('a year of heavy use is quick', () {
    for (var i = 0; i < 10950; i++) {
      paid(
        to: '25078800${(i % 400).toString().padLeft(4, '0')}',
        name: 'Shop ${i % 400}',
        category: i % 7 == 0 ? null : groceries,
        day: 1 + i % 19,
      );
    }
    final watch = Stopwatch()..start();
    final changed = fill();
    watch.stop();
    expect(changed, greaterThan(0));
    // ignore: avoid_print
    print('Filled $changed in ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(1500));

    // Each new text, with some left Uncategorized for good.
    paid(to: '250789999999', name: 'Nobody', day: 19);
    watch
      ..reset()
      ..start();
    expect(fill(), 0);
    watch.stop();
    // ignore: avoid_print
    print('Checked again in ${watch.elapsedMilliseconds} ms');
    expect(watch.elapsedMilliseconds, lessThan(300));
  });
}
