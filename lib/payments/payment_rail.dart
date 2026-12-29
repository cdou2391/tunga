import '../beneficiaries/beneficiary_types.dart';
import 'payment_status.dart';

/// What someone wants to pay, before any way of paying is chosen.
class PaymentRequest {
  const PaymentRequest({
    required this.sourceAccountId,
    required this.destinationKind,
    required this.destinationIdentifier,
    required this.amountMinor,
    this.beneficiaryId,
    this.recipientName,
    this.destinationProvider,
    this.destinationAccountId,
    this.knownFeeMinor,
    this.categoryId,
    this.note,
    this.plannedPlanId,
    this.plannedDueOn,
  });

  final String sourceAccountId;
  final DestinationKind destinationKind;

  /// The destination in its stored form.
  final String destinationIdentifier;
  final int amountMinor;
  final String? beneficiaryId;
  final String? recipientName;

  /// Who holds the destination, such as a bank, when that's known. It's only
  /// for showing the person, and isn't saved with the payment.
  final String? destinationProvider;

  /// Set when the destination is the person's own account, which makes the
  /// payment a transfer rather than spending.
  final String? destinationAccountId;
  final int? knownFeeMinor;
  final String? categoryId;
  final String? note;

  /// The planned payment, and the day it's due, that this pays.
  final String? plannedPlanId;
  final DateTime? plannedDueOn;

  /// This same payment, put under [id].
  PaymentRequest withCategory(String id) => PaymentRequest(
    sourceAccountId: sourceAccountId,
    destinationKind: destinationKind,
    destinationIdentifier: destinationIdentifier,
    amountMinor: amountMinor,
    beneficiaryId: beneficiaryId,
    recipientName: recipientName,
    destinationProvider: destinationProvider,
    destinationAccountId: destinationAccountId,
    knownFeeMinor: knownFeeMinor,
    categoryId: id,
    note: note,
    plannedPlanId: plannedPlanId,
    plannedDueOn: plannedDueOn,
  );
}

/// A payment someone has confirmed.
class PaymentIntent {
  const PaymentIntent({
    required this.id,
    required this.reference,
    required this.status,
    required this.provider,
    required this.sourceAccountId,
    required this.destinationKind,
    required this.destinationIdentifier,
    required this.amountMinor,
    required this.currency,
    required this.createdAt,
    this.beneficiaryId,
    this.recipientName,
    this.destinationAccountId,
    this.knownFeeMinor,
    this.categoryId,
    this.note,
    this.plannedPlanId,
    this.plannedDueOn,
  });

  final String id;

  /// The short reference a person sees. Every attempt keeps the same one.
  final String reference;
  final PaymentStatus status;
  final String provider;
  final String sourceAccountId;
  final DestinationKind destinationKind;
  final String destinationIdentifier;
  final int amountMinor;
  final String currency;
  final DateTime createdAt;
  final String? beneficiaryId;
  final String? recipientName;
  final String? destinationAccountId;
  final int? knownFeeMinor;
  final String? categoryId;
  final String? note;
  final String? plannedPlanId;
  final DateTime? plannedDueOn;
}

/// Whether a rail can make a payment, and why not if it can't.
class RailEligibility {
  const RailEligibility.yes() : canPay = true, reason = null;

  const RailEligibility.no(String this.reason) : canPay = false;

  final bool canPay;
  final String? reason;
}

/// What a rail knows right after trying to send a payment.
enum SendOutcome {
  /// It began, and only something later can say how it ended, as with USSD.
  started('STARTED'),

  /// The provider took it and gave a reference, but hasn't finished it.
  accepted('ACCEPTED'),

  /// It certainly didn't go, so no money moved.
  failed('FAILED'),

  /// The money may have moved, as when an API call times out. This isn't
  /// [failed], so it must never be treated as safe to retry without checking.
  unknown('UNKNOWN');

  const SendOutcome(this.wire);

  final String wire;

  static SendOutcome? fromWire(String? wire) =>
      wire == null ? null : values.firstWhere((value) => value.wire == wire);
}

class SendResult {
  const SendResult(this.outcome, {this.providerReference, this.details});

  final SendOutcome outcome;
  final String? providerReference;

  /// Anything else this rail wants kept with the attempt. Never a secret.
  final String? details;
}

/// How a provider says a payment ended.
enum ProviderState { pending, completed, failed }

class ProviderUpdate {
  const ProviderUpdate(this.state, {this.providerReference, this.occurredAt});

  final ProviderState state;
  final String? providerReference;
  final DateTime? occurredAt;
}

/// The facts a rail read from a provider's message, such as an SMS. The message
/// itself is never kept.
class RailMessage {
  const RailMessage({
    required this.state,
    required this.amountMinor,
    required this.occurredAt,
    this.destinationIdentifier,
    this.destinationBank,
    this.recipientName,
    this.isAirtime = false,
    this.isTax = false,
    this.providerReference,
    this.feeMinor,
    this.sourceIdentifier,
    this.isDayOnly = false,
    this.fromProvider,
  });

  final ProviderState state;
  final int amountMinor;

  /// The number or code paid. A provider's message about a bank payment
  /// doesn't give the account number, so that has [destinationBank] and
  /// [recipientName] instead.
  final String? destinationIdentifier;
  final String? destinationBank;
  final String? recipientName;

  /// Whether it's about buying airtime. It doesn't say for which number.
  final bool isAirtime;

  /// Whether it's about paying Rwanda Revenue. RRA decides the amount, so it
  /// may not be the one typed.
  final bool isTax;
  final DateTime occurredAt;
  final String? providerReference;

  /// What the provider says it charged, when the message says.
  final int? feeMinor;

