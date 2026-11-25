import '../ledger/ledger_types.dart';

enum GoalStatus {
  active('ACTIVE'),
  paused('PAUSED'),
  completed('COMPLETED'),
  archived('ARCHIVED');

  const GoalStatus(this.wire);

  final String wire;

  static GoalStatus fromWire(String wire) =>
      values.firstWhere((status) => status.wire == wire);
}

/// What happened to money reserved for a goal.
enum GoalEventKind {
  allocate('ALLOCATE'),
  release('RELEASE'),
  move('MOVE'),
  use('USE'),
  undoUse('UNDO_USE');

  const GoalEventKind(this.wire);

  final String wire;

  static GoalEventKind fromWire(String wire) =>
      values.firstWhere((kind) => kind.wire == wire);
}

enum GoalErrorCode {
  nameRequired,
  invalidAmount,
  notFound,
  wrongStatus,
  currencyFixed,
  accountNotEligible,
  currencyMismatch,
  sameAccount,
  notEnoughAvailable,
  notEnoughReserved,
  stillReserved,
  targetNotReached,
  paymentNotEligible,
  paymentAlreadyCounted,
  cannotUndo,
  loanRequired,
  loanNotEligible,
  loanInAnotherGoal,
}

/// Messages never hold an amount, so they can show while amounts are hidden.
class GoalException implements Exception {
  const GoalException(this.code, this.message);

  final GoalErrorCode code;
  final String message;

  @override
  String toString() => 'GoalException(${code.name}): $message';
}

/// Something the person is saving toward.
class Goal {
  const Goal({
    required this.id,
    required this.name,
    required this.currency,
    required this.targetMinor,
    required this.status,
    required this.createdAt,
    this.targetOn,
    this.completedAt,
  });

  final String id;
  final String name;
  final String currency;
  final int targetMinor;
  final DateTime? targetOn;
  final GoalStatus status;
  final DateTime? completedAt;
  final DateTime createdAt;
}

/// One change to what's reserved for a goal in one account.
class GoalEvent {
  const GoalEvent({
    required this.operationId,
    required this.goalId,
    required this.accountId,
    required this.kind,
    required this.amountMinor,
    required this.createdAt,
    this.otherAccountId,
    this.note,
  });

  final String operationId;
  final String goalId;
  final String accountId;
  final GoalEventKind kind;

  /// Up when money is reserved, down when it's released, moved out or used.
  final int amountMinor;

  /// For a move, the account on its other side.
  final String? otherAccountId;
  final String? note;
  final DateTime createdAt;
}

/// Reserved money the person said was spent on its goal.
class GoalUsage {
  const GoalUsage({
    required this.operationId,
    required this.goalId,
    required this.accountId,
    required this.amountMinor,
    required this.createdAt,
    required this.isUndone,
    this.note,
    this.transactionId,
    this.paidMinor = 0,
    this.returnedMinor = 0,
  });

  final String operationId;
  final String goalId;
  final String accountId;

  /// What was taken off the reservation.
  final int amountMinor;
  final DateTime createdAt;
  final bool isUndone;
  final String? note;

  /// The payment it was spent with, when one is linked. Without one, it's what
  /// the person says.
  final String? transactionId;

  /// What the linked payment took from the account, and what came back of it.
  final int paidMinor;
  final int returnedMinor;

  bool get isLinked => transactionId != null;

  /// What counts as used: no more than what's left of its payment.
  int get countedMinor {
    if (isUndone) return 0;
    if (!isLinked) return amountMinor;
    final kept = paidMinor - returnedMinor;
    if (kept <= 0) return 0;
    return kept < amountMinor ? kept : amountMinor;
  }

  /// Whether some of its payment was refunded or reversed.
  bool get isReturned => !isUndone && isLinked && returnedMinor > 0;
}

/// The account types that can hold money for a goal.
const Set<TrackedAccountType> goalAccountTypes = {
  TrackedAccountType.bank,
  TrackedAccountType.cash,
  TrackedAccountType.mobileWallet,
  TrackedAccountType.prepaidCard,
  TrackedAccountType.savings,
};

/// Why an account can't back a goal.
enum GoalAccountIssue { archived, leftOut, unsupported }

GoalAccountIssue? goalAccountIssue(TrackedAccount account) => account.isArchived
    ? GoalAccountIssue.archived
    : !account.countsInNetWorth
    ? GoalAccountIssue.leftOut
    : !goalAccountTypes.contains(account.type)
    ? GoalAccountIssue.unsupported
    : null;

