import '../fx/rate_book.dart';
import '../ledger/currency.dart';
import '../ledger/ledger_types.dart';
import '../planned/due_dates.dart';
import 'goal_types.dart';

/// How old an exchange rate may be before loans in several currencies aren't
/// added up with it.
const Duration debtRateMaxAge = Duration(days: 7);

/// Loans the person is paying off.
class DebtGoal {
  const DebtGoal({
    required this.id,
    required this.name,
    required this.status,
    required this.createdAt,
    this.targetOn,
    this.completedAt,
    this.extraMinor,
    this.extraCurrency,
  });

  final String id;
  final String name;
  final GoalStatus status;
  final DateTime createdAt;
  final DateTime? targetOn;
  final DateTime? completedAt;

  /// What the person can pay on top of the installments, if they said.
  final int? extraMinor;
  final String? extraCurrency;
}

/// How far a loan's recorded balance can be relied on. None of them is checked
/// with the lender.
enum BalanceQuality {
  recorded('RECORDED'),
  estimated('ESTIMATED'),
  incomplete('INCOMPLETE');

  const BalanceQuality(this.wire);

  final String wire;

  static BalanceQuality fromWire(String wire) =>
      values.firstWhere((quality) => quality.wire == wire);
}

/// A loan's repayment, as a goal counts it. One corrected in full isn't here.
class DebtRepayment {
  const DebtRepayment({
    required this.transactionId,
    required this.occurredAt,
    required this.recordedAt,
    required this.paidMinor,
    this.principalMinor,
    this.isEstimated = false,
    this.isPartlyCorrected = false,
  });

  final String transactionId;
  final DateTime occurredAt;

  /// When it was counted on the loan.
  final DateTime recordedAt;

  /// Without its fee.
  final int paidMinor;

  /// Null while the split isn't known.
  final int? principalMinor;
  final bool isEstimated;

  /// Some of it came back, while its principal stays off the loan.
  final bool isPartlyCorrected;
}

/// The person saying a loan is settled with its lender.
class LoanSettlement {
  const LoanSettlement({required this.confirmedAt, required this.leftMinor});

  final DateTime confirmedAt;

  /// The recorded balance at that moment.
  final int leftMinor;
}

/// Where a loan stands in its goal. Neither a zero balance nor a closed loan
/// is settled until the person says so.
enum DebtState { outstanding, nothingLeft, closed, uncertain, settled }

/// How much of what's owed was repaid, and how sure that is.
enum DebtCertainty {
  exact,

  /// Some principal is worked out from a rate.
  about,

  /// Some repayments' split isn't known: only confirmed principal counts.
  atLeast,

  /// The balance changed in other ways, so no share is honest.
  unknown,
}

/// What one loan, or several together, owed, repaid and still owe.
class DebtFigures {
  const DebtFigures({
    required this.currency,
    required this.baselineMinor,
    required this.outstandingMinor,
    required this.paidMinor,
    required this.confirmedMinor,
    required this.estimatedMinor,
    required this.unknownMinor,
    required this.hasUnknown,
    required this.hasOther,
  });

  final String currency;
  final int baselineMinor;
  final int outstandingMinor;

  /// Repayments, without fees. Partly corrected ones aren't in it.
  final int paidMinor;

  /// Principal from the person or the lender.
  final int confirmedMinor;

  /// Principal worked out from a rate.
  final int estimatedMinor;

  /// Repayments whose split isn't known.
  final int unknownMinor;
  final bool hasUnknown;

  /// Whether the balance changed other than by these repayments, or one of
  /// them was partly corrected.
  final bool hasOther;

  DebtCertainty get certainty => hasOther
      ? DebtCertainty.unknown
      : hasUnknown
      ? DebtCertainty.atLeast
      : estimatedMinor > 0
      ? DebtCertainty.about
      : DebtCertainty.exact;

  /// What's repaid of the baseline. An estimate isn't counted beside an
  /// unknown split, so "at least" holds.
  int get repaidMinor =>
      hasUnknown ? confirmedMinor : confirmedMinor + estimatedMinor;

