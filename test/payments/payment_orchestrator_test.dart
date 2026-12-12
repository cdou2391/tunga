import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/insights/money_figures.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

/// Behaves like USSD: it starts, and can't say how the payment ended.
class FakeHandoffRail extends PaymentRail {
  FakeHandoffRail({this.result = const SendResult(SendOutcome.started)});

  SendResult result;
  Object? error;
  Completer<void>? gate;
  int sent = 0;
  RailMessage? message;

  @override
  String get id => 'fake-handoff';

  @override
  RailEligibility check(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) => provider == 'MTN MoMo'
      ? const RailEligibility.yes()
      : const RailEligibility.no('Only MTN MoMo.');

  @override
  Future<SendResult> send(
    PaymentIntent intent, {
    required int attemptNumber,
  }) async {
    sent++;
    await gate?.future;
    final failure = error;
    if (failure != null) throw failure;
    return result;
  }

  @override
  RailMessage? readMessage(String text) =>
      text.startsWith('MTN') ? message : null;
}

/// Behaves like a provider's API: it takes the payment, gives a reference, and
/// reports the outcome later. It exists only to prove that a rail like this
/// fits without changing the orchestrator.
class FakeApiRail extends PaymentRail {
  FakeApiRail({this.onlyProvider = 'BK'});

  final String onlyProvider;
  SendResult result = const SendResult(
    SendOutcome.accepted,
    providerReference: 'API-1',
    details: '{"channel":"api"}',
  );
  ProviderUpdate? update = const ProviderUpdate(ProviderState.pending);
  Object? statusError;
  final List<int> attempts = [];

  @override
  String get id => 'fake-api';

  @override
  bool get canCheckStatus => true;

  @override
  RailEligibility check(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) => provider == onlyProvider
      ? const RailEligibility.yes()
      : const RailEligibility.no('Not this provider.');

  @override
  Future<SendResult> send(
    PaymentIntent intent, {
    required int attemptNumber,
  }) async {
    attempts.add(attemptNumber);
    return result;
  }

  @override
  Future<ProviderUpdate?> checkStatus(
    PaymentIntent intent, {
    String? providerReference,
  }) async {
    final failure = statusError;
    if (failure != null) throw failure;
    return update;
  }
}