/// From the least to the most something can be: one amount, unless a shortfall
/// shared between goals leaves it uncertain.
class MinorRange {
  const MinorRange(this.min, this.max);
  const MinorRange.exactly(int minor) : min = minor, max = minor;

  final int min;
  final int max;

  bool get isExact => min == max;

  MinorRange operator +(MinorRange other) =>
      MinorRange(min + other.min, max + other.max);

  @override
  bool operator ==(Object other) =>
      other is MinorRange && other.min == min && other.max == max;

  @override
  int get hashCode => Object.hash(min, max);

  @override
  String toString() => isExact ? '$min' : '$min–$max';
}

/// What one account holds against everything reserved in it. The recorded
/// balance, what's reserved, what backs it, and what's free are all different.
class AccountFunding {
  const AccountFunding({required this.account, required this.reservedMinor});

  final TrackedAccount account;

  /// Reserved here for every goal, whatever its status.
  final int reservedMinor;

  String get accountId => account.id;

  GoalAccountIssue? get issue => goalAccountIssue(account);
  bool get isEligible => issue == null;

  /// The balance as recorded, which goals never change.
  int get balanceMinor => account.balanceMinor;

  /// What can back goals: nothing when the account isn't eligible or is
  /// overdrawn.
  int get usableMinor =>
      isEligible && account.balanceMinor > 0 ? account.balanceMinor : 0;

  /// The part of [reservedMinor] the balance covers.
  int get backedMinor =>
      reservedMinor < usableMinor ? reservedMinor : usableMinor;

  /// How much more is reserved than the account can back. It belongs to the
  /// account, not to one of its goals.
  int get shortfallMinor => reservedMinor - backedMinor;

  /// What's free to reserve.
  int get unallocatedMinor => usableMinor - backedMinor;
}

/// What one goal has reserved in one account.
class GoalAllocation {
  const GoalAllocation({
    required this.funding,
    required this.reservedMinor,
    required this.backed,
  });

  final AccountFunding funding;
  final int reservedMinor;
  final MinorRange backed;

  TrackedAccount get account => funding.account;

  /// Whether other goals have money reserved in the same account.
  bool get isShared => funding.reservedMinor > reservedMinor;

  bool get needsAttention => funding.shortfallMinor > 0 || !funding.isEligible;
}

/// A goal, and how far along it is.
class GoalProgress {
  const GoalProgress({
    required this.goal,
    required this.allocations,
    required this.usages,
  });

  final Goal goal;

  /// Only accounts with something reserved.
  final List<GoalAllocation> allocations;

  /// Newest first, undone ones too.
  final List<GoalUsage> usages;

  int get reservedMinor =>
      allocations.fold(0, (sum, a) => sum + a.reservedMinor);

  MinorRange get backed =>
      allocations.fold(const MinorRange.exactly(0), (sum, a) => sum + a.backed);

  int get usedMinor => usages.fold(0, (sum, u) => sum + u.countedMinor);

  /// Backed and used money.
  MinorRange get progress => backed + MinorRange.exactly(usedMinor);

  MinorRange get remaining {
    int left(int minor) =>
        minor >= goal.targetMinor ? 0 : goal.targetMinor - minor;
    return MinorRange(left(progress.max), left(progress.min));
  }

  /// Whole percents, so 100 only shows once the target is really reached.
  MinorRange get percent {
    int of(int minor) {
      final share = minor * 100 ~/ goal.targetMinor;
      return share > 100 ? 100 : share;
    }

    return MinorRange(of(progress.min), of(progress.max));
  }

  bool get isTargetReached => progress.min >= goal.targetMinor;

  /// Whether a shared shortfall leaves the progress uncertain.
  bool get isUncertain => !progress.isExact;

  bool get isUnderfunded =>
      allocations.any((a) => a.funding.shortfallMinor > 0);

  bool get needsAttention =>
      allocations.any((a) => a.needsAttention) ||
      usages.any((usage) => usage.isReturned);
}

/// A payment that could be what reserved money was spent on.
class GoalPayment {
  const GoalPayment({
    required this.transactionId,
    required this.occurredAt,
    required this.paidMinor,
    this.counterpartyName,
    this.description,
  });

  final String transactionId;
  final DateTime occurredAt;

  /// What left the account, with its fee.
  final int paidMinor;
  final String? counterpartyName;
  final String? description;
}