  /// The account the money left, often only its last digits, when the message
  /// says. A payment from another account isn't this one.
  final String? sourceIdentifier;

  /// The message gives the day but not the time, so [occurredAt] is only the
  /// day.
  final bool isDayOnly;

  /// The wallet provider the money left, when only one could have sent this
  /// message. A payment from another provider isn't this one.
  final String? fromProvider;
}

/// What the person is told about a way of paying, in its own words. These are
/// for USSD; a rail that pays another way says how.
class RailWords {
  const RailWords({
    this.notStarted = 'Not dialled yet',
    this.finish =
        'Enter your PIN in the {provider} prompt to complete the '
        'payment.',
    this.again = 'Dial again',
    this.againTitle = 'Dial again?',
    this.againConfirm = 'It didn\'t go, dial again',
    this.resend = 'Resend request',
    this.couldNotStart = 'If tunga couldn\'t dial, allow the Phone permission.',
    this.noMessage =
        'Make sure your {provider} number is active and try '
        'again.',
    this.confirm = 'Pay {total}',
    this.beforeConfirm = 'Your phone will dial {code}.',
  });

  /// The review screen's button, and what it says above it. `{total}` is
  /// what's paid with the fee, and `{code}` the code the rail dials.
  final String confirm;
  final String beforeConfirm;

  /// Before the payment has been handed over.
  final String notStarted;

  /// What the person does next to finish it, while tunga waits for the
  /// provider's message.
  final String finish;

  /// Sending it again, and the question before that when it may have gone.
  final String again;
  final String againTitle;
  final String againConfirm;

  /// Sending it again while still waiting for the provider's message.
  final String resend;

  /// When it certainly didn't start, why that might be.
  final String couldNotStart;

  /// When the provider's message doesn't come.
  final String noMessage;

  /// [text] with the provider's name in it.
  static String fill(String text, String provider) =>
      text.replaceAll('{provider}', provider);
}

/// What a payment would do, before anything is saved or sent.
class PaymentPreview {
  const PaymentPreview({
    required this.provider,
    required this.currency,
    required this.method,
    this.action,
    this.feeMinor,
    this.words = const RailWords(),
    this.maySourceItself,
  });

  /// When the recipient's number ends in the digits saved for the account
  /// paying, so it may be that same account: those digits, such as `7325`.
  /// Only the last digits are known, so it may be someone else's; the person
  /// says. When the whole number is known to match, there's no preview: the
  /// payment is refused.
  final String? maySourceItself;

  /// How the rail's way of paying is described.
  final RailWords words;

  final String provider;
  final String currency;

  /// How the money moves, such as `MTN MoMo via USSD`.
  final String method;

  /// What the rail will do, such as the USSD code it will dial.
  final String? action;

  /// What the provider will charge, or null if that isn't known.
  final int? feeMinor;
}

/// One way of moving money, such as USSD or a provider's API.
///
/// A rail only talks to the outside world. It never touches the ledger or the
/// database, so a new rail can't break the accounting rules: the
/// [PaymentOrchestrator][] owns everything else.
abstract class PaymentRail {
  const PaymentRail();

  /// Stored with each attempt, so it must never change.
  String get id;

  /// Whether this rail can make the payment.
  RailEligibility check(
    PaymentRequest request, {
    required String provider,
    required String currency,
  });

  /// How this rail moves the money, in words a person understands.
  String describeMethod(String provider, PaymentRequest request) => provider;

  /// What this rail will do, in words a person can check before confirming.
  String? describeAction(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) => null;

  /// What the provider will charge on top of the amount, or null if this rail
  /// can't say. Zero means there's certainly no fee.
  int? feeFor(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) => null;

  /// Tries to send the payment. A rail that isn't sure must report
  /// [SendOutcome.unknown], and anything it throws is treated the same way.
  Future<SendResult> send(PaymentIntent intent, {required int attemptNumber});

  /// Whether [checkStatus] can answer. A rail that can't relies on the person's
  /// report or a message.
  bool get canCheckStatus => false;

  /// How the provider says this payment is going, if it can say.
  Future<ProviderUpdate?> checkStatus(
    PaymentIntent intent, {
    String? providerReference,
  }) async => null;

  /// The facts in a provider's message, or null if this isn't one.
  RailMessage? readMessage(String message) => null;

  /// Whether the provider's message about [intent] is one this rail can read.
  bool readsMessageAbout(PaymentIntent intent) => false;

  /// What the person is told about paying this way.
  RailWords get words => const RailWords();

  /// What the person is told about paying [kind] this way.
  RailWords wordsFor(DestinationKind kind) => words;

  /// Why an attempt certainly didn't start, from the [SendResult.details] this
  /// rail kept with it, or null to say what [words] say.
  String? whyNotStarted(String? details) => null;
}

/// The available rails, in the order they are preferred.
class RailRegistry {
  const RailRegistry(this.rails);

  final List<PaymentRail> rails;

  /// The rail to use: the first that can make this payment. It throws with the
  /// reason from the first rail if none can.
  PaymentRail choose(
    PaymentRequest request, {
    required String provider,
    required String currency,
  }) {
    String? firstReason;
    for (final rail in rails) {
      final answer = rail.check(
        request,
        provider: provider,
        currency: currency,
      );
      if (answer.canPay) return rail;
      firstReason ??= answer.reason;
    }
    throw PaymentException(
      PaymentErrorCode.noEligibleRail,
      firstReason ?? 'tunga can\'t make this payment yet.',
    );
  }

  PaymentRail? byId(String id) {
    for (final rail in rails) {
      if (rail.id == id) return rail;
    }
    return null;
  }
}
