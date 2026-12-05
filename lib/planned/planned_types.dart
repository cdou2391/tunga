import '../brands/brands.dart';

export '../brands/brands.dart' show PlannedType;
import 'due_dates.dart';

/// What a planned payment is for.
enum PlanKind {
  oneTime('ONE_TIME'),
  recurring('RECURRING'),
  loanInstallment('LOAN_INSTALLMENT');

  const PlanKind(this.wire);

  final String wire;

  static PlanKind fromWire(String wire) =>
      values.firstWhere((kind) => kind.wire == wire);
}

/// Whether a plan is money going out or coming in.
enum PlanDirection {
  payment('OUT'),

  /// Money expected into an account, such as a salary or a gift.
  income('IN');

  const PlanDirection(this.wire);

  final String wire;

  static PlanDirection fromWire(String wire) =>
      values.firstWhere((direction) => direction.wire == wire);
}

enum PlanStatus {
  active('ACTIVE'),
  paused('PAUSED'),
  archived('ARCHIVED');

  const PlanStatus(this.wire);

  final String wire;

  static PlanStatus fromWire(String wire) =>
      values.firstWhere((status) => status.wire == wire);
}

/// Where an occurrence stands. Only skipped, cancelled and "amount was
/// different" are the person's choice; the rest is worked out from today, the
/// due date and what's been settled.
enum OccurrenceStatus {
  upcoming,
  due,
  overdue,
  partlyPaid,
  paid,
  skipped,
  cancelled;

  /// Whether it still waits for money.
  bool get isOpen =>
      this == upcoming || this == due || this == overdue || this == partlyPaid;
}

/// A choice the person made about one occurrence.
enum OccurrenceChoice {
  skipped('SKIPPED'),
  cancelled('CANCELLED'),

  /// Settled for more or less than planned, and done.
  settledDifferent('SETTLED_DIFFERENT');

  const OccurrenceChoice(this.wire);

  final String wire;

  static OccurrenceChoice? fromWire(String? wire) =>
      values.where((choice) => choice.wire == wire).firstOrNull;
}

/// One stretch of a plan's schedule, from its first due date until the next
/// stretch starts.
class PlanSchedule {
  const PlanSchedule({
    required this.startsOn,
    required this.repeat,
    required this.amountMinor,
    this.endsOn,
    this.every = 1,
  });

  final DateTime startsOn;
  final Repeat repeat;
  final int amountMinor;
  final DateTime? endsOn;

  /// How many weeks, months or years apart: 3 months is quarterly.
  final int every;
}

/// A commitment such as rent, school fees or a subscription, or money
/// expected in, such as a salary.
class PlannedPayment {
  const PlannedPayment({
    required this.id,
    required this.kind,
    required this.title,
    required this.currency,
    required this.status,
    required this.schedules,
    required this.createdAt,
    this.beneficiaryId,
    this.categoryId,
    this.sourceAccountId,
    this.note,
    this.loanId,
    this.remindBefore,
    this.remindShowsAmount = false,
    this.direction = PlanDirection.payment,
    this.type,
    this.brandId,
    this.amountIsEstimate = false,
  });

  final String id;
  final PlanKind kind;

  /// A bill or a subscription; null for income and loan installments.
  final PlannedType? type;

  /// The brand it's for, from the brand registry, if one was chosen.
  final String? brandId;

  /// Whether the amount is only an estimate, as with a bill that varies. It
  /// still counts as what's expected.
  final bool amountIsEstimate;

  /// Out or in. For income, [sourceAccountId] is the account it comes into.
  final PlanDirection direction;
  final String title;
  final String currency;
  final PlanStatus status;

  /// Oldest first. The last one is the schedule from now on.
  final List<PlanSchedule> schedules;
  final DateTime createdAt;
  final String? beneficiaryId;
  final String? categoryId;
  final String? sourceAccountId;
  final String? note;

  /// The loan whose installments these are.
  final String? loanId;

