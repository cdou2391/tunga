import '../fx/consolidated_total.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../planned/due_dates.dart';
import '../planned/planned_types.dart';
import 'month_bounds.dart';

/// The accounts whose recorded balances can pay what's due: wallets, bank
/// accounts, cash and prepaid cards that count in net worth.
const Set<TrackedAccountType> spendableTypes = {
  TrackedAccountType.mobileWallet,
  TrackedAccountType.bank,
  TrackedAccountType.cash,
  TrackedAccountType.prepaidCard,
};

/// How a past month's occurrence turned out, as far as the records show.
enum DueOutcome {
  paidByMonthEnd('Paid'),
  paidLater('Paid later'),
  partlyPaid('Partly paid'),
  skipped('Skipped'),
  cancelled('Cancelled'),
  unpaid('Unpaid');

  const DueOutcome(this.label);

  final String label;
}

/// One occurrence of a past month, and how it turned out.
class PastDue {
  const PastDue({
    required this.occurrence,
    required this.title,
    required this.outcome,
    this.paidOn,
  });

  final Occurrence occurrence;
  final String title;
  final DueOutcome outcome;

  /// For [DueOutcome.paidLater], when the last payment towards it happened.
  final DateTime? paidOn;

  /// What's still to pay on it.
  int get remainingMinor => switch (outcome) {
    DueOutcome.partlyPaid || DueOutcome.unpaid => occurrence.remainingMinor,
    _ => 0,
  };
}

/// What's still due in the current month, against recorded balances, and
/// the income expected in it.
class CurrentDue {
  const CurrentDue({
    required this.dueThisMonth,
    required this.overdue,
    required this.next,
    required this.owed,
    required this.recorded,
    this.expected = const [],
    this.expectedTotal,
    this.coveredOnce,
    this.shortWithIncomeMinor = 0,
  });

  /// Open income occurrences expected from the 1st to the month's end.
  final List<Occurrence> expected;

  /// What's still to come on [expected], in the reporting currency, or null
  /// with nothing expected.
  final ConsolidatedTotal? expectedTotal;

  /// When recorded balances alone fall short but income expected in time
  /// covers what's due: the last of that income needed.
  final Occurrence? coveredOnce;

  /// How far what's due goes past recorded balances and expected income,
  /// counting each income only from the day it's expected.
  final int shortWithIncomeMinor;

  /// Whether expected income can be weighed against what's due.
  bool get canCompareWithIncome =>
      canCompare && expected.isNotEmpty && (expectedTotal?.isComplete ?? false);

  /// Open occurrences due from the 1st to the month's end.
  final List<Occurrence> dueThisMonth;

  /// Open occurrences due before the month.
  final List<Occurrence> overdue;

  /// The next occurrence still waiting for money, due today or later.
  final Occurrence? next;

  /// What's left on [dueThisMonth] and [overdue], in the reporting currency
  /// at today's rates.
  final ConsolidatedTotal owed;

  /// Recorded balances of [spendableTypes] accounts, in the same currency.
  /// Recorded in Ranga, not checked with the bank or provider.
  final ConsolidatedTotal recorded;

  /// Whether both totals are whole, so they can be compared.
  bool get canCompare => owed.isComplete && recorded.isComplete;

  /// How much more is owed than recorded balances hold, or zero.
  int get shortMinor {
    final short = owed.total.minor - recorded.total.minor;
    return short > 0 ? short : 0;
  }

  bool get isEmpty => dueThisMonth.isEmpty && overdue.isEmpty;
}

/// Still due for one month: the current month against recorded balances, or a
/// past month by how each occurrence turned out. Never a later month.
class StillDue {
  const StillDue({
    this.current,
    this.past = const [],
    this.pastIncome = const [],
    this.hasArchivedPlans = false,
  });

  final CurrentDue? current;

  /// A past month's payments, and how each turned out.
  final List<PastDue> past;

  /// A past month's expected income, and how each turned out.
  final List<PastDue> pastIncome;

