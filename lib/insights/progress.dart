import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../planned/due_dates.dart';
import '../planned/planned_types.dart';
import 'money_figures.dart';
import 'month_bounds.dart';

/// How many month ends the net worth history shows, this month included.
const int progressMonths = 12;

/// Net worth at one month's end, or now for this month.
class NetWorthPoint {
  const NetWorthPoint({required this.month, required this.minor});

  /// The month's first day.
  final DateTime month;

  /// In the reporting currency. Null when a rate is missing.
  final int? minor;
}

/// One active loan's progress.
class LoanProgress {
  const LoanProgress({
    required this.name,
    required this.left,
    required this.repaidShare,
    required this.paidOffBy,
  });

  final String name;
  final Money left;

  /// From 0 to 1, when the original amount is known.
  final double? repaidShare;

  /// The month of the last installment at the current schedule, when it has
  /// a monthly one.
  final DateTime? paidOffBy;
}

/// Something paid every month: a plan, or a payee paid that way without one.
class RecurringCost {
  const RecurringCost({
    required this.name,
    required this.monthlyMinor,
    required this.isPlanned,
    this.repeat,
  });

  final String name;

  /// What it comes to in a month, in the reporting currency.
  final int monthlyMinor;

  /// Whether it's a planned payment. Otherwise it was spotted in the records.
  final bool isPlanned;
  final Repeat? repeat;
}

/// The long view: net worth over the months, loans, and what's paid every
/// month.
class Progress {
  const Progress({
    required this.currency,
    required this.netWorth,
    required this.loans,
    required this.recurring,
    required this.recurringMissing,
  });

  final String currency;

  /// Oldest first, ending now. Never before the person's first records, so
  /// it can be shorter than the span asked for.
  final List<NetWorthPoint> netWorth;
  final List<LoanProgress> loans;

  /// Planned first, then spotted; biggest first in each.
  final List<RecurringCost> recurring;

  /// Rates needed for recurring plans or potentially recurring payees. Their
  /// costs cannot be included in [recurring] until conversion is possible.
  final Set<String> recurringMissing;

  bool get isRecurringComplete => recurringMissing.isEmpty;

  NetWorthPoint? get latest => netWorth.lastOrNull;

  /// How much net worth moved since the first point, when both are known.
  int? get change {
    final first = netWorth.firstOrNull?.minor;
    final last = latest?.minor;
    return first == null || last == null || netWorth.length < 2
        ? null
        : last - first;
  }

  /// Null instead of a partial total when any recurring costs lack rates.
  int? get recurringMonthly => isRecurringComplete
      ? recurring.fold<int>(0, (sum, cost) => sum + cost.monthlyMinor)
      : null;
}

/// A payee counts as paid every month when paid in at least this many of
/// the last [_recurringLookback] whole months.
const int _recurringMonthsPaid = 3;
const int _recurringLookback = 4;

/// How far a month's amount may be from the usual one and still be the same
/// cost.
const double _recurringSpread = 0.2;