  /// When the phone reminds about each due date, or null for never.
  final RemindBefore? remindBefore;

  /// Whether the reminder shows the amount. Off, it only says what's due.
  final bool remindShowsAmount;

  PlanSchedule get schedule => schedules.last;

  bool get isIncome => direction == PlanDirection.income;
}

/// One due date of a plan.
class Occurrence {
  const Occurrence({
    required this.planId,
    required this.dueOn,
    required this.expectedMinor,
    required this.settledMinor,
    required this.currency,
    required this.status,
    this.choice,
    this.isIncome = false,
  });

  final String planId;

  /// Money expected in rather than paid out.
  final bool isIncome;
  final DateTime dueOn;
  final int expectedMinor;

  /// From transactions that still count; a reversed one doesn't.
  final int settledMinor;
  final String currency;
  final OccurrenceStatus status;
  final OccurrenceChoice? choice;

  int get remainingMinor => status.isOpen
      ? (expectedMinor - settledMinor).clamp(0, expectedMinor)
      : 0;
}

/// A posted transaction counted towards an occurrence.
class Settlement {
  const Settlement({
    required this.planId,
    required this.dueOn,
    required this.transactionId,
    required this.amountMinor,
    required this.currency,
  });

  final String planId;
  final DateTime dueOn;
  final String transactionId;
  final int amountMinor;
  final String currency;
}

/// A settlement with when its transaction happened, for looking back at a
/// month: whether an occurrence was paid by then, or later.
class DatedSettlement {
  const DatedSettlement({
    required this.planId,
    required this.dueOn,
    required this.transactionId,
    required this.amountMinor,
    required this.currency,
    required this.occurredAt,
    required this.isReversed,
  });

  final String planId;
  final DateTime dueOn;
  final String transactionId;
  final int amountMinor;
  final String currency;

  /// When the transaction that paid it happened.
  final DateTime occurredAt;

  /// The transaction was reversed since, so it no longer pays anything.
  final bool isReversed;
}

enum PlannedErrorCode {
  invalidTitle,
  invalidAmount,
  invalidSchedule,
  notFound,
  notOpen,
  overAllocated,
  invalidTransaction,
}

class PlannedException implements Exception {
  const PlannedException(this.code, this.message);

  final PlannedErrorCode code;
  final String message;

  @override
  String toString() => message;
}

/// A posted transaction that could have paid an occurrence.
class LinkCandidate {
  const LinkCandidate({
    required this.transactionId,
    required this.availableMinor,
    required this.occurredAt,
    required this.isSamePerson,
  });

  final String transactionId;

  /// How much of it isn't counted towards any occurrence yet.
  final int availableMinor;
  final DateTime occurredAt;

  /// Paid to the plan's beneficiary.
  final bool isSamePerson;
}

/// A transaction recorded from a text that looks like it paid an occurrence.
class PlanSuggestion {
  const PlanSuggestion({
    required this.transactionId,
    required this.planId,
    required this.dueOn,
    required this.amountMinor,
  });

  final String transactionId;
  final String planId;
  final DateTime dueOn;

  /// What the transaction paid, without its fee.
  final int amountMinor;
}

/// A settlement tunga made by itself, and what else it changed.
class AutoLink {
  const AutoLink({
    required this.planId,
    required this.dueOn,
    required this.transactionId,
    this.categoryBefore,
    this.categorySet,
    this.repaysLoan = false,
  });

  final String planId;
  final DateTime dueOn;
  final String transactionId;

  /// The transaction's category before, and the one it was given, if it was
  /// given one.
  final String? categoryBefore;
  final String? categorySet;

  /// Whether linking it also counted it on the plan's loan.
  final bool repaysLoan;
}

/// How long before a due date the phone reminds about it.
enum RemindBefore {
  onTheDay(0),
  oneDay(1),
  threeDays(3);

  const RemindBefore(this.days);

  final int days;

  static RemindBefore? fromDays(int? days) =>
      values.where((before) => before.days == days).firstOrNull;
}