  /// Archived plans show only occurrences something happened to.
  final bool hasArchivedPlans;

  bool get isEmpty =>
      (current?.isEmpty ?? true) && past.isEmpty && pastIncome.isEmpty;
}

/// What's due in [month], by the phone's calendar. For the month [now] is
/// in, what's left against recorded balances; for an earlier month, what
/// happened to each occurrence.
StillDue stillDue(
  Ledger ledger,
  DateTime month,
  DateTime now,
  String currency,
) {
  final plans = ledger.plans;
  final bounds = monthBounds(month);
  final first = calendarDay(
    bounds.from.year,
    bounds.from.month,
    bounds.from.day,
  );
  final end = lastDay(bounds);
  final last = calendarDay(end.year, end.month, end.day);
  final hasArchived = plans
      .plans(includeArchived: true)
      .any((plan) => plan.status == PlanStatus.archived);
  if (bounds.from == monthBounds(now).from) {
    // Only what has to go out: expected income isn't due.
    final open = plans.paymentsOpenUpTo(last);
    final dueThisMonth = [
      for (final occurrence in open)
        if (!occurrence.dueOn.isBefore(first)) occurrence,
    ];
    final overdue = [
      for (final occurrence in open)
        if (occurrence.dueOn.isBefore(first)) occurrence,
    ];
    final owed = <String, int>{};
    for (final occurrence in open) {
      owed[occurrence.currency] =
          (owed[occurrence.currency] ?? 0) + occurrence.remainingMinor;
    }
    final balances = <String, int>{};
    for (final account in ledger.accounts()) {
      if (!spendableTypes.contains(account.type) || !account.countsInNetWorth) {
        continue;
      }
      balances[account.currency] =
          (balances[account.currency] ?? 0) + account.balanceMinor;
    }
    final expected = [
      for (final occurrence in plans.openUpTo(last))
        if (occurrence.isIncome && !occurrence.dueOn.isBefore(first))
          occurrence,
    ];
    final coming = <String, int>{};
    for (final occurrence in expected) {
      coming[occurrence.currency] =
          (coming[occurrence.currency] ?? 0) + occurrence.remainingMinor;
    }
    final recorded = consolidate(balances, currency, ledger.rates);
    final cover = _cover(
      recorded,
      open,
      expected,
      rwandaToday(now),
      currency,
      ledger,
    );
    return StillDue(
      current: CurrentDue(
        dueThisMonth: dueThisMonth,
        overdue: overdue,
        next: plans.upcoming().where((o) => !o.isIncome).firstOrNull,
        owed: consolidate(owed, currency, ledger.rates),
        recorded: recorded,
        expected: expected,
        expectedTotal: expected.isEmpty
            ? null
            : consolidate(coming, currency, ledger.rates),
        coveredOnce: cover?.once,
        shortWithIncomeMinor: cover?.short ?? 0,
      ),
      hasArchivedPlans: hasArchived,
    );
  }
  if (bounds.from.isAfter(now)) return const StillDue();

  final titles = {
    for (final plan in plans.plans(includeArchived: true)) plan.id: plan.title,
  };
  final settlements = <(String, DateTime), List<DatedSettlement>>{};
  for (final settlement in plans.settlementsBetween(first, last)) {
    if (settlement.isReversed) continue;
    (settlements[(settlement.planId, settlement.dueOn)] ??= []).add(settlement);
  }
  final all = [
    for (final occurrence in plans.occurrences(
      from: first,
      to: last,
      includeArchived: true,
    ))
      _pastDue(
        occurrence,
        titles[occurrence.planId] ?? '',
        settlements[(occurrence.planId, occurrence.dueOn)] ?? const [],
        bounds.until,
      ),
  ];
  return StillDue(
    past: [
      for (final item in all)
        if (!item.occurrence.isIncome) item,
    ],
    pastIncome: [
      for (final item in all)
        if (item.occurrence.isIncome) item,
    ],
    hasArchivedPlans: hasArchived,
  );
}