/// Works out [Progress] from [ledger], up to [now], over the last [months]
/// month ends.
Progress loadProgress({
  required Ledger ledger,
  required DateTime now,
  required String currency,
  required DateTime? firstTransactionAt,
  int months = progressMonths,
}) {
  final rates = ledger.rates;
  final current = monthBounds(now).from;
  final first = firstTransactionAt?.toLocal();
  final firstMonth = first == null ? current : monthBounds(first).from;
  var start = DateTime(current.year, current.month - (months - 1));
  if (start.isBefore(firstMonth)) start = firstMonth;

  int? inCurrency(Map<String, int> amounts, DateTime at) {
    var total = 0;
    for (final MapEntry(key: code, value: minor) in amounts.entries) {
      if (code == currency) {
        total += minor;
        continue;
      }
      if (minor == 0) continue;
      // Before rates were first fetched, the oldest one is the nearest there
      // is, rather than leaving the month out.
      final rate =
          rates.asOf(code, currency, at) ?? rates.earliest(code, currency);
      if (rate == null) return null;
      total += rate.rate.convert(Money(minor, code)).minor;
    }
    return total;
  }

  final netWorth = <NetWorthPoint>[];
  for (
    var month = start;
    !month.isAfter(current);
    month = DateTime(month.year, month.month + 1)
  ) {
    // Now is Home's own net worth, so the two never differ.
    final isNow = month == current;
    final until = isNow ? now : monthBounds(month).until;
    netWorth.add(
      NetWorthPoint(
        month: month,
        minor: inCurrency(
          isNow ? ledger.netWorth() : ledger.netWorthAt(until),
          until,
        ),
      ),
    );
  }

  final loans = <LoanProgress>[];
  for (final loan in ledger.loans()) {
    final original = loan.originalMinor;
    DateTime? paidOffBy;
    final plan = ledger.loanPlan(loan.id);
    final schedule = plan?.schedule;
    if (plan != null &&
        schedule != null &&
        schedule.repeat == Repeat.monthly &&
        schedule.amountMinor > 0 &&
        loan.outstandingMinor > 0) {
      final next = ledger.plans
          .occurrences(
            from: plan.schedules.first.startsOn,
            to: ledger.plans.today.add(const Duration(days: 400)),
            planId: plan.id,
          )
          .where((occurrence) => occurrence.status.isOpen)
          .firstOrNull;
      if (next != null) {
        final count =
            (loan.outstandingMinor + schedule.amountMinor - 1) ~/
            schedule.amountMinor;
        paidOffBy = DateTime(next.dueOn.year, next.dueOn.month + count - 1);
      }
    }
    loans.add(
      LoanProgress(
        name: loan.name,
        left: Money(loan.outstandingMinor, loan.currency),
        repaidShare: original == null || original <= 0
            ? null
            : ((original - loan.outstandingMinor) / original).clamp(0.0, 1.0),
        paidOffBy: paidOffBy,
      ),
    );
  }

  // Planned costs that repeat, in a month's terms.
  final planned = <RecurringCost>[];
  final recurringMissing = <String>{};
  final plannedNames = <String>{};
  final plannedBeneficiaries = <String>{};
  for (final plan in ledger.plans.plans()) {
    if (plan.status != PlanStatus.active ||
        plan.isIncome ||
        plan.loanId != null) {
      continue;
    }
    plannedNames.add(plan.title.trim().toLowerCase());
    if (plan.beneficiaryId case final id?) plannedBeneficiaries.add(id);
    final schedule = plan.schedule;
    final factor = switch (schedule.repeat) {
      Repeat.once => null,
      Repeat.weekly => (52, 12),
      Repeat.monthly => (1, 1),
      Repeat.yearly => (1, 12),
    };
    if (factor == null) continue;
    final int monthly;
    if (plan.currency == currency) {
      monthly = schedule.amountMinor * factor.$1 ~/ factor.$2;
    } else {
      final rate = rates.latest(plan.currency, currency);
      if (rate == null) {
        recurringMissing.add(plan.currency);
        continue;
      }
      // Apply the monthly fraction and FX rate together, before rounding.
      monthly = rate.rate
          .convertScaled(
            Money(schedule.amountMinor, plan.currency),
            numerator: factor.$1,
            denominator: factor.$2,
          )
          .minor;
    }
    planned.add(
      RecurringCost(
        name: plan.title,
        monthlyMinor: monthly,
        isPlanned: true,
        repeat: schedule.repeat,
      ),
    );
  }
  planned.sort((a, b) => b.monthlyMinor.compareTo(a.monthlyMinor));

  // Payees paid about the same each month without a plan.
  final spotted = <RecurringCost>[];
  final lastWhole = DateTime(current.year, current.month - 1);
  final lookbackStart = DateTime(
    lastWhole.year,
    lastWhole.month - (_recurringLookback - 1),
  );
  if (first != null && !first.isAfter(lookbackStart)) {
    final links = ledger.moneyLinks();
    final settled = ledger.plannedSettlementTransactions();
    final until = monthBounds(lastWhole).until;
    final beneficiaries = ledger.beneficiariesBetween(lookbackStart, until);
    final figures = MoneyFigures.of(
      ledger.activities(from: lookbackStart, until: until),
      links,
    );
    final byPayee = <String, Map<DateTime, int>>{};
    final paidMonths = <String, Set<DateTime>>{};
    final missingByPayee = <String, Set<String>>{};
    final names = <String, String>{};
    final skipped = <String>{};
    for (final part in figures.parts) {
      if (part.figure != MoneyFigure.spent ||
          part.isFee ||
          part.amount.minor == 0) {
        continue;
      }
      final saved = beneficiaries[part.transactionId];
      final name = part.counterpartyName?.trim();
      final key = saved != null
          ? 'beneficiary:${saved.id}'
          : name == null || name.isEmpty
          ? null
          : 'name:$name';
      if (key == null) continue;
      final shown = saved?.name ?? name!;
      // Already a plan, or paid towards one.
      if (settled.contains(part.transactionId) ||
          (saved != null && plannedBeneficiaries.contains(saved.id)) ||
          plannedNames.contains(shown.toLowerCase())) {
        skipped.add(key);
        continue;
      }
      final local = part.occurredAt.toLocal();
      final month = DateTime(local.year, local.month);
      final months = byPayee[key] ??= {};
      names[key] = shown;
      if (part.amount.minor > 0) {
        (paidMonths[key] ??= {}).add(month);
      }
      final value = partInCurrency(part, currency, rates);
      if (value == null) {
        (missingByPayee[key] ??= {}).add(part.amount.currency);
        continue;
      }
      months[month] = (months[month] ?? 0) + value;
    }
    for (final MapEntry(key: key, value: months) in byPayee.entries) {
      if (skipped.contains(key)) continue;
      if (missingByPayee[key] case final missing?) {
        if ((paidMonths[key]?.length ?? 0) >= _recurringMonthsPaid) {
          recurringMissing.addAll(missing);
        }
        // Even three convertible months must not manufacture a steady cost
        // by silently omitting an unconvertible payment from the same payee.
        continue;
      }
      final amounts = months.values.where((amount) => amount > 0).toList()
        ..sort();
      if (amounts.length < _recurringMonthsPaid) continue;
      final usual = amounts[amounts.length ~/ 2];
      final steady = amounts.every(
        (amount) => (amount - usual).abs() <= usual * _recurringSpread,
      );
      if (!steady) continue;
      spotted.add(
        RecurringCost(name: names[key]!, monthlyMinor: usual, isPlanned: false),
      );
    }
    spotted.sort((a, b) => b.monthlyMinor.compareTo(a.monthlyMinor));
  }

  return Progress(
    currency: currency,
    netWorth: netWorth,
    loans: loans,
    recurring: [...planned, ...spotted],
    recurringMissing: recurringMissing,
  );
}
