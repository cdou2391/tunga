import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../beneficiaries/beneficiary_matching.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../ledger/wallet_funding.dart';
import '../places/merchant_places.dart';
import '../places/place_reader.dart';
import '../planned/auto_link.dart';
import '../planned/due_dates.dart';
import '../planned/planned_types.dart';
import 'account_finder.dart';
import 'balance_chain.dart';
import 'message_capture.dart';
import 'payment_rail.dart';
import 'payment_status.dart';
import 'rails/mtn_messages.dart';

/// What happened to a provider's message.
enum MessageResult {
  /// No rail recognized it as a provider's message.
  notRecognized,

  /// It was already counted.
  duplicate,

  /// It matched no waiting payment, or more than one, so the person must decide.
  needsPerson,

  /// It settled one payment.
  applied,

  /// It's about money that moved without a payment in tunga, and updated an
  /// account.
  recorded,
}

/// Runs every payment, whichever rail moves the money.
///
/// This owns the rules: a payment is saved before anything is sent, a repeated
/// tap can't send it twice, and every status change, its history, and any ledger
/// posting happen in one database transaction. Only evidence posts to the
/// ledger: a rail starting or accepting a payment never does.
class PaymentOrchestrator {
  PaymentOrchestrator(
    this._db,
    this._ledger,
    this._rails, {
    this.messageWindow = const Duration(hours: 24),
    this.messageClockSlack = const Duration(minutes: 2),
    DateTime Function()? now,
    String Function()? newId,
    this.onNewAccount,
    this.placeReader,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? const Uuid().v7 {
    _ledger.onPaymentReversed = _reversedInLedger;
  }

  final Database _db;
  final Ledger _ledger;
  final RailRegistry _rails;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Told the first time a text is about an account tunga doesn't track.
  final void Function(FoundAccount found)? onNewAccount;

  /// Reads where a merchant payment is dialled, when places are on.
  final PlaceReader? placeReader;

  /// The reading for the last merchant payment sent, while it's taken.
  @visibleForTesting
  Future<void>? lastPlaceReading;

  /// How long after an attempt a provider's message can match it.
  final Duration messageWindow;

  /// Fewer digits than this could be anyone's account.
  static const int _minimumOwnAccountDigits = 4;

  /// How far the provider's clock can be behind the phone's.
  final Duration messageClockSlack;

  final ValueNotifier<int> _settledByMessage = ValueNotifier(0);

  /// Changes when a provider's message settles a payment, so that screens can
  /// show it.
  ValueListenable<int> get settledByMessage => _settledByMessage;

  /// Checks a payment and says what it would do, saving nothing. It throws the
  /// same errors as [create].
  PaymentPreview preview(PaymentRequest request) {
    final (provider, currency, rail) = _validated(request);
    final itself = _paysItself(request);
    return PaymentPreview(
      maySourceItself: itself.$1 == _Itself.possibly ? itself.$2 : null,
      provider: provider,
      currency: currency,
      method: rail.describeMethod(provider, request),
      action: rail.describeAction(
        request,
        provider: provider,
        currency: currency,
      ),
      feeMinor:
          request.knownFeeMinor ??
          rail.feeFor(request, provider: provider, currency: currency),
      words: rail.wordsFor(request.destinationKind),
    );
  }

  (String, String, PaymentRail) _validated(PaymentRequest request) {
    if (request.destinationAccountId == null) {
      try {
        _ledger.validatePaymentCategory(request.categoryId);
      } on LedgerException catch (error) {
        throw PaymentException(PaymentErrorCode.invalidCategory, error.message);
      }
    }
    if (request.amountMinor <= 0 || (request.knownFeeMinor ?? 0) < 0) {
      throw const PaymentException(
        PaymentErrorCode.invalidAmount,
        'Enter an amount above zero.',
      );
    }
    if (request.destinationAccountId == request.sourceAccountId) {
      throw const PaymentException(
        PaymentErrorCode.sameAccount,
        'A payment needs two different accounts.',
      );
    }
    if (_paysItself(request).$1 == _Itself.certainly) {
      throw const PaymentException(
        PaymentErrorCode.sameAccount,
        'That\'s the account you\'re paying from. Choose someone else.',
      );
    }
    final (provider, currency) = _source(request.sourceAccountId);
    return (
      provider,
      currency,
      _rails.choose(request, provider: provider, currency: currency),
    );
  }

  /// Saves a confirmed payment without sending it. Create [clientKey] when the
  /// review screen opens, so a repeated tap finds the same payment.
  PaymentIntent create(PaymentRequest request, {required String clientKey}) =>
      _ledger.atomically(() {
        final existing = _db.select(
          'SELECT id FROM payment_intents WHERE client_key = ?',
          [clientKey],
        );
        if (existing.isNotEmpty) return get(existing.first['id'] as String);

        final (provider, currency, rail) = _validated(request);
        final ownAccount =
            request.destinationAccountId ?? _ownAccountFor(request, currency);

        final id = _newId();
        final at = _timestamp();
        _db.execute(
          '''
          INSERT INTO payment_intents (id, reference, status, provider,
            source_account_id, beneficiary_id, recipient_name, destination_kind,
            destination_identifier, destination_account_id, amount_minor,
            currency, known_fee_minor, category_id, note, client_key,
            created_at, updated_at, planned_plan_id, planned_due_on)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
          [
            id,
            _ledger.newUniqueReference(),
            PaymentStatus.initiationRequested.wire,
            provider,
            request.sourceAccountId,
            request.beneficiaryId,
            request.recipientName,
            request.destinationKind.wire,
            request.destinationIdentifier,
            ownAccount,
            request.amountMinor,
            currency,
            request.knownFeeMinor ??
                rail.feeFor(request, provider: provider, currency: currency),
            request.categoryId,
            request.note,
            clientKey,
            at,
            at,
            request.plannedPlanId,
            switch (request.plannedDueOn) {
              final due? => dayKey(due),
              null => null,
            },
          ],
        );
        _recordEvent(
          id,
          from: null,
          to: PaymentStatus.initiationRequested,
          evidence: StatusEvidence.system,
        );
        return get(id);
      });

  PaymentIntent get(String id) {
    final rows = _db.select('SELECT * FROM payment_intents WHERE id = ?', [id]);
    if (rows.isEmpty) {
      throw const PaymentException(
        PaymentErrorCode.notFound,
        'This payment no longer exists.',
      );
    }
    return _intentFrom(rows.first);
  }

  /// Payments still waiting for an outcome, newest first.
  List<PaymentIntent> waiting() => _db
      .select(
        'SELECT * FROM payment_intents WHERE status IN (?, ?, ?) '
        'ORDER BY created_at DESC, id DESC',
        [
          PaymentStatus.initiationRequested.wire,
          PaymentStatus.submitted.wire,
          PaymentStatus.awaitingConfirmation.wire,
        ],
      )
      .map(_intentFrom)
      .toList();

  /// Payments that ended without moving money, newest first. The person may
  /// still need them, to dial again or to correct their answer.
  List<PaymentIntent> didNotGo() => _db
      .select(
        'SELECT * FROM payment_intents WHERE status IN (?, ?) '
        'ORDER BY created_at DESC, id DESC',
        [PaymentStatus.failed.wire, PaymentStatus.cancelled.wire],
      )
      .map(_intentFrom)
      .toList();

  /// Sends a saved payment through the preferred rail. A repeated call while an
  /// attempt is running, or after one has finished, sends nothing more.
  Future<PaymentIntent> send(String id) async {
    final prepared = _ledger.atomically(() {
      final intent = get(id);
      if (intent.status != PaymentStatus.initiationRequested) return null;
      final last = _lastAttempt(id);
      if (last != null && last.outcome == null) return null;
      _validateSavedSource(intent);
      final rail = _rails.choose(
        _requestFrom(intent),
        provider: intent.provider,
        currency: intent.currency,
      );
      final number = (last?.number ?? 0) + 1;
      final attemptId = _newId();
      _db.execute(
        'INSERT INTO payment_attempts (id, intent_id, attempt_number, rail, '
        'started_at) VALUES (?, ?, ?, ?, ?)',
        [attemptId, id, number, rail.id, _timestamp()],
      );
      return (intent: intent, rail: rail, attemptId: attemptId, number: number);
    });
    if (prepared == null) return get(id);

    // Where the person is as they pay, read alongside dialling, never before.
    if (prepared.intent.destinationKind == DestinationKind.merchantCode &&
        placeReader != null &&
        _ledger.places.isOn) {
      lastPlaceReading = _readPlace(id, placeReader!);
    }

    SendResult result;
    try {
      result = await prepared.rail.send(
        prepared.intent,
        attemptNumber: prepared.number,
      );
    } catch (_) {
      result = const SendResult(SendOutcome.unknown);
    }

    return _ledger.atomically(() {
      _db.execute(
        'UPDATE payment_attempts SET outcome = ?, provider_reference = ?, '
        'details = ? WHERE id = ?',
        [
          result.outcome.wire,
          result.providerReference,
          result.details,
          prepared.attemptId,
        ],
      );
      final next = switch (result.outcome) {
        SendOutcome.started || SendOutcome.accepted => PaymentStatus.submitted,
        SendOutcome.failed => PaymentStatus.failed,
        SendOutcome.unknown => PaymentStatus.awaitingConfirmation,
      };
      _move(
        id,
        next,
        evidence: StatusEvidence.system,
        attemptId: prepared.attemptId,
        providerReference: result.providerReference,
      );
      return get(id);
    });
  }

  /// Holds where the payment was dialled, and keeps it at once if it's already
  /// posted. A reading that fails or is too rough is left out.
  Future<void> _readPlace(String id, PlaceReader reader) async {
    try {
      final place = await reader.read();
      if (place == null || !MerchantPlaces.isUsable(place)) return;
      _ledger.atomically(() {
        _ledger.places.hold(id, place);
        if (get(id).status.isPosted) _ledger.places.keep(id);
      });
      _namePlaces();
    } catch (_) {
      // No place for this payment; it changes nothing else.
    }
  }

  /// Names new places once the payment's work is done, when place names are
  /// on. A lookup that fails waits for the next time.
  void _namePlaces() {
    final reader = placeReader;
    if (reader == null || !_ledger.places.namesOn) return;
    unawaited(
      Future(() => _ledger.places.nameMissing(reader))
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  /// Whether the last attempt certainly didn't move any money.
  /// Whether a provider's message could settle this payment by itself.
  bool canSettleByMessage(String id) {
    final last = _lastAttempt(id);
    if (last == null) return false;
    return _rails.byId(last.rail)?.readsMessageAbout(get(id)) ?? false;
  }

  bool lastAttemptCertainlyFailed(String id) =>
      _lastAttempt(id)?.outcome == SendOutcome.failed;

  /// The rail this payment was, or would be, sent through.
  PaymentRail? _railOf(String id) {
    final last = _lastAttempt(id);
    if (last != null) return _rails.byId(last.rail);
    final intent = get(id);
    try {
      return _rails.choose(
        _requestFrom(intent),
        provider: intent.provider,
        currency: intent.currency,
      );
    } on PaymentException {
      return null;
    }
  }

  /// What the person is told about the way this payment is made.
  RailWords wordsFor(String id) =>
      _railOf(id)?.wordsFor(get(id).destinationKind) ?? const RailWords();

  /// Why the last attempt certainly didn't start, when its rail can say.
  String? whyNotStarted(String id) {
    final last = _lastAttempt(id);
    if (last == null || last.outcome != SendOutcome.failed) return null;
    return _rails.byId(last.rail)?.whyNotStarted(last.details);
  }

  /// Call when the person comes back from another app, as after USSD. A rail
  /// that can't report results now waits for the person or a message.
  PaymentIntent returnedFromRail(String id) => _ledger.atomically(() {
    final intent = get(id);
    if (intent.status == PaymentStatus.submitted && !_canCheck(id)) {
      _move(
        id,
        PaymentStatus.awaitingConfirmation,
        evidence: StatusEvidence.system,
        attemptId: _lastAttempt(id)?.id,
      );
    }
    return get(id);
  });

  /// Call when the app starts. An attempt that never finished may have sent the
  /// money before the app stopped, so its result is unknown, not failed.
  List<PaymentIntent> recover() => _ledger.atomically(() {
    for (final intent in waiting()) {
      final last = _lastAttempt(intent.id);
      if (intent.status == PaymentStatus.initiationRequested &&
          last != null &&
          last.outcome == null) {
        _db.execute('UPDATE payment_attempts SET outcome = ? WHERE id = ?', [
          SendOutcome.unknown.wire,
          last.id,
        ]);
        _move(
          intent.id,
          PaymentStatus.awaitingConfirmation,
          evidence: StatusEvidence.system,
          attemptId: last.id,
        );
      } else if (intent.status == PaymentStatus.submitted &&
          !_canCheck(intent.id)) {
        _move(
          intent.id,
          PaymentStatus.awaitingConfirmation,
          evidence: StatusEvidence.system,
          attemptId: last?.id,
        );
      }
    }
    return waiting();
  });

  /// Asks the provider how the payment is going, if its rail can say. If the
  /// provider can't be reached, nothing changes.
  Future<PaymentIntent> refresh(String id) async {
    final intent = get(id);
    final last = _lastAttempt(id);
    final rail = last == null ? null : _rails.byId(last.rail);
    if (rail == null || !rail.canCheckStatus) return intent;
    final ProviderUpdate? update;
    try {
      update = await rail.checkStatus(
        intent,
        providerReference: last!.providerReference,
      );
    } catch (_) {
      return get(id);
    }
    if (update == null) return get(id);
    return applyProviderUpdate(id, update);
  }

  /// Applies what a provider says, whether asked for or sent by it.
  PaymentIntent applyProviderUpdate(String id, ProviderUpdate update) =>
      _ledger.atomically(() {
        final intent = get(id);
        final attemptId = _lastAttempt(id)?.id;
        switch (update.state) {
          case ProviderState.pending:
            break;
          case ProviderState.completed:
            if (intent.status != PaymentStatus.completed) {
              _settleAsCompleted(
                intent,
                PaymentStatus.completed,
                evidence: StatusEvidence.provider,
                ledgerEvidence: TransactionEvidence.providerConfirmed,
                occurredAt: update.occurredAt,
                attemptId: attemptId,
                providerReference: update.providerReference,
              );
            }
          case ProviderState.failed:
            _settleAsFailed(
              intent,
              evidence: StatusEvidence.provider,
              attemptId: attemptId,
              providerReference: update.providerReference,
            );
        }
        return get(id);
      });

  /// The person says the money went. This posts to the ledger, labelled as
  /// their report, dated when it was last sent unless they say otherwise. It
  /// also corrects an earlier answer that it failed or was cancelled, which
  /// stays in the history. It's refused if the code never opened, because then
  /// the money can't have gone.
  PaymentIntent reportCompleted(String id, {DateTime? occurredAt}) =>
      _ledger.atomically(() {
        final intent = get(id);
        if (intent.status == PaymentStatus.failed &&
            lastAttemptCertainlyFailed(id)) {
          throw const PaymentException(
            PaymentErrorCode.invalidChange,
            'This payment never started, so no money moved.',
          );
        }
        _settleAsCompleted(
          intent,
          PaymentStatus.userReportedCompleted,
          evidence: StatusEvidence.user,
          ledgerEvidence: TransactionEvidence.userReported,
          occurredAt: occurredAt,
          attemptId: _lastAttempt(id)?.id,
        );
        return get(id);
      });

  /// The person says it failed. Nothing posts.
  PaymentIntent reportFailed(String id) =>
      _reportUnposted(id, PaymentStatus.failed);

  /// The person says they cancelled it. Nothing posts.
  PaymentIntent reportCancelled(String id) =>
      _reportUnposted(id, PaymentStatus.cancelled);

  PaymentIntent _reportUnposted(String id, PaymentStatus status) =>
      _ledger.atomically(() {
        _move(
          id,
          status,
          evidence: StatusEvidence.user,
          attemptId: _lastAttempt(id)?.id,
        );
        return get(id);
      });

  /// Sends the payment again on a new attempt. Unless the last attempt certainly
  /// failed, the person must first have checked that it didn't go through,
  /// because the earlier attempt may have moved the money.
  Future<PaymentIntent> retry(String id, {required bool personChecked}) async {
    _ledger.atomically(() {
      final last = _lastAttempt(id);
      if (last?.outcome != SendOutcome.failed && !personChecked) {
        throw const PaymentException(
          PaymentErrorCode.retryNeedsCheck,
          'Check that the last attempt didn\'t go through first.',
        );
      }
      _validateSavedSource(get(id));
      _move(
        id,
        PaymentStatus.initiationRequested,
        evidence: StatusEvidence.user,
        attemptId: last?.id,
      );
    });
    return send(id);
  }

  /// Reverses a posted payment with a linked ledger reversal.
  PaymentIntent reverse(String id, {StatusEvidence? evidence}) =>
      _ledger.atomically(() {
        _reverse(
          get(id),
          evidence: evidence ?? StatusEvidence.user,
          attemptId: _lastAttempt(id)?.id,
        );
        return get(id);
      });

  /// The ledger reversed all of this payment's transaction, as from its receipt.
  /// When the reversal came through [_reverse], the status has already moved.
  void _reversedInLedger(String id) {
    if (!get(id).status.isPosted) return;
    _move(
      id,
      PaymentStatus.reversed,
      evidence: StatusEvidence.user,
      attemptId: _lastAttempt(id)?.id,
    );
  }

  /// Applies a provider's message. It settles a payment only if it matches
  /// exactly one on amount, destination, and time. If it could be several, the
  /// person decides. If it's none, it updates the account it's about, in case
  /// the money moved outside tunga.
  MessageResult receiveMessage(String message) {
    final result = _receive(message);
    // The same text seen twice, as a notification and an SMS, moves the
    // provider's balance once.
    if (result != MessageResult.duplicate) {
      final movement = MessageCapture(_ledger)
          .asTracked(readMoneyMovement(message));
      BalanceChain(_ledger).follow(movement);
      // A text about an account tunga doesn't track offers to add it.
      if (noteNewAccount(_ledger, movement, at: _now()) case final found?) {
        onNewAccount?.call(found);
      }
      if (result == MessageResult.recorded && movement != null) {
        final id = _ledger.transactionIdForKey('message:${movement.reference}');
        if (id != null) BeneficiaryMatcher(_db, now: _now).link(id);
        // MoMo's loan repayment repays the loan tunga tracks for it.
        if (id != null && movement.isLoanRepayment) {
          final loanId = _ledger.loanForText(
            'MTN MoMo',
            movement.counterpartyName,
          );
          if (loanId != null && _ledger.loanRepaidBy(id) == null) {
            try {
              _ledger.linkLoanRepayment(loanId: loanId, transactionId: id);
            } on LedgerException {
              // It stays an ordinary payment.
            }
          }
        }
      }
    }
    // A duplicate can be the text for a payment typed in by hand.
    if (result != MessageResult.needsPerson &&
        result != MessageResult.notRecognized) {
      _linkPlanned();
    }
    return result;
  }

  /// Links what was planned to what texts say happened, once everything about
  /// the text is known. During an import, once at its end.
  void _linkPlanned() {
    if (_holding > 0) {
      _linkHeld = true;
      return;
    }
    try {
      if (linkPlannedFromTexts(_ledger) > 0) _settledByMessage.value++;
    } on Exception {
      // The text is recorded all the same; it can still be linked by hand.
    }
    // After planned payments, so a plan's category comes first.
    try {
      if (_ledger.categoryHabits.fillUncategorized() > 0) {
        _settledByMessage.value++;
      }
    } on Exception {
      // It stays Uncategorized; the person can still choose.
    }
  }

  MessageResult _receive(String message) {
    var result = MessageResult.notRecognized;
    for (final rail in _rails.rails) {
      final facts = rail.readMessage(message);
      if (facts != null) {
        result = _applyMessage(rail, facts) ?? MessageResult.needsPerson;
        if (result != MessageResult.needsPerson ||
            _couldBeSeveral(rail, facts)) {
          _tellIfChanged(result);
          return result;
        }
        break;
      }
    }
    final movement = readMoneyMovement(message);
    if (movement == null) return result;
    final captured = _ledger.atomically(
      () => MessageCapture(_ledger).record(movement),
    );
    result = switch (captured) {
      CaptureResult.recorded => MessageResult.recorded,
      CaptureResult.duplicate => MessageResult.duplicate,
      null => MessageResult.needsPerson,
    };
    _tellIfChanged(result);
    return result;
  }

  void _tellIfChanged(MessageResult result) {
    if (result == MessageResult.applied || result == MessageResult.recorded) {
      if (_holding > 0) {
        _held = true;
      } else {
        _settledByMessage.value++;
      }
    }
  }

  int _holding = 0;
  bool _held = false;
  bool _linkHeld = false;

  /// Runs [action], telling screens once at the end rather than for each
  /// message, as when importing hundreds of past texts.
  Future<T> holdingNews<T>(Future<T> Function() action) async {
    _holding++;
    try {
      return await action();
    } finally {
      _holding--;
      if (_holding == 0 && _linkHeld) {
        _linkHeld = false;
        _linkPlanned();
      }
      if (_holding == 0 && _held) {
        _held = false;
        _settledByMessage.value++;
      }
    }
  }

  bool _couldBeSeveral(PaymentRail rail, RailMessage facts) =>
      _waitingMatches(rail, facts).length > 1;

  /// The payments on [rail] a message's facts fit, in any status.
  List<Row> _messageCandidates(PaymentRail rail, RailMessage facts) => _db
      .select(
        '''
        SELECT i.*, a.id AS attempt_id, a.started_at AS attempt_started_at,
          (SELECT masked_identifier FROM tracked_accounts t
           WHERE t.ledger_account_id = i.source_account_id) AS source_number,
          (SELECT provider FROM beneficiary_destinations d
           WHERE d.beneficiary_id = i.beneficiary_id
             AND d.identifier = i.destination_identifier
           ORDER BY d.archived_at IS NOT NULL LIMIT 1) AS destination_bank
        FROM payment_intents i
        JOIN payment_attempts a ON a.id = (
          SELECT id FROM payment_attempts
          WHERE intent_id = i.id
          ORDER BY attempt_number DESC LIMIT 1
        )
        WHERE a.rail = ?
          AND a.outcome IS NOT ?
          AND (i.amount_minor = ? OR (? AND i.destination_kind = ?))
          AND (? IS NULL OR
               ltrim(i.destination_identifier, '0') = ltrim(?, '0'))
        ''',
        [
          rail.id,
          SendOutcome.failed.wire,
          facts.amountMinor,
          // RRA decides a tax's amount, so it may not be the one typed.
          facts.isTax ? 1 : 0,
          DestinationKind.tax.wire,
          facts.destinationIdentifier,
          facts.destinationIdentifier,
        ],
      )
      .where(
        (row) =>
            facts.fromProvider == null || row['provider'] == facts.fromProvider,
      )
      .where((row) => _matchesKind(row, facts))
      .where((row) => _fromSameAccount(row['source_number'] as String?, facts))
      .where((row) {
        final started = DateTime.parse(row['attempt_started_at'] as String);
        // Only the day is known: the same day in Kigali, from the attempt on.
        if (facts.isDayOnly) {
          return _kigaliDay(started) == _kigaliDay(facts.occurredAt);
        }
        return !facts.occurredAt.isBefore(
              started.subtract(messageClockSlack),
            ) &&
            !facts.occurredAt.isAfter(started.add(messageWindow));
      })
      .toList();

  /// Whether the account a message is about could be the one the payment
  /// left. Either side may know only the last digits, or none, so the shorter
  /// one decides, from at least four digits; with fewer, nothing rules it out.
  bool _fromSameAccount(String? saved, RailMessage facts) {
    final said = (facts.sourceIdentifier ?? '').replaceAll(RegExp(r'\D'), '');
    final ours = (saved ?? '').replaceAll(RegExp(r'\D'), '');
    if (said.length < _minimumOwnAccountDigits ||
        ours.length < _minimumOwnAccountDigits) {
      return true;
    }
    final digits = said.length < ours.length ? said.length : ours.length;
    return said.substring(said.length - digits) ==
        ours.substring(ours.length - digits);
  }

  /// The calendar day [time] falls on in Kigali, as `2026-11-27`.
  String _kigaliDay(DateTime time) => time
      .toUtc()
      .add(const Duration(hours: 2))
      .toIso8601String()
      .substring(0, 10);

  List<Row> _waitingMatches(PaymentRail rail, RailMessage facts) {
    const waiting = {
      PaymentStatus.submitted,
      PaymentStatus.awaitingConfirmation,
      PaymentStatus.userReportedCompleted,
      PaymentStatus.failed,
      PaymentStatus.cancelled,
      PaymentStatus.expired,
    };
    final matches = _messageCandidates(rail, facts)
        .where(
          (row) =>
              waiting.contains(PaymentStatus.fromWire(row['status'] as String)),
        )
        .toList();
    if (matches.length < 2) return matches;
    // Several taxes: one for the amount paid is it.
    final exact = matches
        .where((row) => row['amount_minor'] == facts.amountMinor)
        .toList();
    if (exact.length == 1) return exact;
    // Several fit: one still waiting for its text is it, over earlier ones
    // already answered, as the same amount sent to someone again that day.
    final open = matches.where((row) {
      final status = PaymentStatus.fromWire(row['status'] as String);
      return status == PaymentStatus.submitted ||
          status == PaymentStatus.awaitingConfirmation;
    }).toList();
    final fitting = open.isEmpty ? matches : open;
    if (fitting.length < 2) return fitting;
    // Still several: the name decides, if it points to some of them.
    final named = fitting.where((row) => _namesMatch(row, facts)).toList();
    final left = named.isEmpty ? fitting : named;
    // The same payment started again: it's the latest, the one being watched.
    // If both went through, the next text finds the earlier one.
    if (left.map(_samePayment).toSet().length == 1) {
      return [
        left.reduce(
          (a, b) =>
              (a['attempt_started_at'] as String).compareTo(
                    b['attempt_started_at'] as String,
                  ) >
                  0
              ? a
              : b,
        ),
      ];
    }
    return left;
  }

  /// What makes two payments the same one: from, to and how much.
  String _samePayment(Row row) => [
    row['source_account_id'],
    row['destination_kind'],
    row['destination_identifier'],
    row['beneficiary_id'],
    row['amount_minor'],
  ].join('|');

  /// The result, or null if no payment fits this message at all.
  MessageResult? _applyMessage(PaymentRail rail, RailMessage facts) =>
      _ledger.atomically(() {
        final reference = facts.providerReference;
        if (reference != null &&
            _db.select(
              'SELECT 1 FROM payment_status_events WHERE evidence_kind = ? '
              'AND provider_reference = ?',
              [StatusEvidence.message.wire, reference],
            ).isNotEmpty) {
          return MessageResult.duplicate;
        }

        final matches = _waitingMatches(rail, facts);
        if (matches.isEmpty) {
          // One already settled means this message is about money already
          // recorded.
          // Only one with the same name: another person's text is new money.
          return _messageCandidates(rail, facts)
                  .where(
                    (row) =>
                        row['amount_minor'] == facts.amountMinor &&
                        _namesMatch(row, facts),
                  )
                  .isEmpty
              ? null
              : MessageResult.duplicate;
        }
        if (matches.length != 1) return MessageResult.needsPerson;

        final matched = _intentFrom(matches.single);
        final attemptId = matches.single['attempt_id'] as String;
        final fee = facts.feeMinor;
        // Records what the provider charged. A posted estimate is reconciled
        // through a linked correction, preserving the original amounts.
        if (fee != null && facts.state == ProviderState.completed) {
          if (matched.status.isPosted) {
            _ledger.reconcileInitiatedPaymentFee(
              intentId: matched.id,
              feeMinor: fee,
              occurredAt: facts.occurredAt,
            );
          }
          _db.execute(
            'UPDATE payment_intents SET known_fee_minor = ? WHERE id = ?',
            [fee, matched.id],
          );
        }
        // A merchant paid by typing its code is named as the text names it,
        // so it shows and is categorised by that name.
        final textName = facts.recipientName?.trim();
        if (facts.state == ProviderState.completed &&
            matched.destinationKind == DestinationKind.merchantCode &&
            (matched.recipientName?.trim() ?? '').isEmpty &&
            textName != null &&
            textName.isNotEmpty) {
          _db.execute(
            'UPDATE payment_intents SET recipient_name = ? WHERE id = ?',
            [textName, matched.id],
          );
          if (matched.status.isPosted) {
            _ledger.nameCounterparty(_transactionIdOf(matched.id)!, textName);
          }
        }
        // A tax is what RRA asked for, which the text says.
        if (facts.state == ProviderState.completed &&
            facts.amountMinor != matched.amountMinor) {
          if (matched.status.isPosted) {
            _ledger.reconcileInitiatedPaymentAmount(
              intentId: matched.id,
              amountMinor: facts.amountMinor,
              occurredAt: facts.occurredAt,
            );
          }
          _db.execute(
            'UPDATE payment_intents SET amount_minor = ? WHERE id = ?',
            [facts.amountMinor, matched.id],
          );
        }
        final intent = get(matched.id);
        if (facts.state == ProviderState.completed) {
          _settleAsCompleted(
            intent,
            PaymentStatus.confirmedByMessage,
            evidence: StatusEvidence.message,
            ledgerEvidence: TransactionEvidence.confirmedByMessage,
            occurredAt: facts.occurredAt,
            attemptId: attemptId,
            providerReference: reference,
          );
        } else if (facts.state == ProviderState.failed) {
          _settleAsFailed(
            intent,
            evidence: StatusEvidence.message,
            attemptId: attemptId,
            providerReference: reference,
          );
        }
        return MessageResult.applied;
      });

  /// Whether [request] pays the very account it comes from, going by the
  /// number saved on that account, and the digits it went by. Airtime for
  /// yourself and a merchant never are. A bank account can only be paid at
  /// its own bank, and a wallet only by its phone number.
  (_Itself, String?) _paysItself(PaymentRequest request) {
    const no = (_Itself.no, null);
    final TrackedAccount source;
    try {
      source = _ledger.account(request.sourceAccountId);
    } on LedgerException {
      return no;
    }
    final saved = (source.maskedIdentifier ?? '').replaceAll(RegExp(r'\D'), '');
    final paid = request.destinationIdentifier.replaceAll(RegExp(r'\D'), '');
    if (saved.length < _minimumOwnAccountDigits || paid.isEmpty) return no;
    final String whole;
    final String wholeSaved;
    switch (request.destinationKind) {
      case DestinationKind.phone
          when source.type == TrackedAccountType.mobileWallet:
        // A Rwandan number is its last nine digits, however it's written.
        whole = paid.length > 9 ? paid.substring(paid.length - 9) : paid;
        wholeSaved = saved.length >= 9 ? saved.substring(saved.length - 9) : '';
      case DestinationKind.bankAccount
          when source.type != TrackedAccountType.mobileWallet:
        final bank = request.destinationProvider;
        if (bank != null &&
            (source.institution == null ||
                _plain(bank) != _plain(source.institution!))) {
          return no;
        }
        whole = paid.replaceFirst(RegExp(r'^0+'), '');
        // Shorter than this, it's only the last digits.
        wholeSaved = saved.length >= 9
            ? saved.replaceFirst(RegExp(r'^0+'), '')
            : '';
      default:
        return no;
    }
    if (wholeSaved.isNotEmpty) {
      return whole == wholeSaved ? (_Itself.certainly, saved) : no;
    }
    return paid.endsWith(saved) ? (_Itself.possibly, saved) : no;
  }

  /// The person's own account that [request] pays into, if it's clear which.
  /// It has to be at the same bank, and the number saved on the account (often
  /// only its last digits) has to be how the account number being paid ends.
  String? _ownAccountFor(PaymentRequest request, String currency) {
    // A number goes to the wallet on its network the same way.
    final isPhone = request.destinationKind == DestinationKind.phone;
    final bank = isPhone
        ? providerForPhone(request.destinationIdentifier)
        : request.destinationProvider;
    if ((request.destinationKind != DestinationKind.bankAccount && !isPhone) ||
        bank == null) {
      return null;
    }
    final matches = _ledger.accounts().where((account) {
      final saved = (account.maskedIdentifier ?? '').replaceAll(
        RegExp(r'\D'),
        '',
      );
      return account.id != request.sourceAccountId &&
          account.currency == currency &&
          account.institution != null &&
          _plain(account.institution!) == _plain(bank) &&
          saved.length >= _minimumOwnAccountDigits &&
          request.destinationIdentifier.endsWith(saved);
    }).toList();
    return matches.length == 1 ? matches.single.id : null;
  }

  /// A message about airtime is only ever about airtime. A message about a bank
  /// payment has no account number, so it has to name the same bank. The name
  /// it gives is the account holder's, which is often not what the person
  /// saved, so [_namesMatch] only chooses between payments that fit. A
  /// merchant whose MoMo Pay is paid into a bank gets that same message, with
  /// no code and the merchant's own name, so for a merchant the amount and time
  /// decide.
  bool _matchesKind(Row row, RailMessage facts) {
    final isAirtime = row['destination_kind'] == DestinationKind.airtime.wire;
    if (isAirtime != facts.isAirtime) return false;
    final isTax = row['destination_kind'] == DestinationKind.tax.wire;
    if (isTax != facts.isTax) return false;
    if (_isToAirtel(facts)) {
      // Only money sent through eKash to an Airtel number.
      return row['destination_kind'] == DestinationKind.phone.wire &&
          providerForPhone(row['destination_identifier'] as String) ==
              'Airtel Money';
    }
    final bank = facts.destinationBank;
    if (bank == null) return true;
    if (row['destination_kind'] == DestinationKind.merchantCode.wire) {
      return true;
    }
    if (row['destination_kind'] != DestinationKind.bankAccount.wire) {
      return false;
    }
    final saved = row['destination_bank'] as String?;
    return saved != null && _plain(saved) == _plain(bank);
  }

  /// Whether a bank message's name shares a word with the name the person
  /// saved. Other messages say no name to compare.
  bool _namesMatch(Row row, RailMessage facts) {
    final named = _isToAirtel(facts)
        ? row['destination_kind'] == DestinationKind.phone.wire
        : facts.destinationBank != null &&
              row['destination_kind'] == DestinationKind.bankAccount.wire;
    if (!named) return true;
    final name = _words(facts.recipientName ?? '');
    return _words(row['recipient_name'] as String? ?? '').any(name.contains);
  }

  /// MTN's text for eKash to an Airtel number: a bank payment's, with `at
  /// Airtel` where the bank goes, the holder's name and no number.
  bool _isToAirtel(RailMessage facts) =>
      _plain(facts.destinationBank ?? '') == 'airtel';

  String _plain(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  Set<String> _words(String name) => name
      .toLowerCase()
      .split(RegExp(r'[^a-z0-9]+'))
      .where((w) => w.isNotEmpty)
      .toSet();

  /// Posts once. If it's already posted, stronger evidence only changes the
  /// label on the existing transaction.
  void _settleAsCompleted(
    PaymentIntent intent,
    PaymentStatus status, {
    required StatusEvidence evidence,
    required TransactionEvidence ledgerEvidence,
    DateTime? occurredAt,
    String? attemptId,
    String? providerReference,
  }) {
    final wasPosted = intent.status.isPosted;
    _move(
      intent.id,
      status,
      evidence: evidence,
      attemptId: attemptId,
      providerReference: providerReference,
      occurredAt: occurredAt,
    );
    if (wasPosted) {
      _ledger.updateEvidence(_transactionIdOf(intent.id)!, ledgerEvidence);
      return;
    }
    _ledger.postInitiatedPayment(
      intentId: intent.id,
      reference: intent.reference,
      accountId: intent.sourceAccountId,
      amountMinor: intent.amountMinor,
      feeMinor: intent.knownFeeMinor ?? 0,
      categoryId: intent.categoryId,
      beneficiaryId: intent.beneficiaryId,
      counterpartyName: intent.recipientName,
      counterpartyIdentifier: intent.destinationIdentifier == airtimeForSelf
          ? null
          : intent.destinationIdentifier,
      destinationAccountId: intent.destinationAccountId,
      evidence: ledgerEvidence,
      occurredAt: occurredAt ?? _lastAttempt(intent.id)?.startedAt,
      note: intent.note,
    );
    // Paid by typing or scanning a number rather than choosing someone: the
    // number can still be a saved beneficiary's, as texts are linked.
    if (intent.beneficiaryId == null) {
      final transactionId = _transactionIdOf(intent.id);
      if (transactionId != null) {
        BeneficiaryMatcher(_db, now: _now).link(transactionId);
      }
    }
    _ledger.places.keep(intent.id);
    _namePlaces();
    _settlePlanned(intent);
  }

  /// A payment started from a plan settles that occurrence, now that it's
  /// posted. If it's been settled some other way meanwhile, it's left alone.
  void _settlePlanned(PaymentIntent intent) {
    final planId = intent.plannedPlanId;
    final dueOn = intent.plannedDueOn;
    final transactionId = _transactionIdOf(intent.id);
    if (planId == null || dueOn == null || transactionId == null) return;
    try {
      // Settled and counted on its loan together, or neither.
      _ledger.atomically(() {
        _ledger.plans.settleWith(
          planId: planId,
          dueOn: dueOn,
          transactionId: transactionId,
          amountMinor: intent.amountMinor,
        );
        _ledger.repayLoanOfPlan(planId, transactionId);
      });
    } on PlannedException {
      // Done already, or no longer due: the payment stands on its own.
    } on LedgerException {
      // Already counted on a loan some other way: the same.
    }
  }

  /// A failure after posting undoes the posting with a linked reversal.
  void _settleAsFailed(
    PaymentIntent intent, {
    required StatusEvidence evidence,
    String? attemptId,
    String? providerReference,
  }) {
    if (intent.status.isPosted) {
      _reverse(
        intent,
        evidence: evidence,
        attemptId: attemptId,
        providerReference: providerReference,
      );
    } else if (intent.status != PaymentStatus.failed) {
      _move(
        intent.id,
        PaymentStatus.failed,
        evidence: evidence,
        attemptId: attemptId,
        providerReference: providerReference,
      );
    }
  }

  void _reverse(
    PaymentIntent intent, {
    required StatusEvidence evidence,
    String? attemptId,
    String? providerReference,
  }) {
    _move(
      intent.id,
      PaymentStatus.reversed,
      evidence: evidence,
      attemptId: attemptId,
      providerReference: providerReference,
    );
    _ledger.reverse(
      transactionId: _transactionIdOf(intent.id)!,
      idempotencyKey: 'intent-reversal:${intent.id}',
    );
    _ledger.places.unkeep(intent.id);
  }

  void _move(
    String id,
    PaymentStatus next, {
    required StatusEvidence evidence,
    String? attemptId,
    String? providerReference,
    DateTime? occurredAt,
  }) {
    final current = get(id).status;
    if (!current.canMoveTo(next)) {
      throw PaymentException(
        PaymentErrorCode.invalidChange,
        'A payment can\'t go from ${current.wire} to ${next.wire}.',
      );
    }
    _db.execute(
      'UPDATE payment_intents SET status = ?, updated_at = ? WHERE id = ?',
      [next.wire, _timestamp(), id],
    );
    _recordEvent(
      id,
      from: current,
      to: next,
      evidence: evidence,
      attemptId: attemptId,
      providerReference: providerReference,
      occurredAt: occurredAt,
    );
  }

  void _recordEvent(
    String id, {
    required PaymentStatus? from,
    required PaymentStatus to,
    required StatusEvidence evidence,
    String? attemptId,
    String? providerReference,
    DateTime? occurredAt,
  }) {
    final at = _timestamp();
    _db.execute(
      'INSERT INTO payment_status_events (id, intent_id, attempt_id, '
      'from_status, to_status, evidence_kind, provider_reference, occurred_at, '
      'recorded_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        _newId(),
        id,
        attemptId,
        from?.wire,
        to.wire,
        evidence.wire,
        providerReference,
        occurredAt?.toUtc().toIso8601String() ?? at,
        at,
      ],
    );
  }

  (String, String) _source(String accountId) {
    final rows = _db.select(
      '''
      SELECT f.provider, a.currency, t.account_type, t.institution
      FROM funding_sources f
      JOIN tracked_accounts t ON t.ledger_account_id = f.ledger_account_id
      JOIN ledger_accounts a ON a.id = f.ledger_account_id
      WHERE f.ledger_account_id = ? AND f.enabled = 1 AND t.archived_at IS NULL
      ''',
      [accountId],
    );
    if (rows.isEmpty ||
        !fundingProviderMatchesAccount(
          provider: rows.first['provider'] as String,
          type: TrackedAccountType.fromWire(
            rows.first['account_type'] as String,
          ),
          currency: rows.first['currency'] as String,
          institution: rows.first['institution'] as String?,
        )) {
      throw const PaymentException(
        PaymentErrorCode.sourceNotEligible,
        'tunga can\'t make payments from this account.',
      );
    }
    return (rows.first['provider'] as String, rows.first['currency'] as String);
  }

  void _validateSavedSource(PaymentIntent intent) {
    final (provider, currency) = _source(intent.sourceAccountId);
    if (provider != intent.provider || currency != intent.currency) {
      throw const PaymentException(
        PaymentErrorCode.sourceNotEligible,
        'This account has changed. Review a new payment before sending.',
      );
    }
  }

  bool _canCheck(String id) {
    final last = _lastAttempt(id);
    return last != null && (_rails.byId(last.rail)?.canCheckStatus ?? false);
  }

  /// How long ago the latest attempt at [id] was sent, so a screen opened
  /// again counts on from then. Zero if it hasn't been.
  Duration sinceSent(String id) {
    final started = _lastAttempt(id)?.startedAt;
    if (started == null) return Duration.zero;
    final since = _now().difference(started);
    return since.isNegative ? Duration.zero : since;
  }

  _Attempt? _lastAttempt(String id) {
    final rows = _db.select(
      'SELECT * FROM payment_attempts WHERE intent_id = ? '
      'ORDER BY attempt_number DESC LIMIT 1',
      [id],
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return _Attempt(
      id: row['id'] as String,
      number: row['attempt_number'] as int,
      rail: row['rail'] as String,
      outcome: SendOutcome.fromWire(row['outcome'] as String?),
      providerReference: row['provider_reference'] as String?,
      startedAt: DateTime.parse(row['started_at'] as String),
      details: row['details'] as String?,
    );
  }

  String? _transactionIdOf(String intentId) {
    final rows = _db.select(
      'SELECT id FROM transactions WHERE payment_intent_id = ?',
      [intentId],
    );
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  PaymentRequest _requestFrom(PaymentIntent intent) => PaymentRequest(
    sourceAccountId: intent.sourceAccountId,
    destinationKind: intent.destinationKind,
    destinationIdentifier: intent.destinationIdentifier,
    amountMinor: intent.amountMinor,
    beneficiaryId: intent.beneficiaryId,
    recipientName: intent.recipientName,
    destinationAccountId: intent.destinationAccountId,
    knownFeeMinor: intent.knownFeeMinor,
    categoryId: intent.categoryId,
    note: intent.note,
    plannedPlanId: intent.plannedPlanId,
    plannedDueOn: intent.plannedDueOn,
  );

  PaymentIntent _intentFrom(Row row) => PaymentIntent(
    id: row['id'] as String,
    reference: row['reference'] as String,
    status: PaymentStatus.fromWire(row['status'] as String),
    provider: row['provider'] as String,
    sourceAccountId: row['source_account_id'] as String,
    destinationKind: DestinationKind.fromWire(
      row['destination_kind'] as String,
    ),
    destinationIdentifier: row['destination_identifier'] as String,
    amountMinor: row['amount_minor'] as int,
    currency: row['currency'] as String,
    createdAt: DateTime.parse(row['created_at'] as String),
    beneficiaryId: row['beneficiary_id'] as String?,
    recipientName: row['recipient_name'] as String?,
    destinationAccountId: row['destination_account_id'] as String?,
    knownFeeMinor: row['known_fee_minor'] as int?,
    categoryId: row['category_id'] as String?,
    note: row['note'] as String?,
    plannedPlanId: row['planned_plan_id'] as String?,
    plannedDueOn: switch (row['planned_due_on']) {
      final String due => parseDay(due),
      _ => null,
    },
  );

  String _timestamp() => _now().toUtc().toIso8601String();
}

/// Whether a payment is to the account it comes from.
enum _Itself { no, possibly, certainly }

class _Attempt {
  const _Attempt({
    required this.id,
    required this.number,
    required this.rail,
    required this.outcome,
    required this.providerReference,
    required this.startedAt,
    this.details,
  });

  final String id;
  final int number;
  final String rail;
  final SendOutcome? outcome;
  final String? providerReference;
  final DateTime startedAt;
  final String? details;
}