void main() {
  final now = DateTime.utc(2026, 11, 5, 12);
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late FakeHandoffRail handoff;
  late FakeApiRail api;
  late PaymentOrchestrator payments;
  var keyCount = 0;

  Database db() => database.db;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(db(), now: () => now);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
    );
    handoff = FakeHandoffRail();
    api = FakeApiRail();
    payments = PaymentOrchestrator(
      db(),
      ledger,
      RailRegistry([handoff, api]),
      now: () => now,
    );
  });

  tearDown(() => database.dispose());

  PaymentRequest request({
    String? source,
    int amount = 5000,
    int? fee,
    String? categoryId,
    String? destinationAccountId,
  }) => PaymentRequest(
    sourceAccountId: source ?? wallet,
    destinationKind: DestinationKind.phone,
    destinationIdentifier: '250788123456',
    recipientName: 'Annette',
    amountMinor: amount,
    knownFeeMinor: fee,
    categoryId: categoryId,
    destinationAccountId: destinationAccountId,
  );

  PaymentIntent create({PaymentRequest? from, String? key}) =>
      payments.create(from ?? request(), clientKey: key ?? 'key-${keyCount++}');

  /// An account that only the API-style rail can pay from.
  String bankAccount() => ledger.createAccount(
    name: 'BK',
    type: TrackedAccountType.mobileWallet,
    institution: 'BK',
    fundingProvider: 'BK',
    openingBalanceMinor: 100000,
  );

  List<String> history(String id) => [
    for (final row in db().select(
      'SELECT to_status FROM payment_status_events WHERE intent_id = ? '
      'ORDER BY rowid',
      [id],
    ))
      row['to_status'] as String,
  ];

  int transactionsFor(String id) => db().select(
    'SELECT 1 FROM transactions WHERE payment_intent_id = ?',
    [id],
  ).length;

  PostedTransaction posted(String id) => ledger.transaction(
    db().select('SELECT id FROM transactions WHERE payment_intent_id = ?', [
          id,
        ]).single['id']
        as String,
  );

  group('creating', () {
    test('new payments reject archived or wrong-kind categories', () {
      ledger.archiveCategory('category:food');
      for (final id in ['category:food', 'category:salary', 'missing']) {
        expect(
          () => payments.preview(request(categoryId: id)),
          throwsA(isA<PaymentException>()),
        );
        expect(
          () => create(from: request(categoryId: id)),
          throwsA(isA<PaymentException>()),
        );
      }
      expect(db().select('SELECT * FROM payment_intents'), isEmpty);
    });
    test('saves a payment with a reference, and posts nothing', () {
      final intent = create();

      expect(intent.status, PaymentStatus.initiationRequested);
      expect(intent.reference, matches(RegExp(r'^RNG-[A-HJ-NP-Z2-9]{8}$')));
      expect(intent.provider, 'MTN MoMo');
      expect(intent.currency, 'RWF');
      expect(handoff.sent, 0);
      expect(ledger.balanceOf(wallet), 100000);
      expect(history(intent.id), ['INITIATION_REQUESTED']);
    });

    test('a repeated tap finds the same payment', () {
      final first = create(key: 'same');
      final second = create(key: 'same');

      expect(second.id, first.id);
      expect(second.reference, first.reference);
      expect(db().select('SELECT 1 FROM payment_intents'), hasLength(1));
    });

    test('rejects an amount of zero', () {
      expect(
        () => create(from: request(amount: 0)),
        throwsA(
          isA<PaymentException>().having(
            (error) => error.code,
            'code',
            PaymentErrorCode.invalidAmount,
          ),
        ),
      );
    });

    test('rejects an account that can\'t pay', () {
      final cash = ledger.createAccount(
        name: 'Cash',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100,
      );

      expect(
        () => create(from: request(source: cash)),
        throwsA(
          isA<PaymentException>().having(
            (error) => error.code,
            'code',
            PaymentErrorCode.sourceNotEligible,
          ),
        ),
      );
    });

    test('rejects paying an account from itself', () {
      expect(
        () => create(from: request(destinationAccountId: wallet)),
        throwsA(
          isA<PaymentException>().having(
            (error) => error.code,
            'code',
            PaymentErrorCode.sameAccount,
          ),
        ),
      );
    });

    test('rejects a payment no rail can make, and says why', () {
      final other = ledger.createAccount(
        name: 'Other',
        type: TrackedAccountType.mobileWallet,
        institution: 'Other',
        fundingProvider: 'Other',
        openingBalanceMinor: 100,
      );

      expect(
        () => create(from: request(source: other)),
        throwsA(
          isA<PaymentException>()
              .having(
                (error) => error.code,
                'code',
                PaymentErrorCode.noEligibleRail,
              )
              .having((error) => error.message, 'message', 'Only MTN MoMo.'),
        ),
      );
      expect(db().select('SELECT 1 FROM payment_intents'), isEmpty);
    });
  });

  group('sending through a USSD-style rail', () {
    test('starting never posts, and returning waits for a result', () async {
      final intent = create();

      final sent = await payments.send(intent.id);
      expect(sent.status, PaymentStatus.submitted);
      expect(ledger.balanceOf(wallet), 100000);

      final back = payments.returnedFromRail(intent.id);
      expect(back.status, PaymentStatus.awaitingConfirmation);
      expect(ledger.balanceOf(wallet), 100000);
      expect(payments.waiting().single.id, intent.id);
    });

    test('a repeated tap while sending dials only once', () async {
      handoff.gate = Completer();
      final intent = create();

      final first = payments.send(intent.id);
      final second = await payments.send(intent.id);
      expect(second.status, PaymentStatus.initiationRequested);

      handoff.gate!.complete();
      await first;
      await payments.send(intent.id);

      expect(handoff.sent, 1);
      expect(db().select('SELECT 1 FROM payment_attempts'), hasLength(1));
    });

    test('a certain failure posts nothing', () async {
      handoff.result = const SendResult(SendOutcome.failed);
      final intent = create();

      final sent = await payments.send(intent.id);

      expect(sent.status, PaymentStatus.failed);
      expect(ledger.balanceOf(wallet), 100000);
    });

    test('a rail that throws is unknown, not failed', () async {
      handoff.error = StateError('lost');
      final intent = create();

      final sent = await payments.send(intent.id);

      expect(sent.status, PaymentStatus.awaitingConfirmation);
      expect(
        db().select('SELECT outcome FROM payment_attempts').single['outcome'],
        'UNKNOWN',
      );
      expect(ledger.balanceOf(wallet), 100000);
    });

    test('the person\'s report posts once, labelled as their report', () async {
      final intent = create(from: request(fee: 250));
      await payments.send(intent.id);
      payments.returnedFromRail(intent.id);

      final reported = payments.reportCompleted(intent.id);

      expect(reported.status, PaymentStatus.userReportedCompleted);
      expect(ledger.balanceOf(wallet), 100000 - 5250);
      final transaction = posted(intent.id);
      expect(transaction.reference, intent.reference);
      expect(transaction.origin, TransactionOrigin.initiated);
      expect(transaction.evidence, TransactionEvidence.userReported);
      expect(transaction.counterpartyName, 'Annette');
      expect(transaction.counterpartyIdentifier, '250788123456');
      expect(ledger.integrityProblems(), isEmpty);

      expect(
        () => payments.reportCompleted(intent.id),
        throwsA(isA<PaymentException>()),
      );
      expect(transactionsFor(intent.id), 1);
      expect(ledger.balanceOf(wallet), 100000 - 5250);
    });

    test('the person\'s failure or cancellation posts nothing', () async {
      final failed = create();
      await payments.send(failed.id);
      expect(payments.reportFailed(failed.id).status, PaymentStatus.failed);

      final cancelled = create();
      await payments.send(cancelled.id);
      expect(
        payments.reportCancelled(cancelled.id).status,
        PaymentStatus.cancelled,
      );

      expect(ledger.balanceOf(wallet), 100000);
    });

    test(
      'a wrong answer can be corrected, once, keeping the history',
      () async {
        for (final report in [
          payments.reportFailed,
          payments.reportCancelled,
        ]) {
          final before = ledger.balanceOf(wallet);
          final intent = create();
          await payments.send(intent.id);
          report(intent.id);
          expect(payments.didNotGo().map((p) => p.id), contains(intent.id));

          final corrected = payments.reportCompleted(intent.id);

          expect(corrected.status, PaymentStatus.userReportedCompleted);
          expect(ledger.balanceOf(wallet), before - 5000);
          expect(transactionsFor(intent.id), 1);
          expect(posted(intent.id).evidence, TransactionEvidence.userReported);
          expect(
            payments.didNotGo().map((p) => p.id),
            isNot(contains(intent.id)),
          );
          expect(history(intent.id).last, 'USER_REPORTED_COMPLETED');
          expect(
            history(intent.id),
            anyOf(contains('FAILED'), contains('CANCELLED')),
          );
        }
        expect(ledger.integrityProblems(), isEmpty);
      },
    );

    test('a payment that never started can\'t be reported as paid', () async {
      handoff.result = const SendResult(SendOutcome.failed);
      final intent = create();
      await payments.send(intent.id);

      expect(
        () => payments.reportCompleted(intent.id),
        throwsA(
          isA<PaymentException>().having(
            (error) => error.code,
            'code',
            PaymentErrorCode.invalidChange,
          ),
        ),
      );
      expect(ledger.balanceOf(wallet), 100000);
      expect(transactionsFor(intent.id), 0);
    });

    test('paying your own account posts a transfer, not spending', () async {
      final savings = ledger.createAccount(
        name: 'Savings',
        type: TrackedAccountType.savings,
        openingBalanceMinor: 0,
      );
      final intent = create(from: request(destinationAccountId: savings));
      await payments.send(intent.id);

      payments.reportCompleted(intent.id);

      expect(posted(intent.id).type, TransactionType.transfer);
      expect(ledger.balanceOf(savings), 5000);
      expect(ledger.balanceOf(wallet), 95000);
    });

    test('still posts if the source was archived meanwhile', () async {
      final intent = create();
      await payments.send(intent.id);
      db().execute(
        'UPDATE tracked_accounts SET archived_at = ? '
        'WHERE ledger_account_id = ?',
        ['2026-11-05T00:00:00.000Z', wallet],
      );

      payments.reportCompleted(intent.id);

      expect(transactionsFor(intent.id), 1);
    });

    for (final byMessage in [false, true]) {
      test(
        'saved payment keeps archived category, byMessage=$byMessage',
        () async {
          final intent = create(from: request(categoryId: 'category:food'));
          await payments.send(intent.id);
          ledger.updateCategory(
            categoryId: 'category:food',
            name: 'Meals',
            iconKey: 'food',
          );
          ledger.archiveCategory('category:food');
          if (byMessage) {
            handoff.message = RailMessage(
              state: ProviderState.completed,
              amountMinor: 5000,
              destinationIdentifier: '250788123456',
              occurredAt: now,
              providerReference: 'archived-category',
            );
            expect(payments.receiveMessage('MTN paid'), MessageResult.applied);
            expect(
              payments.receiveMessage('MTN paid'),
              MessageResult.duplicate,
            );
          } else {
            payments.reportCompleted(intent.id);
          }
          final item = ledger.activityItem(posted(intent.id).id);
          expect(item.categoryId, 'category:food');
          expect(item.categoryName, 'Meals');
          expect(ledger.balanceOf(wallet), 95000);
          expect(transactionsFor(intent.id), 1);
        },
      );
    }

    for (final byMessage in [false, true]) {
      test(
        'posts to an archived destination ${byMessage ? 'by message' : 'by user report'}',
        () async {
          final savings = ledger.createAccount(
            name: 'Savings',
            type: TrackedAccountType.savings,
            openingBalanceMinor: 0,
          );
          final intent = create(from: request(destinationAccountId: savings));
          await payments.send(intent.id);
          ledger.archiveAccount(savings);

          if (byMessage) {
            handoff.message = RailMessage(
              state: ProviderState.completed,
              amountMinor: 5000,
              destinationIdentifier: '250788123456',
              occurredAt: now,
              providerReference: 'archived-destination',
            );
            expect(payments.receiveMessage('MTN paid'), MessageResult.applied);
          } else {
            payments.reportCompleted(intent.id);
          }

          expect(posted(intent.id).type, TransactionType.transfer);
          expect(ledger.balanceOf(wallet), 95000);
          expect(ledger.balanceOf(savings), 5000);
          expect(ledger.account(savings).isArchived, isTrue);
          expect(ledger.accounts().map((a) => a.id), isNot(contains(savings)));
          expect(
            () => ledger.recordIncome(
              accountId: savings,
              amountMinor: 100,
              idempotencyKey: 'new-income',
            ),
            throwsA(isA<LedgerException>()),
          );
          expect(ledger.integrityProblems(), isEmpty);
          ledger.unarchiveAccount(savings);
          expect(ledger.balanceOf(savings), 5000);
        },
      );
    }

    test('reversing keeps the payment and adds a linked reversal', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);

      final reversed = payments.reverse(intent.id);

      expect(reversed.status, PaymentStatus.reversed);
      expect(ledger.balanceOf(wallet), 100000);
      expect(transactionsFor(intent.id), 1);
      expect(ledger.correctionsOf(posted(intent.id).id), hasLength(1));
    });

    test('reversing all of it from the receipt reverses the payment', () async {
      final intent = create(from: request(fee: 100));
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);

      ledger.reverse(
        transactionId: posted(intent.id).id,
        idempotencyKey: 'receipt',
      );

      expect(payments.get(intent.id).status, PaymentStatus.reversed);
      expect(history(intent.id).last, 'REVERSED');
      expect(ledger.balanceOf(wallet), 100000);
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('a partial reversal only changes the status at the end', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);
      final transaction = posted(intent.id).id;

      ledger.reverse(
        transactionId: transaction,
        amountMinor: 2000,
        idempotencyKey: 'part',
      );
      expect(
        payments.get(intent.id).status,
        PaymentStatus.userReportedCompleted,
      );

      ledger.reverse(transactionId: transaction, idempotencyKey: 'rest');
      expect(payments.get(intent.id).status, PaymentStatus.reversed);
    });

    test('a refund leaves the payment as it was', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);

      ledger.refund(
        transactionId: posted(intent.id).id,
        idempotencyKey: 'refund',
      );

      expect(
        payments.get(intent.id).status,
        PaymentStatus.userReportedCompleted,
      );
    });

    test(
      'a failure reported after a partial reversal reverses the rest',
      () async {
        final intent = create();
        await payments.send(intent.id);
        payments.reportCompleted(intent.id);
        ledger.reverse(
          transactionId: posted(intent.id).id,
          amountMinor: 2000,
          idempotencyKey: 'part',
        );

        payments.applyProviderUpdate(
          intent.id,
          const ProviderUpdate(ProviderState.failed),
        );

        expect(payments.get(intent.id).status, PaymentStatus.reversed);
        expect(ledger.balanceOf(wallet), 100000);
        // One move to REVERSED, not one from each side.
        expect(history(intent.id).where((s) => s == 'REVERSED'), hasLength(1));
      },
    );

    test('nothing else is left to overrule once it\'s reversed', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);
      ledger.reverse(
        transactionId: posted(intent.id).id,
        idempotencyKey: 'receipt',
      );

      expect(
        () => payments.reportCompleted(intent.id),
        throwsA(isA<PaymentException>()),
      );
      expect(ledger.balanceOf(wallet), 100000);
    });
  });

  group('retrying', () {
    test('after a certain failure needs no check', () async {
      handoff.result = const SendResult(SendOutcome.failed);
      final intent = create();
      await payments.send(intent.id);

      handoff.result = const SendResult(SendOutcome.started);
      final retried = await payments.retry(intent.id, personChecked: false);

      expect(retried.status, PaymentStatus.submitted);
      expect(retried.reference, intent.reference);
      expect(
        db()
            .select(
              'SELECT attempt_number FROM payment_attempts '
              'ORDER BY attempt_number',
            )
            .map((row) => row['attempt_number']),
        [1, 2],
      );
    });

    test('after an unknown result needs the person to check first', () async {
      handoff.result = const SendResult(SendOutcome.unknown);
      final intent = create();
      await payments.send(intent.id);

      await expectLater(
        payments.retry(intent.id, personChecked: false),
        throwsA(
          isA<PaymentException>().having(
            (error) => error.code,
            'code',
            PaymentErrorCode.retryNeedsCheck,
          ),
        ),
      );
      expect(handoff.sent, 1);

      handoff.result = const SendResult(SendOutcome.started);
      await payments.retry(intent.id, personChecked: true);
      expect(handoff.sent, 2);
    });

    test('a posted payment can\'t be retried', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);

      await expectLater(
        payments.retry(intent.id, personChecked: true),
        throwsA(isA<PaymentException>()),
      );
      expect(handoff.sent, 1);
    });
  });

  group('recovering after the app stopped', () {
    test('an attempt that never finished is unknown, not failed', () {
      final intent = create();
      db().execute(
        'INSERT INTO payment_attempts (id, intent_id, attempt_number, rail, '
        "started_at) VALUES ('a', ?, 1, 'fake-handoff', '2026-11-05T12:00:00.000Z')",
        [intent.id],
      );

      final waiting = payments.recover();

      expect(waiting.single.status, PaymentStatus.awaitingConfirmation);
      expect(
        db().select('SELECT outcome FROM payment_attempts').single['outcome'],
        'UNKNOWN',
      );
      expect(ledger.balanceOf(wallet), 100000);
    });

    test('a payment that never started can still be sent', () async {
      final intent = create();

      payments.recover();
      expect(payments.get(intent.id).status, PaymentStatus.initiationRequested);

      await payments.send(intent.id);
      expect(handoff.sent, 1);
    });

    test('a started USSD payment waits for a result', () async {
      final intent = create();
      await payments.send(intent.id);

      payments.recover();

      expect(
        payments.get(intent.id).status,
        PaymentStatus.awaitingConfirmation,
      );
    });

    test('a started API payment can still ask the provider', () async {
      final intent = create(from: request(source: bankAccount()));
      await payments.send(intent.id);

      payments.recover();

      expect(payments.get(intent.id).status, PaymentStatus.submitted);
    });
  });

  group('sending through an API-style rail', () {
    late String bank;
    late PaymentIntent intent;

    setUp(() {
      bank = bankAccount();
      intent = create(from: request(source: bank));
    });

    test('the same orchestrator chooses it and keeps its reference', () async {
      final sent = await payments.send(intent.id);

      expect(sent.status, PaymentStatus.submitted);
      final attempt = db().select('SELECT * FROM payment_attempts').single;
      expect(attempt['rail'], 'fake-api');
      expect(attempt['outcome'], 'ACCEPTED');
      expect(attempt['provider_reference'], 'API-1');
      expect(attempt['details'], '{"channel":"api"}');
      expect(handoff.sent, 0);
      expect(ledger.balanceOf(bank), 100000);
    });

    test('pending posts nothing, and completing posts once', () async {
      await payments.send(intent.id);

      expect(
        (await payments.refresh(intent.id)).status,
        PaymentStatus.submitted,
      );
      expect(ledger.balanceOf(bank), 100000);

      api.update = ProviderUpdate(
        ProviderState.completed,
        providerReference: 'API-1',
        occurredAt: DateTime.utc(2026, 11, 5, 10),
      );
      final done = await payments.refresh(intent.id);
      await payments.refresh(intent.id);

      expect(done.status, PaymentStatus.completed);
      expect(ledger.balanceOf(bank), 95000);
      expect(transactionsFor(intent.id), 1);
      expect(posted(intent.id).evidence, TransactionEvidence.providerConfirmed);
      expect(posted(intent.id).occurredAt, DateTime.utc(2026, 11, 5, 10));
    });

    test('shows the provider reference with the tunga reference', () async {
      await payments.send(intent.id);
      api.update = const ProviderUpdate(
        ProviderState.completed,
        providerReference: 'API-1',
      );
      await payments.refresh(intent.id);

      final item = ledger.activityItem(posted(intent.id).id);

      expect(item.reference, intent.reference);
      expect(item.providerReference, 'API-1');
    });

    test('a provider failure posts nothing', () async {
      await payments.send(intent.id);
      api.update = const ProviderUpdate(ProviderState.failed);

      final failed = await payments.refresh(intent.id);

      expect(failed.status, PaymentStatus.failed);
      expect(ledger.balanceOf(bank), 100000);
    });

    test('a timeout is unknown, and asks before retrying', () async {
      api.result = const SendResult(SendOutcome.unknown);

      final sent = await payments.send(intent.id);

      expect(sent.status, PaymentStatus.awaitingConfirmation);
      expect(ledger.balanceOf(bank), 100000);
      await expectLater(
        payments.retry(intent.id, personChecked: false),
        throwsA(isA<PaymentException>()),
      );
    });

    test('an unreachable provider changes nothing', () async {
      await payments.send(intent.id);
      api.statusError = StateError('offline');

      final same = await payments.refresh(intent.id);

      expect(same.status, PaymentStatus.submitted);
    });

    test('provider confirmation upgrades a report without posting', () async {
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);
      expect(ledger.balanceOf(bank), 95000);

      api.update = const ProviderUpdate(ProviderState.completed);
      await payments.refresh(intent.id);

      expect(ledger.balanceOf(bank), 95000);
      expect(transactionsFor(intent.id), 1);
      expect(posted(intent.id).evidence, TransactionEvidence.providerConfirmed);
    });

    test('a failure after a report undoes it with a reversal', () async {
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);

      api.update = const ProviderUpdate(ProviderState.failed);
      final reversed = await payments.refresh(intent.id);

      expect(reversed.status, PaymentStatus.reversed);
      expect(ledger.balanceOf(bank), 100000);
    });

    test('a provider can overrule an earlier failure', () async {
      await payments.send(intent.id);
      payments.reportFailed(intent.id);

      api.update = const ProviderUpdate(ProviderState.completed);
      final done = await payments.refresh(intent.id);

      expect(done.status, PaymentStatus.completed);
      expect(ledger.balanceOf(bank), 95000);
    });

    test('rails are tried in order of preference', () async {
      final both = FakeApiRail(onlyProvider: 'MTN MoMo');
      final preferred = PaymentOrchestrator(
        db(),
        ledger,
        RailRegistry([both, handoff]),
        now: () => now,
      );
      final mtn = preferred.create(request(), clientKey: 'preferred');

      await preferred.send(mtn.id);

      expect(both.attempts, [1]);
      expect(handoff.sent, 0);
    });
  });

  group('provider messages', () {
    RailMessage facts({
      ProviderState state = ProviderState.completed,
      int amount = 5000,
      String destination = '250788123456',
      String? reference = 'MSG-1',
      DateTime? at,
      int? fee,
    }) => RailMessage(
      state: state,
      amountMinor: amount,
      destinationIdentifier: destination,
      occurredAt: at ?? now.add(const Duration(minutes: 1)),
      providerReference: reference,
      feeMinor: fee,
    );

    test('a message no rail reads is left alone', () {
      expect(payments.receiveMessage('hello'), MessageResult.notRecognized);
    });

    test('a match posts, labelled as confirmed by message', () async {
      final intent = create();
      await payments.send(intent.id);
      handoff.message = facts();

      expect(payments.receiveMessage('MTN paid'), MessageResult.applied);

      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(ledger.balanceOf(wallet), 95000);
      expect(
        posted(intent.id).evidence,
        TransactionEvidence.confirmedByMessage,
      );
    });

    test('the same message can\'t count twice', () async {
      final first = create();
      final second = create();
      await payments.send(first.id);
      await payments.send(second.id);
      payments.reportFailed(second.id);
      handoff.message = facts();
      db().execute(
        "UPDATE payment_intents SET amount_minor = 7000 WHERE id = ?",
        [second.id],
      );

      expect(payments.receiveMessage('MTN paid'), MessageResult.applied);
      expect(payments.receiveMessage('MTN paid'), MessageResult.duplicate);

      expect(ledger.balanceOf(wallet), 95000);
    });

    test('after a report, it upgrades without posting again', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);
      handoff.message = facts();

      payments.receiveMessage('MTN paid');

      expect(ledger.balanceOf(wallet), 95000);
      expect(transactionsFor(intent.id), 1);
      expect(
        posted(intent.id).evidence,
        TransactionEvidence.confirmedByMessage,
      );
    });

    for (final (estimated, actual) in <(int?, int)>[
      (null, 35),
      (0, 20),
      (20, 35),
      (20, 5),
      (20, 0),
      (20, 20),
    ]) {
      test(
        'a later message reconciles fee $estimated to $actual without changing history',
        () async {
          final intent = create(from: request(fee: estimated));
          await payments.send(intent.id);
          payments.reportCompleted(intent.id);
          final original = posted(intent.id);
          handoff.message = facts(fee: actual);

          expect(payments.receiveMessage('MTN paid'), MessageResult.applied);
          expect(payments.get(intent.id).knownFeeMinor, actual);
          expect(ledger.balanceOf(wallet), 95000 - actual);
          expect(
            posted(intent.id).entries.map((e) => e.amountMinor),
            original.entries.map((e) => e.amountMinor),
          );
          final corrections = ledger
              .activities()
              .where((item) => item.relatedTransactionId == original.id)
              .toList();
          final delta = actual - (estimated ?? 0);
          expect(corrections, hasLength(delta == 0 ? 0 : 1));
          if (delta != 0) {
            expect(corrections.single.amountOn(wallet), -delta);
            expect(
              corrections.single.evidence,
              TransactionEvidence.confirmedByMessage,
            );
          }
          final flow = MoneyFigures.of(
            ledger.activities(),
            ledger.moneyLinks(),
          );
          expect((flow.received['RWF'] ?? 0), 0);
          expect((flow.spent['RWF'] ?? 0), 5000 + actual);
          expect(
            ledger
                .activities(withFeeOnly: true)
                .fold(
                  0,
                  (sum, item) =>
                      sum +
                      item.lines
                          .where(
                            (line) => line.isFee && line.accountId == wallet,
                          )
                          .fold(0, (total, line) => total + line.amountMinor),
                ),
            -actual,
          );
          expect(payments.receiveMessage('MTN paid'), MessageResult.duplicate);
          expect(ledger.balanceOf(wallet), 95000 - actual);
          expect(transactionsFor(intent.id), 1);
          expect(ledger.integrityProblems(), isEmpty);
        },
      );
    }

    for (final actual in [0, 35]) {
      for (final refund in [false, true]) {
        test(
          '${refund ? 'refunding' : 'reversing'} a payment also undoes its fee correction to $actual',
          () async {
            final intent = create(from: request(fee: 20));
            ledger.recordIncome(
              accountId: wallet,
              amountMinor: 1000,
              idempotencyKey: 'income',
            );
            await payments.send(intent.id);
            payments.reportCompleted(intent.id);
            handoff.message = facts(fee: actual);
            payments.receiveMessage('MTN paid');

            final transactionId = posted(intent.id).id;
            if (refund) {
              ledger.refund(
                transactionId: transactionId,
                idempotencyKey: 'refund',
              );
            } else {
              payments.reverse(intent.id);
            }

            expect(ledger.balanceOf(wallet), 101000);
            final flow = MoneyFigures.of(
              ledger.activities(),
              ledger.moneyLinks(),
            );
            expect((flow.received['RWF'] ?? 0), 1000);
            expect((flow.spent['RWF'] ?? 0), 0);
            expect(ledger.correctionOptions(transactionId).canReverse, isFalse);
            expect(ledger.activities(withFeeOnly: true), isEmpty);
            expect(ledger.integrityProblems(), isEmpty);
          },
        );
      }
    }

    test(
      'a fee correction on an archived source survives restart and replay',
      () async {
        final intent = create(from: request(fee: 20));
        await payments.send(intent.id);
        payments.reportCompleted(intent.id);
        ledger.archiveAccount(wallet);
        handoff.message = facts(fee: 35);
        expect(payments.receiveMessage('MTN paid'), MessageResult.applied);
        final count = ledger.activities().length;

        database.reopen();
        ledger = Ledger(db(), now: () => now);
        payments = PaymentOrchestrator(
          db(),
          ledger,
          RailRegistry([handoff]),
          now: () => now,
        );

        expect(payments.receiveMessage('MTN paid'), MessageResult.duplicate);
        expect(payments.get(intent.id).knownFeeMinor, 35);
        expect(ledger.balanceOf(wallet), 94965);
        expect(ledger.activities(), hasLength(count));
        expect(ledger.integrityProblems(), isEmpty);
      },
    );

    test('a fee correction rolls back with a failed confirmation', () async {
      final intent = create(from: request(fee: 20));
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);
      handoff.message = facts(fee: 35);
      db().execute('''
        CREATE TRIGGER reject_confirmation BEFORE INSERT ON payment_status_events
        WHEN NEW.to_status = 'CONFIRMED_BY_MESSAGE'
        BEGIN SELECT RAISE(ABORT, 'test failure'); END
      ''');

      expect(
        () => payments.receiveMessage('MTN paid'),
        throwsA(isA<SqliteException>()),
      );
      expect(
        payments.get(intent.id).status,
        PaymentStatus.userReportedCompleted,
      );
      expect(payments.get(intent.id).knownFeeMinor, 20);
      expect(ledger.balanceOf(wallet), 94980);
      expect(posted(intent.id).evidence, TransactionEvidence.userReported);
      expect(
        ledger.activities().where(
          (item) => item.relatedTransactionId == posted(intent.id).id,
        ),
        isEmpty,
      );

      db().execute('DROP TRIGGER reject_confirmation');
      expect(payments.receiveMessage('MTN paid'), MessageResult.applied);
      expect(ledger.balanceOf(wallet), 94965);
      expect(ledger.integrityProblems(), isEmpty);
    });

    test('it can overrule the person\'s report of a failure', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.reportFailed(intent.id);
      handoff.message = facts();

      payments.receiveMessage('MTN paid');

      expect(payments.get(intent.id).status, PaymentStatus.confirmedByMessage);
      expect(ledger.balanceOf(wallet), 95000);
    });

    test(
      'the same payment started twice: the latest is confirmed, once',
      () async {
        final first = await payments.send(create().id);
        final second = await payments.send(create().id);
        handoff.message = facts();

        expect(payments.receiveMessage('MTN paid'), MessageResult.applied);
        expect(payments.get(first.id).status.isPosted, isFalse);
        expect(payments.get(second.id).status.isPosted, isTrue);
        expect(ledger.balanceOf(wallet), 100000 - 5000);
      },
    );

    test('a wrong amount, number, or time matches nothing', () async {
      await payments.send(create().id);

      for (final message in [
        facts(amount: 4999),
        facts(destination: '250788000000'),
        facts(at: now.subtract(const Duration(hours: 1))),
        facts(at: now.add(const Duration(hours: 25))),
      ]) {
        handoff.message = message;
        expect(payments.receiveMessage('MTN paid'), MessageResult.needsPerson);
      }
      expect(ledger.balanceOf(wallet), 100000);
    });

    test('a failure message after a report undoes the posting', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.reportCompleted(intent.id);
      handoff.message = facts(state: ProviderState.failed);

      payments.receiveMessage('MTN failed');

      expect(payments.get(intent.id).status, PaymentStatus.reversed);
      expect(ledger.balanceOf(wallet), 100000);
    });
  });

  group('history', () {
    test('every change is recorded with what supports it', () async {
      final intent = create();
      await payments.send(intent.id);
      payments.returnedFromRail(intent.id);
      payments.reportCompleted(intent.id);

      expect(history(intent.id), [
        'INITIATION_REQUESTED',
        'SUBMITTED',
        'AWAITING_CONFIRMATION',
        'USER_REPORTED_COMPLETED',
      ]);
      final last = db().select(
        'SELECT evidence_kind FROM payment_status_events '
        "WHERE intent_id = ? AND to_status = 'USER_REPORTED_COMPLETED'",
        [intent.id],
      );
      expect(last.single['evidence_kind'], 'USER');
    });

    test('a failed posting rolls the status change back too', () async {
      final savings = ledger.createAccount(
        name: 'Savings',
        type: TrackedAccountType.savings,
        currency: 'USD',
        openingBalanceMinor: 0,
      );
      final intent = create(from: request(destinationAccountId: savings));
      await payments.send(intent.id);

      expect(() => payments.reportCompleted(intent.id), throwsA(anything));

      expect(payments.get(intent.id).status, PaymentStatus.submitted);
      expect(transactionsFor(intent.id), 0);
      expect(history(intent.id), hasLength(2));
    });

    test('a status that doesn\'t allow a change refuses it', () async {
      final intent = create();

      expect(
        () => payments.reportCompleted(intent.id),
        throwsA(
          isA<PaymentException>().having(
            (error) => error.code,
            'code',
            PaymentErrorCode.invalidChange,
          ),
        ),
      );
      expect(ledger.balanceOf(wallet), 100000);
    });
  });
}