  /// Whole percents, so 100 only shows once all of it is repaid. Null when no
  /// percentage would be honest.
  int? get percent {
    if (certainty == DebtCertainty.unknown) return null;
    return (repaidMinor * 100 ~/ baselineMinor).clamp(0, 100);
  }

  /// These and [other], in the same currency.
  DebtFigures operator +(DebtFigures other) => DebtFigures(
    currency: currency,
    baselineMinor: baselineMinor + other.baselineMinor,
    outstandingMinor: outstandingMinor + other.outstandingMinor,
    paidMinor: paidMinor + other.paidMinor,
    confirmedMinor: confirmedMinor + other.confirmedMinor,
    estimatedMinor: estimatedMinor + other.estimatedMinor,
    unknownMinor: unknownMinor + other.unknownMinor,
    hasUnknown: hasUnknown || other.hasUnknown,
    hasOther: hasOther || other.hasOther,
  );

  /// All of it at one rate, so a rate change never looks like a repayment.
  DebtFigures convertedWith(CachedRate cached) {
    int convert(int minor) => cached.rate.convert(Money(minor, currency)).minor;
    return DebtFigures(
      currency: cached.rate.quote,
      baselineMinor: convert(baselineMinor),
      outstandingMinor: convert(outstandingMinor),
      paidMinor: convert(paidMinor),
      confirmedMinor: convert(confirmedMinor),
      estimatedMinor: convert(estimatedMinor),
      unknownMinor: convert(unknownMinor),
      hasUnknown: hasUnknown,
      hasOther: hasOther,
    );
  }
}

/// One loan in a goal, from the day it was added.
class DebtLoan {
  const DebtLoan({
    required this.id,
    required this.goalId,
    required this.loan,
    required this.baselineMinor,
    required this.baselineAt,
    required this.baselineQuality,
    this.repayments = const [],
    this.settlement,
    this.isOverdue = false,
    this.removedAt,
    this.removedLeftMinor,
  });

  final String id;
  final String goalId;
  final Loan loan;

  /// What it owed when it was added, which never changes.
  final int baselineMinor;
  final DateTime baselineAt;
  final BalanceQuality baselineQuality;

  /// All the loan's repayments, newest first, from before it was added too.
  final List<DebtRepayment> repayments;
  final LoanSettlement? settlement;

  /// Whether one of its installments is overdue.
  final bool isOverdue;

  /// When it was taken out of the goal, and what it owed then.
  final DateTime? removedAt;
  final int? removedLeftMinor;

  String get currency => loan.currency;
  int get outstandingMinor => loan.outstandingMinor;

  /// Repayments that count from when the loan was added. One made earlier that
  /// day, but recorded afterwards, wasn't in the baseline.
  List<DebtRepayment> get since => [
    for (final repayment in repayments)
      if (!repayment.occurredAt.isBefore(baselineAt) ||
          (rwandaToday(repayment.occurredAt) == rwandaToday(baselineAt) &&
              !repayment.recordedAt.isBefore(baselineAt)))
        repayment,
  ];

  BalanceQuality get quality => balanceQuality(loan, repayments);

  /// What changed the balance besides the repayments since it was added.
  int get otherMinor {
    final counted = figures;
    return baselineMinor -
        outstandingMinor -
        counted.confirmedMinor -
        counted.estimatedMinor;
  }

  DebtFigures get figures {
    var paid = 0;
    var confirmed = 0;
    var estimated = 0;
    var unknown = 0;
    var hasUnknown = false;
    var isPartly = false;
    for (final repayment in since) {
      if (repayment.isPartlyCorrected) {
        isPartly = true;
        continue;
      }
      paid += repayment.paidMinor;
      final principal = repayment.principalMinor;
      if (principal == null) {
        unknown += repayment.paidMinor;
        hasUnknown = true;
      } else if (repayment.isEstimated) {
        estimated += principal;
      } else {
        confirmed += principal;
      }
    }
    return DebtFigures(
      currency: currency,
      baselineMinor: baselineMinor,
      outstandingMinor: outstandingMinor,
      paidMinor: paid,
      confirmedMinor: confirmed,
      estimatedMinor: estimated,
      unknownMinor: unknown,
      hasUnknown: hasUnknown,
      hasOther:
          isPartly ||
          baselineMinor - outstandingMinor - confirmed - estimated != 0,
    );
  }

