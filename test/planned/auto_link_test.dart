import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/app_shell.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/categories/category_keys.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/loans/loans_screen.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/planned/auto_link.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/phone_reminders.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/profile/profile_screen.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_message_source.dart';
import '../support/fake_profile_store.dart';
import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

class _Reminders implements PhoneReminders {
  final synced = <List<PhoneReminder>>[];

  @override
  Future<void> sync(List<PhoneReminder> reminders) async =>
      synced.add(reminders);

  @override
  Future<NotificationAccess> requestAccess() async =>
      NotificationAccess.granted;

  @override
  Future<void> openSettings() async {}
}

// Made up, in M-Money's formats.
String sent(int amount, String at, {String balance = '42230'}) =>
    '*165*S*$amount RWF transferred to Test PERSON (250788123456) at '
    '$at .Fee: 20RWF.Balance: ${balance}RWF.Dial *182*1*3#';

String received(int amount, String at, {String id = '30000000001'}) =>
    'You have received $amount RWF from TEST PERSON (*********915) at $at. '
    'Message from sender: Pay. Balance:42210 RWF. FT Id: $id.';

String loanUsed(String at) =>
    '7250 RWF has been used to pay your loan at $at. Your new balance: '
    '32750 RWF. Financial Transaction Id: 31600000001.';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late String momo;
  late String bank;
  late String landlord;
  late DateTime now;
  var key = 0;

  DateTime day(int year, int month, int date) => calendarDay(year, month, date);
  final due = calendarDay(2026, 11, 25);

  setUp(() {
    // Plans are made on 1 Nov; payments happen from then on.
    now = DateTime.utc(2026, 11, 1, 10);
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(_Dialer())]),
      now: () => now,
    );
    momo = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 1000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 1000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
    landlord = ledger.beneficiaries.add(
      name: 'Landlord',
      partyType: PartyType.person,
      kind: DestinationKind.phone,
      provider: 'MTN MoMo',
      identifier: '0788123456',
    );
  });

  tearDown(() => database.dispose());

  group('a card in francs, planned in dollars', () {
    late String card;

    setUp(() {
      card = ledger.createAccount(
        name: 'BK card',
        type: TrackedAccountType.creditCard,
        institution: 'Bank of Kigali',
        maskedIdentifier: '1234',
        openingBalanceMinor: 0,
        creditLimitMinor: 300000,
        openedAt: DateTime.utc(2026, 1, 1),
      );
      ledger.rates.save(
        provider: 'Test',
        base: 'USD',
        effectiveAt: DateTime.utc(2026, 11, 1, 6),
        rates: {'RWF': '1450'},
      );
    });

    String plan(int amount, {String? account, String currency = 'USD'}) =>
        ledger.plans.add(
          title: 'Music',
          amountMinor: amount,
          currency: currency,
          sourceAccountId: account,
          firstDueOn: due,
        );

    void pay(String paid) {
      now = DateTime.utc(2026, 11, 25, 12);
      expect(
        // Made up, in BKCardalert's format.
        payments.receiveMessage(
          'TEST,$paid Purchase approved with **1234 at Dublin on 12:02 '
          '25.11.26.Avail Bal RWF136 757.Queries?Call +250700000000.',
        ),
        MessageResult.recorded,
      );
    }

    OccurrenceStatus status(String id) =>
        ledger.plans.occurrence(id, due).status;

    test('the exact dollars are linked, and unlink', () {
      final id = plan(2099, account: card);
      pay('USD20.99');
      expect(status(id), OccurrenceStatus.paid);
      final paid = ledger.activities(accountId: card).first.id;
      unlinkPlanned(ledger, planId: id, dueOn: due, transactionId: paid);
      expect(status(id), OccurrenceStatus.due);
      expect(linkPlannedFromTexts(ledger), 0);
    });

    test('other dollars are offered, not linked', () {
      final id = plan(2000, account: card);
      pay('USD20.99');
      expect(status(id), OccurrenceStatus.due);
      expect(ledger.plans.linkCandidates(id, due).single.availableMinor, 2099);
    });

    test('with no account, it\'s suggested', () {
      final id = plan(2099);
      pay('USD20.99');
      expect(status(id), OccurrenceStatus.due);
      expect(ledger.plans.suggestions().single.amountMinor, 2099);
    });

    test('euros aren\'t dollars', () {
      ledger.rates.save(
        provider: 'Test',
        base: 'EUR',
        effectiveAt: DateTime.utc(2026, 11, 1, 6),
        rates: {'RWF': '1600'},
      );
      final id = plan(2099, account: card);
      pay('EUR20.99');
      expect(status(id), OccurrenceStatus.due);
      expect(ledger.plans.linkCandidates(id, due), isEmpty);
    });

    test('the same number of francs is not a match', () {
      final id = plan(2099, account: card);
      pay('RWF2 099');
      expect(ledger.plans.autoMatches(), isEmpty);
      expect(status(id), OccurrenceStatus.due);
      expect(ledger.plans.linkCandidates(id, due), isEmpty);
    });

    test('planned both in dollars and in francs, the person decides', () {
      final dollars = plan(2000, account: card);
      final francs = plan(29000, account: card, currency: 'RWF');
      pay('USD20');
      expect(status(dollars), OccurrenceStatus.due);
      expect(status(francs), OccurrenceStatus.due);
    });

    test('income in dollars isn\'t a card payment', () {
      ledger.plans.add(
        title: 'Pay',
        amountMinor: 2000,
        currency: 'USD',
        direction: PlanDirection.income,
        sourceAccountId: card,
        firstDueOn: due,
      );
      pay('USD20');
      expect(ledger.plans.autoMatches(), isEmpty);
    });

    test('one recorded before is linked once it\'s repaired', () {
      final id = plan(2000, account: card);
      now = DateTime.utc(2026, 11, 25, 12);
      ledger.recordFromMessage(
        fromAccountId: card,
        amountMinor: 29000,
        feeAccountId: card,
        idempotencyKey: 'message:card-1234-2026-11-25T10:02:00.000Z-USD-2000',
        occurredAt: now,
        counterpartyName: 'Dublin',
      );
      expect(ledger.plans.linkCandidates(id, due), isEmpty);
      ledger.keepCardCurrencies();
      expect(ledger.plans.linkCandidates(id, due), hasLength(1));
      expect(linkPlannedFromTexts(ledger), 1);
      expect(status(id), OccurrenceStatus.paid);
    });
  });

  String plan({
    String title = 'Rent',
    int amount = 150000,
    DateTime? first,
    Repeat repeat = Repeat.monthly,
    String? account,
    bool noAccount = false,
    String? beneficiary,
    String? category,
    bool income = false,
  }) => ledger.plans.add(
    title: title,
    amountMinor: amount,
    firstDueOn: first ?? due,
    repeat: repeat,
    sourceAccountId: noAccount ? null : account ?? momo,
    beneficiaryId: beneficiary,
    categoryId: category,
    direction: income ? PlanDirection.income : PlanDirection.payment,
  );

  /// A transaction as message capture records it from a text.
  String text(
    int amount,
    DateTime at, {
    String? account,
    String? to,
    bool income = false,
    int fee = 100,
    String? from,
  }) {
    final id = ledger.recordFromMessage(
      fromAccountId: income ? null : account ?? momo,
      toAccountId: income ? account ?? momo : null,
      feeAccountId: account ?? momo,
      amountMinor: amount,
      feeMinor: income ? 0 : fee,
      idempotencyKey: 'message:${key++}',
      occurredAt: at,
      counterpartyName: from ?? 'Test Person',
      needsReview: true,
    );
    if (to != null) {
      database.db.execute(
        'UPDATE transactions SET beneficiary_id = ? WHERE id = ?',
        [to, id],
      );
    }
    return id;
  }

  DateTime at(int date, [int hour = 9]) => DateTime.utc(2026, 11, date, hour);

  void later(int date) => now = DateTime.utc(2026, 11, date, 12);

  Occurrence occurrence(String planId, [DateTime? on]) =>
      ledger.plans.occurrence(planId, on ?? due);

  int link() => linkPlannedFromTexts(ledger);

  /// Everything financial, to show a link posts nothing.
  List<String> books() => [
    for (final table in ['transactions', 'ledger_entries', 'ledger_accounts'])
      database.db.select('SELECT * FROM $table').rows.toString(),
  ];

  group('a payment', () {
    for (final (name, date) in [
      ('three days before', 22),
      ('on the day', 25),
      ('three days after', 28),
    ]) {
      test('$name is linked', () {
        final id = plan();
        later(28);
        final paid = text(150000, at(date));
        final before = books();
        expect(link(), 1);
        expect(books(), before, reason: 'nothing is posted');
        expect(occurrence(id).status, OccurrenceStatus.paid);
        expect(ledger.plans.settlementsBy(paid).single.amountMinor, 150000);
        expect(ledger.plans.autoLinkOf(id, due, paid), isNotNull);
        expect(link(), 0, reason: 'once');
      });
    }

    for (final (name, date) in [('four days before', 21), ('four after', 29)]) {
      test('$name isn\'t', () {
        final id = plan();
        later(29);
        text(150000, at(date));
        expect(link(), 0);
        expect(occurrence(id).settledMinor, 0);
      });
    }

    test('days are Rwanda\'s, not UTC\'s', () {
      final id = plan();
      later(29);
      // 23:30 UTC on the 21st is 01:30 on the 22nd in Rwanda.
      text(150000, DateTime.utc(2026, 11, 21, 23, 30));
      expect(link(), 1);
      expect(occurrence(id).status, OccurrenceStatus.paid);
    });

    test('is for what was planned, without its fee', () {
      final id = plan();
      later(25);
      text(150000, at(25), fee: 900);
      expect(link(), 1);
      expect(occurrence(id).settledMinor, 150000);
    });

    test('of another amount isn\'t linked', () {
      plan();
      later(25);
      text(149999, at(25));
      text(150001, at(25));
      text(149900, at(25), fee: 100);
      expect(link(), 0);
    });

    test('from another account isn\'t linked, nor with none planned', () {
      plan();
      plan(title: 'Other', amount: 70000, noAccount: true);
      later(25);
      text(150000, at(25), account: bank);
      text(70000, at(25));
      expect(link(), 0);
    });

    test('from a credit card is, when that\'s the account', () {
      final card = ledger.createAccount(
        name: 'Card',
        type: TrackedAccountType.creditCard,
        institution: 'Made up',
        openingBalanceMinor: 0,
        openedAt: DateTime.utc(2026, 1, 1),
      );
      final id = plan(account: card);
      later(25);
      text(150000, at(25), account: card);
      expect(link(), 1);
      expect(occurrence(id).status, OccurrenceStatus.paid);
    });

    test('goes to the plan\'s beneficiary, when it has one', () {
      final other = ledger.beneficiaries.add(
        name: 'Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '123456',
      );
      final id = plan(beneficiary: landlord);
      later(25);
      text(150000, at(25), to: other);
      text(150000, at(25));
      expect(link(), 0);
      text(150000, at(26), to: landlord);
      later(26);
      expect(link(), 1);
      expect(occurrence(id).status, OccurrenceStatus.paid);
    });

    test('typed in by hand isn\'t linked, but can make it unsure', () {
      plan();
      later(25);
      ledger.recordManualPayment(
        accountId: momo,
        amountMinor: 150000,
        idempotencyKey: 'hand',
        occurredAt: at(25),
      );
      expect(link(), 0);
      text(150000, at(25));
      expect(link(), 0, reason: 'either could be the one');
    });

    test('two that fit are left to the person', () {
      final id = plan();
      later(26);
      text(150000, at(25));
      text(150000, at(26));
      expect(link(), 0);
      expect(occurrence(id).settledMinor, 0);
      expect(ledger.plans.suggestions(), isNotEmpty);
    });

    test('that fits two plans is left to the person', () {
      plan();
      plan(title: 'School');
      later(25);
      text(150000, at(25));
      expect(link(), 0);
    });

    test('weekly, goes to its own week', () {
      final id = plan(
        amount: 5000,
        first: day(2026, 11, 4),
        repeat: Repeat.weekly,
      );
      later(12);
      text(5000, at(10));
      expect(link(), 1);
      expect(occurrence(id, day(2026, 11, 11)).status, OccurrenceStatus.paid);
      expect(occurrence(id, day(2026, 11, 4)).settledMinor, 0);
    });

    test('reversed, refunded, or already linked isn\'t', () {
      final id = plan();
      later(25);
      final reversed = text(150000, at(25));
      ledger.reverse(transactionId: reversed, idempotencyKey: 'r');
      expect(link(), 0);
      final part = text(150000, at(25), fee: 0);
      ledger.refund(
        transactionId: part,
        amountMinor: 1000,
        idempotencyKey: 'f',
      );
      expect(link(), 0);
      final first = text(150000, at(25));
      expect(link(), 1);
      text(150000, at(26));
      later(26);
      expect(link(), 0, reason: 'it\'s paid');
      expect(ledger.plans.settlementsOf(id, due).single.transactionId, first);
    });

    test('a plan partly paid, skipped, paused or archived is left alone', () {
      final partly = plan();
      final skipped = plan(title: 'Skipped', amount: 20000);
      final paused = plan(title: 'Paused', amount: 30000);
      final archived = plan(title: 'Archived', amount: 40000);
      ledger.plans.skip(skipped, due);
      ledger.plans.pause(paused);
      ledger.plans.archive(archived);
      later(25);
      final half = ledger.recordManualPayment(
        accountId: momo,
        amountMinor: 50000,
        idempotencyKey: 'half',
        occurredAt: at(24),
      );
      ledger.plans.settle(
        planId: partly,
        dueOn: due,
        transactionId: half,
        amountMinor: 50000,
      );
      for (final amount in [100000, 150000, 20000, 30000, 40000]) {
        text(amount, at(25));
      }
      expect(ledger.plans.autoMatches(), isEmpty);
      expect(link(), 0);
    });

    test('due before the plan was made isn\'t touched', () {
      later(26);
      final id = plan(first: day(2026, 10, 25));
      text(150000, at(25));
      expect(link(), 0);
      expect(occurrence(id).settledMinor, 0);
    });

    test('a changed amount for that date is what counts', () {
      final id = plan();
      ledger.plans.setAmount(id, due, 160000);
      later(25);
      text(150000, at(25));
      expect(link(), 0);
      text(160000, at(25));
      expect(link(), 1);
    });

    test('takes the plan\'s category, unless it has one', () {
      final plans = ledger.categories(LedgerAccountKind.expense);
      final category = plans.firstWhere((c) => c.id != 'category:food').id;
      final a = plan(title: 'A', amount: 11000, category: category);
      final b = plan(title: 'B', amount: 12000, category: category);
      later(25);
      final plain = text(11000, at(25));
      final mine = text(12000, at(25));
      ledger.changeCategory(transactionId: mine, categoryId: 'category:food');
      expect(link(), 2);
      expect(ledger.activityItem(plain).categoryId, category);
      expect(ledger.activityItem(mine).categoryId, 'category:food');

      unlinkPlanned(ledger, planId: a, dueOn: due, transactionId: plain);
      unlinkPlanned(ledger, planId: b, dueOn: due, transactionId: mine);
      expect(
        ledger.activityItem(plain).categoryId ?? uncategorizedCategoryId(false),
        uncategorizedCategoryId(false),
      );
      expect(ledger.activityItem(mine).categoryId, 'category:food');
    });
  });

  group('income', () {
    test('into the planned account is linked, three days either way', () {
      final id = plan(title: 'Salary', amount: 850000, income: true);
      later(22);
      text(850000, at(22), income: true);
      expect(link(), 1);
      expect(occurrence(id).status, OccurrenceStatus.paid);
    });

    test('of another amount or into another account isn\'t', () {
      plan(title: 'Salary', amount: 850000, income: true);
      later(25);
      text(849000, at(25), income: true);
      text(850000, at(25), income: true, account: bank);
      // The same amount going out isn't income.
      text(850000, at(25));
      expect(link(), 0);
    });

    test('money in doesn\'t settle a payment', () {
      plan();
      later(25);
      text(150000, at(25), income: true);
      expect(link(), 0);
    });
  });

  group('a loan', () {
    String loan({String? account, int installment = 50000}) {
      final id = ledger.addLoan(
        name: 'Loan',
        lender: 'Lender',
        currency: 'RWF',
        outstandingMinor: 1000000,
        rate: '12',
        interestFrom: day(2026, 10, 25),
      );
      ledger.setLoanInstallments(
        loanId: id,
        amountMinor: installment,
        firstDueOn: due,
        sourceAccountId: account,
      );
      return id;
    }

    test('installment is linked, and counts on the loan', () {
      final id = loan(account: bank);
      later(25);
      final paid = text(50000, at(24), account: bank);
      expect(link(), 1);
      final planId = ledger.loanPlan(id)!.id;
      expect(occurrence(planId).status, OccurrenceStatus.paid);
      expect(ledger.loanRepaidBy(paid), id);
      expect(ledger.loan(id).outstandingMinor, lessThan(1000000));
      expect(ledger.activityItem(paid).categoryId, loanRepaymentCategoryId);
      expect(ledger.plans.autoLinkOf(planId, due, paid)!.repaysLoan, isTrue);
    });

    test('unlinked, the loan and the category are as they were', () {
      final id = loan(account: bank);
      later(25);
      final paid = text(50000, at(24), account: bank);
      final worth = ledger.netWorth();
      link();
      final planId = ledger.loanPlan(id)!.id;
      unlinkPlanned(ledger, planId: planId, dueOn: due, transactionId: paid);
      expect(ledger.loan(id).outstandingMinor, 1000000);
      expect(ledger.loanRepaidBy(paid), isNull);
      expect(ledger.loanRepayments(id), isEmpty);
      expect(ledger.netWorth(), worth);
      expect(ledger.balanceOf(bank), 1000000 - 50000 - 100);
      expect(
        ledger.activityItem(paid).categoryId ?? uncategorizedCategoryId(false),
        uncategorizedCategoryId(false),
      );
      expect(occurrence(planId).settledMinor, 0);
      expect(link(), 0);
    });

    test('from another account isn\'t', () {
      loan(account: bank);
      later(25);
      text(50000, at(25));
      expect(link(), 0);
    });

    test('with no account, only what its text named is, and it stays on the '
        'loan when unlinked', () {
      final id = loan();
      later(25);
      text(50000, at(24));
      expect(link(), 0);
      final named = text(50000, at(25));
      ledger.linkLoanRepayment(loanId: id, transactionId: named);
      expect(link(), 1);
      final planId = ledger.loanPlan(id)!.id;
      expect(ledger.plans.autoLinkOf(planId, due, named)!.repaysLoan, isFalse);
      unlinkPlanned(ledger, planId: planId, dueOn: due, transactionId: named);
      expect(ledger.loanRepaidBy(named), id);
    });

    test('repayment isn\'t another plan\'s payment', () {
      final id = loan(account: bank);
      plan(title: 'Other', amount: 60000, account: bank);
      later(25);
      final other = text(60000, at(25), account: bank);
      ledger.linkLoanRepayment(loanId: id, transactionId: other);
      expect(link(), 0);
    });

    test('money received from a lender isn\'t planned income', () {
      final id = plan(title: 'Salary', amount: 200000, income: true);
      later(25);
      // As recorded from an M-Money text, whose sender tunga knows.
      payments.receiveMessage(
        'You have received 200000 RWF from Test Loan (*********915) at '
        '2026-11-25 10:00:00. Message from sender: Loan. Balance:42210 RWF. '
        'FT Id: 30000000077.',
      );
      expect(ledger.loanPayouts(), hasLength(1));
      expect(occurrence(id).settledMinor, 0);
      expect(link(), 0);
    });
  });

  group('unlinked', () {
    test('it isn\'t linked or suggested there again', () {
      final id = plan();
      later(25);
      final paid = text(150000, at(25));
      link();
      unlinkPlanned(ledger, planId: id, dueOn: due, transactionId: paid);
      expect(occurrence(id).status.isOpen, isTrue);
      expect(ledger.plans.autoLinkOf(id, due, paid), isNull);
      expect(link(), 0);
      expect(ledger.plans.suggestions(), isEmpty);
      // Another payment still can be.
      final right = text(150000, at(25, 10));
      expect(link(), 1);
      expect(ledger.plans.settlementsBy(right), hasLength(1));
      // And the person can still choose it by hand.
      expect(
        ledger.plans.linkCandidates(id, due).map((c) => c.transactionId),
        contains(paid),
      );
    });

    test('a suggestion turned down isn\'t linked either', () {
      plan();
      later(25);
      text(150000, at(25));
      ledger.plans.dismissSuggestion(ledger.plans.suggestions().single);
      expect(link(), 0);
    });
  });

  test('"not mine" opens it again, for the right payment', () {
    final id = plan();
    later(25);
    final paid = text(150000, at(25));
    link();
    ledger.rejectFromMessage(paid);
    expect(occurrence(id).status.isOpen, isTrue);
    text(150000, at(25, 11));
    expect(link(), 1);
    expect(occurrence(id).status, OccurrenceStatus.paid);
  });

  test('turned off, nothing is linked; it starts on', () {
    expect(ledger.plans.linksAutomatically, isTrue);
    plan();
    later(25);
    text(150000, at(25));
    ledger.plans.setLinksAutomatically(false);
    expect(link(), 0);
    expect(ledger.plans.suggestions(), hasLength(1));
    ledger.plans.setLinksAutomatically(true);
    expect(link(), 1);
  });

  test('if part of it fails, none of it stays', () {
    final id = plan();
    later(25);
    final paid = text(150000, at(25));
    database.db.execute('''
      CREATE TEMP TRIGGER fails BEFORE INSERT ON planned_auto_links
      BEGIN SELECT RAISE(ABORT, 'no'); END
    ''');
    expect(link, throwsA(anything));
    expect(occurrence(id).settledMinor, 0);
    expect(ledger.plans.settlementsBy(paid), isEmpty);
  });

  group('as texts arrive', () {
    test('a payment is linked to its plan, and screens are told after', () {
      final id = plan(amount: 5000, beneficiary: landlord);
      later(25);
      OccurrenceStatus? told;
      payments.settledByMessage.addListener(() => told = occurrence(id).status);
      payments.receiveMessage(sent(5000, '2026-11-24 10:00:00'));
      expect(occurrence(id).status, OccurrenceStatus.paid);
      expect(told, OccurrenceStatus.paid);
    });

    test('income is', () {
      final id = plan(title: 'Salary', amount: 90000, income: true);
      later(25);
      payments.receiveMessage(received(90000, '2026-11-25 08:00:00'));
      expect(occurrence(id).status, OccurrenceStatus.paid);
    });

    test('a loan\'s text settles its installment', () {
      final id = ledger.addLoan(
        name: 'MoMo loan',
        lender: 'Test Lender',
        currency: 'RWF',
        outstandingMinor: 40000,
        repaidFromProvider: 'MTN MoMo',
      );
      ledger.setLoanInstallments(
        loanId: id,
        amountMinor: 7250,
        firstDueOn: due,
      );
      later(26);
      payments.receiveMessage(loanUsed('2026-11-26 18:50:51'));
      expect(occurrence(ledger.loanPlan(id)!.id).status, OccurrenceStatus.paid);
    });

    test('the same text twice links once', () {
      final id = plan(amount: 5000);
      later(25);
      for (var i = 0; i < 2; i++) {
        payments.receiveMessage(sent(5000, '2026-11-24 10:00:00'));
      }
      expect(ledger.plans.settlementsOf(id, due), hasLength(1));
    });

    test('an import links once, at its end, when it\'s sure', () async {
      final once = plan(amount: 5000);
      final twice = plan(title: 'Two', amount: 6000);
      later(26);
      await payments.holdingNews(() async {
        payments.receiveMessage(sent(5000, '2026-11-24 10:00:00'));
        payments.receiveMessage(
          sent(6000, '2026-11-24 11:00:00', balance: '40000'),
        );
        // Not yet: another text could still make it unsure.
        expect(occurrence(once).settledMinor, 0);
        payments.receiveMessage(
          sent(6000, '2026-11-25 12:00:00', balance: '30000'),
        );
      });
      expect(occurrence(once).status, OccurrenceStatus.paid);
      expect(occurrence(twice).settledMinor, 0);
    });

    test('off, the text is still recorded', () {
      ledger.plans.setLinksAutomatically(false);
      final id = plan(amount: 5000);
      later(25);
      expect(
        payments.receiveMessage(sent(5000, '2026-11-24 10:00:00')),
        MessageResult.recorded,
      );
      expect(occurrence(id).settledMinor, 0);
    });
  });

  group('on screen', () {
    Future<void> pump(WidgetTester tester, Widget home) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildTungaTheme(), home: home),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a linked payment says so, and can be unlinked', (
      tester,
    ) async {
      final id = plan();
      later(25);
      text(150000, at(25));
      link();
      await pump(tester, PlannedPaymentsScreen(ledger: ledger, now: () => now));
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rent').last);
      await tester.pumpAndSettle();
      expect(find.text('Paid · To confirm'), findsOneWidget);
      await tester.tap(find.text('Paid · To confirm'));
      await tester.pumpAndSettle();
      expect(find.text('Linked automatically · To confirm'), findsOneWidget);
      await tester.tap(find.text('Unlink'));
      await tester.pumpAndSettle();
      expect(occurrence(id).status.isOpen, isTrue);
      expect(find.text('Paid · To confirm'), findsNothing);

      // Confirmed as theirs, it's simply paid.
      ledger.confirmFromMessage(text(150000, at(26)));
      later(26);
      expect(link(), 1);
      expect(ledger.plans.settledToConfirm(id), isEmpty);
    });

    testWidgets('it\'s turned off in Profile', (tester) async {
      await pump(
        tester,
        ProfileScreen(
          appLock: unlockedAppLock(),
          appTheme: AppTheme(store: FakeAppThemeStore()),
          messages: FakeMessageSource(),
          profileStore: FakeProfileStore(),
          plans: ledger.plans,
        ),
      );
      final row = find.widgetWithText(SwitchListTile, 'Link planned payments');
      expect(tester.widget<SwitchListTile>(row).value, isTrue);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(row).value, isFalse);
      expect(ledger.plans.linksAutomatically, isFalse);
    });

    testWidgets('a loan\'s installments can say what account pays', (
      tester,
    ) async {
      final id = ledger.addLoan(
        name: 'Loan',
        lender: 'Lender',
        currency: 'RWF',
        outstandingMinor: 1000000,
        installmentMinor: 50000,
      );
      await pump(
        tester,
        InstallmentFormScreen(
          ledger: ledger,
          loan: ledger.loan(id),
          now: () => now,
        ),
      );
      await tester.tap(find.text('Choose when paying'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Bank'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save installments'));
      await tester.pumpAndSettle();
      expect(ledger.loanPlan(id)!.sourceAccountId, bank);
    });

    testWidgets('the phone\'s reminder goes once it\'s linked', (tester) async {
      final id = plan(amount: 5000);
      ledger.plans.setReminder(id, RemindBefore.onTheDay);
      now = DateTime.utc(2026, 11, 23, 10);
      final reminders = _Reminders();
      await pump(
        tester,
        AppShell(
          ledger: ledger,
          payments: payments,
          appLock: unlockedAppLock(),
          appTheme: AppTheme(store: FakeAppThemeStore()),
          privacyStore: FakePrivacyStore(),
          phoneReminders: reminders,
        ),
      );
      final key = '$id|${dayKey(due)}';
      expect(reminders.synced.last.map((r) => r.key), contains(key));
      payments.receiveMessage(sent(5000, '2026-11-23 10:00:00'));
      await tester.pumpAndSettle();
      expect(reminders.synced.last.map((r) => r.key), isNot(contains(key)));
    });
  });
}
