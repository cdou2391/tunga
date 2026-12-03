import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_form_screen.dart';
import 'package:tunga/discovery/suggestions.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/planned/plan_form_screen.dart';
import 'package:tunga/planned/planned_payments_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/transaction_detail_screen.dart';

import '../support/test_database.dart';

/// Suggestions where they apply: on a transaction, and where plans are made.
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

  /// Sends Test Jess money three times; returns the latest payment.
  String payJessThrice() {
    late String latest;
    for (var i = 3; i >= 1; i--) {
      latest = ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 5000,
        idempotencyKey: 'message:jess:$i',
        occurredAt: now.subtract(Duration(days: i * 5)),
        counterpartyName: 'Test Jess',
        counterpartyIdentifier: '0788123456',
      );
    }
    return latest;
  }

  /// Pays Test Internet on the 5th of the four whole months before November;
  /// returns the last payment.
  String payInternetMonthly() {
    late String last;
    for (final month in [7, 8, 9, 10]) {
      last = ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 35000,
        idempotencyKey: 'message:internet:$month',
        occurredAt: DateTime.utc(2026, month, 5, 9),
        counterpartyName: 'Test Internet',
      );
    }
    return last;
  }

  Suggestion? onTransaction(String id) =>
      suggestionFor(ledger, ledger.activityItem(id), now: now, currency: 'RWF');

  group('on a transaction', () {
    test('saving who a payment went to, past Home\'s daily limit', () {
      payInternetMonthly();
      final jess = payJessThrice();
      // Home shows the internet bill, so nothing new there today.
      expect(
        homeSuggestion(ledger, now: now, currency: 'RWF')?.name,
        'Test Internet',
      );

      final suggestion = onTransaction(jess)!;
      expect(suggestion.kind, SuggestionKind.saveRecipient);
      expect(suggestion.key, 'save:250788123456');
    });

    test('planning the regular payment it is part of', () {
      final internet = payInternetMonthly();
      expect(onTransaction(internet)?.key, 'plan:name:Test Internet');
    });

    test('planning the regular income it is part of', () {
      late String salary;
      for (final month in [7, 8, 9, 10]) {
        salary = ledger.recordFromMessage(
          toAccountId: wallet,
          feeAccountId: wallet,
          amountMinor: 500000,
          idempotencyKey: 'message:salary:$month',
          occurredAt: DateTime.utc(2026, month, 25, 9),
          counterpartyName: 'Test Employer',
        );
      }
      expect(onTransaction(salary)?.key, 'income:name:Test Employer');
    });

    test('not once turned down, put off, or with suggestions off', () {
      final jess = payJessThrice();
      ledger.discovery.snooze('save:250788123456');
      expect(onTransaction(jess), isNull);
      now = now.add(const Duration(days: 8));
      expect(onTransaction(jess), isNotNull);

      ledger.discovery.setOn(false);
      expect(onTransaction(jess), isNull);
      ledger.discovery.setOn(true);

      ledger.discovery.dismiss('save:250788123456');
      expect(onTransaction(jess), isNull);
    });

    test('nothing for a payment with nothing regular about it', () {
      final once = ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 5000,
        idempotencyKey: 'message:once',
        occurredAt: now.subtract(const Duration(days: 1)),
        counterpartyName: 'Test Shop',
        counterpartyIdentifier: '0788999000',
      );
      expect(onTransaction(once), isNull);
    });
  });

  group('whatever the records came from', () {
    test('payments typed in count like ones read from texts', () {
      for (var i = 1; i <= 3; i++) {
        ledger.recordManualPayment(
          accountId: wallet,
          amountMinor: 5000,
          idempotencyKey: 'manual:jess:$i',
          occurredAt: now.subtract(Duration(days: i * 5)),
          counterpartyName: 'Test Jess',
          counterpartyIdentifier: '0788 123 456',
        );
      }
      expect(
        findSuggestions(ledger, now: now, currency: 'RWF').single.key,
        'save:250788123456',
      );
    });

    test('reading the same texts again changes nothing', () {
      payJessThrice();
      final before = findSuggestions(ledger, now: now, currency: 'RWF');
      payJessThrice();
      final after = findSuggestions(ledger, now: now, currency: 'RWF');
      expect(
        [for (final s in after) (s.key, s.times)],
        [for (final s in before) (s.key, s.times)],
      );
      expect(after.single.times, 3);
    });
  });

  test('where plans are made, only plans are suggested', () {
    payJessThrice();
    expect(planSuggestion(ledger, now: now, currency: 'RWF'), isNull);
    payInternetMonthly();
    expect(
      planSuggestion(ledger, now: now, currency: 'RWF')?.key,
      'plan:name:Test Internet',
    );
  });

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTungaTheme(), home: screen),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a payment\'s details offer saving who it went to', (
    tester,
  ) async {
    final jess = payJessThrice();
    await pump(
      tester,
      TransactionDetailScreen(
        ledger: ledger,
        transactionId: jess,
        now: () => now,
      ),
    );

    final act = find.text('Save recipient');
    await tester.ensureVisible(act);
    await tester.pumpAndSettle();
    await tester.tap(act);
    await tester.pumpAndSettle();
    expect(find.byType(BeneficiaryFormScreen), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Test Jess'), findsOneWidget);
  });

  testWidgets('a payment\'s details can put the suggestion off', (
    tester,
  ) async {
    final jess = payJessThrice();
    await pump(
      tester,
      TransactionDetailScreen(
        ledger: ledger,
        transactionId: jess,
        now: () => now,
      ),
    );

    final hide = find.byTooltip('Hide suggestion');
    await tester.ensureVisible(hide);
    await tester.pumpAndSettle();
    await tester.tap(hide);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Don\'t suggest this'));
    await tester.pumpAndSettle();
    expect(find.text('Save recipient'), findsNothing);
    expect(ledger.discovery.isOpen('save:250788123456'), isFalse);
  });

  testWidgets('with no plans, Planned explains itself and offers one spotted', (
    tester,
  ) async {
    payInternetMonthly();
    await pump(tester, PlannedPaymentsScreen(ledger: ledger, now: () => now));

    expect(find.text('Stay ahead of bills'), findsOneWidget);
    await tester.tap(find.text('Plan this payment'));
    await tester.pumpAndSettle();
    expect(find.byType(PlanFormScreen), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Test Internet'), findsOneWidget);
  });
}