/// Whether recorded balances and expected income cover what's due, taking
/// the month's dates in order: what's overdue first, then each day's income,
/// then that day's payments. Income counts only from the day it's expected;
/// any expected earlier and still open counts as arriving [today]. Null when
/// there's no income to weigh, or an amount can't be converted.
({Occurrence? once, int short})? _cover(
  ConsolidatedTotal recorded,
  List<Occurrence> due,
  List<Occurrence> expected,
  DateTime today,
  String currency,
  Ledger ledger,
) {
  if (expected.isEmpty || !recorded.isComplete) return null;
  int? inCurrency(Occurrence occurrence) {
    final total = consolidate(
      {occurrence.currency: occurrence.remainingMinor},
      currency,
      ledger.rates,
    );
    return total.isComplete ? total.total.minor : null;
  }

  DateTime from(DateTime day) => day.isBefore(today) ? today : day;
  final payments = <(DateTime, int)>[];
  for (final occurrence in due) {
    final minor = inCurrency(occurrence);
    if (minor == null) return null;
    payments.add((from(occurrence.dueOn), minor));
  }
  final incomes = <(DateTime, int, Occurrence)>[];
  for (final occurrence in expected) {
    final minor = inCurrency(occurrence);
    if (minor == null) return null;
    incomes.add((from(occurrence.dueOn), minor, occurrence));
  }
  incomes.sort((x, y) => x.$1.compareTo(y.$1));
  payments.sort((x, y) => x.$1.compareTo(y.$1));

  // How far below zero the running total goes, counting only the first
  // [count] incomes, each from its day.
  int deficit(int count) {
    var running = recorded.total.minor;
    var lowest = running;
    var next = 0;
    for (final (day, minor) in payments) {
      while (next < count && !incomes[next].$1.isAfter(day)) {
        running += incomes[next].$2;
        next++;
      }
      running -= minor;
      if (running < lowest) lowest = running;
    }
    return lowest < 0 ? -lowest : 0;
  }

  if (deficit(0) == 0) return (once: null, short: 0);
  for (var count = 1; count <= incomes.length; count++) {
    if (deficit(count) == 0) return (once: incomes[count - 1].$3, short: 0);
  }
  return (once: null, short: deficit(incomes.length));
}

PastDue _pastDue(
  Occurrence occurrence,
  String title,
  List<DatedSettlement> paid,
  DateTime monthEnd,
) {
  PastDue outcome(DueOutcome outcome, [DateTime? paidOn]) => PastDue(
    occurrence: occurrence,
    title: title,
    outcome: outcome,
    paidOn: paidOn,
  );
  switch (occurrence.choice) {
    case OccurrenceChoice.skipped:
      return outcome(DueOutcome.skipped);
    case OccurrenceChoice.cancelled:
      return outcome(DueOutcome.cancelled);
    case OccurrenceChoice.settledDifferent || null:
      break;
  }
  final total = paid.fold(0, (sum, settlement) => sum + settlement.amountMinor);
  final isDone =
      occurrence.choice == OccurrenceChoice.settledDifferent ||
      (paid.isNotEmpty && total >= occurrence.expectedMinor);
  if (isDone) {
    final lastPaid = paid
        .map((settlement) => settlement.occurredAt)
        .reduce((a, b) => a.isAfter(b) ? a : b);
    return lastPaid.isBefore(monthEnd)
        ? outcome(DueOutcome.paidByMonthEnd)
        : outcome(DueOutcome.paidLater, lastPaid);
  }
  return outcome(total > 0 ? DueOutcome.partlyPaid : DueOutcome.unpaid);
}

/// [amounts] per currency, such as `RWF 25,000 + USD 40`.
String formatAmounts(Map<String, int> amounts) {
  final shown = [
    for (final MapEntry(key: code, value: minor) in amounts.entries)
      if (minor != 0) formatMoney(minor, code),
  ];
  return shown.join(' + ');
}