  bool get isSettled => settlement != null;

  /// Settled, with nothing left on record.
  bool get isFinished => isSettled && outstandingMinor <= 0;

  /// Whether something happened since it was confirmed that doesn't fit.
  bool get needsCheck {
    final confirmed = settlement;
    if (confirmed == null) return false;
    if (outstandingMinor > 0) return outstandingMinor != confirmed.leftMinor;
    // A balance brought down to nothing is what confirming it asked for.
    return confirmed.leftMinor <= 0 &&
        repayments.any((r) => r.occurredAt.isAfter(confirmed.confirmedAt));
  }

  DebtState get state => isSettled
      ? DebtState.settled
      : quality == BalanceQuality.incomplete
      ? DebtState.uncertain
      : outstandingMinor <= 0
      ? DebtState.nothingLeft
      : loan.status == LoanStatus.closed
      ? DebtState.closed
      : DebtState.outstanding;

  /// Still being paid, so it can be put in an order.
  bool get isRepaying =>
      !isSettled && loan.status == LoanStatus.active && outstandingMinor > 0;
}

/// How far [loan]'s recorded balance can be relied on, from all its repayments.
BalanceQuality balanceQuality(Loan loan, List<DebtRepayment> repayments) {
  if (loan.outstandingMinor < 0 ||
      repayments.any((r) => r.isPartlyCorrected || r.principalMinor == null)) {
    return BalanceQuality.incomplete;
  }
  return repayments.any((r) => r.isEstimated)
      ? BalanceQuality.estimated
      : BalanceQuality.recorded;
}

/// Which loan to put extra money on: the smallest first.
class Snowball {
  const Snowball({
    required this.orders,
    required this.unranked,
    required this.overdue,
  });

  /// One order, or one for each currency when they can't be compared.
  final List<List<DebtLoan>> orders;

  /// Loans whose balance has to be checked first. They could change the order.
  final List<DebtLoan> unranked;

  /// Loans with an overdue installment, which comes before any extra.
  final List<DebtLoan> overdue;

  bool get isEmpty => orders.isEmpty && unranked.isEmpty && overdue.isEmpty;

  /// The loan for extra money in [currency]: first in its order, or first of
  /// all when there's one order.
  DebtLoan? firstFor(String currency) => orders.length == 1
      ? orders.single.first
      : orders
            .where((order) => order.first.currency == currency)
            .firstOrNull
            ?.first;
}

/// A debt goal, its loans, and how far along they are.
class DebtProgress {
  const DebtProgress({
    required this.goal,
    required this.loans,
    required this.removed,
    required this.total,
    required this.missingRates,
    required this.snowball,
    this.ratesAsOf,
  });

  final DebtGoal goal;

  /// The loans in it now.
  final List<DebtLoan> loans;

  /// Loans taken out of it, newest first, which keep their baselines.
  final List<DebtLoan> removed;

  /// All its loans together: in their own currency when they share one, or
  /// else in the reporting currency. Null with no loans, or when one can't be
  /// converted.
  final DebtFigures? total;

  /// Currencies with no rate, or one that's too old.
  final List<String> missingRates;

  /// When the oldest rate in [total] applied, if any was needed.
  final DateTime? ratesAsOf;
  final Snowball snowball;

  bool get isFinished =>
      loans.isNotEmpty && loans.every((loan) => loan.isFinished);

  bool get needsCheck => loans.any((loan) => loan.needsCheck);

  bool get isUncertain =>
      loans.any((loan) => loan.state == DebtState.uncertain);
}
