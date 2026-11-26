import '../budgets/budget_cycles.dart';
import '../budgets/budget_types.dart';
import '../ledger/ledger.dart';
import '../planned/due_dates.dart';
import '../planned/planned_types.dart';
import 'month_bounds.dart';
import 'still_due.dart' show spendableTypes;

/// Something that makes a To spend figure less certain, shown beside it.
enum ToSpendIssue {
  /// No safety cushion set in this currency: the figure is provisional.
  missingCushion,

  /// No essential budget in this currency, so needed spending such as food
  /// isn't set aside: the figure is provisional.
  noEssentialBudgets,

  /// An essential budget's spending needs an exchange rate: the figure is
  /// unavailable rather than too high.
  missingRates,

  /// A planned payment included in an essential budget no longer matches
  /// it, so both are set aside in full.
  possibleOverlap,

  /// Goals have more reserved in an account than its balance backs.
  underfundedGoals,

  /// Money is reserved for goals and planned payments are due: if a plan is
  /// to be paid from goal money, both are set aside.
  goalsAndPlans,

  /// An account counted is below zero.
  negativeBalance,
}

/// To spend in one currency: recorded money less what's set aside, and the
/// parts that make it up.
class ToSpendFigures {
  const ToSpendFigures({
    required this.currency,
    required this.recordedMinor,
    required this.accountCount,
    required this.goalsMinor,
    required this.overdueMinor,
    required this.dueMinor,
    required this.commitments,
    required this.essentials,
    required this.cushionMinor,
    required this.daysLeft,
    required this.issues,
  });

  final String currency;

  /// Recorded balances of the accounts money is spent from: wallets, bank
  /// accounts, cash and prepaid cards counted in net worth, below zero
  /// included. Recorded in tunga, not checked with a bank or provider.
  final int recordedMinor;
  final int accountCount;

  /// Money reserved for goals in those same accounts, as far as their
  /// balances back it.
  final int goalsMinor;

  /// What's left to pay on planned payments due before today.
  final int overdueMinor;

  /// What's left to pay on planned payments due from today to the cycle's
  /// end.
  final int dueMinor;

  /// Those planned payments, the soonest first.
  final List<Occurrence> commitments;

  /// Each essential budget in this currency, with what it sets aside beyond
  /// its planned payments.
  final List<EssentialProtection> essentials;

  /// The safety cushion; null when it isn't set.
  final int? cushionMinor;

  /// Calendar days from today to the cycle's end, today included.
  final int daysLeft;

  final Set<ToSpendIssue> issues;

  /// What essential budgets set aside beyond planned payments, once each;
  /// null when one is incomplete.
  int? get essentialMinor {
    var total = 0;
    for (final essential in essentials) {
      final extra = essential.extraMinor;
      if (extra == null) return null;
      total += extra;
    }
    return total;
  }

  int get commitmentsMinor => overdueMinor + dueMinor;

  /// Recorded money less goals, planned payments, essential budgets and the
  /// cushion (zero while it isn't set). Below zero is a shortfall. Null when
  /// an essential budget is incomplete, so it's never too high.
  int? get flexibleMinor {
    final essential = essentialMinor;
    if (essential == null) return null;
    return recordedMinor -
        goalsMinor -
        commitmentsMinor -
        essential -
        (cushionMinor ?? 0);
  }

  /// What's safe to spend, never below zero.
  int? get spendableMinor {
    final flexible = flexibleMinor;
    if (flexible == null) return null;
    return flexible > 0 ? flexible : 0;
  }

  /// How much more is set aside than recorded, or zero.
  int? get shortfallMinor {
    final flexible = flexibleMinor;
    if (flexible == null) return null;
    return flexible < 0 ? -flexible : 0;
  }

  /// [spendableMinor] spread over the days left, rounded down so it's never
  /// more than there is.
  int? get dailyMinor {
    final spendable = spendableMinor;
    if (spendable == null) return null;
    return spendable ~/ (daysLeft < 1 ? 1 : daysLeft);
  }

  /// Without a cushion or an essential budget, the figure leaves something
  /// out, so it's shown as provisional.
  bool get isProvisional =>
      issues.contains(ToSpendIssue.missingCushion) ||
      issues.contains(ToSpendIssue.noEssentialBudgets);

  bool get isAvailable => flexibleMinor != null;
}

/// To spend for the cycle today is in, a currency at a time.
class ToSpend {
  const ToSpend({
    required this.cycle,
    required this.bounds,
    required this.daysLeft,
    required this.currencies,
  });

  final String cycle;
  final MonthBounds bounds;

  /// Calendar days from today to the cycle's end, today included.
  final int daysLeft;

  /// Each currency with money or something set aside, the reporting
  /// currency first.
  final List<ToSpendFigures> currencies;

  bool get isEmpty => currencies.isEmpty;
}

/// Works out To spend now, from what tunga records: account balances, goals,
/// planned payments, essential budgets and the safety cushions. It reads
/// only; nothing is posted or kept. Expected income isn't counted until it
/// arrives. See docs/TUNGA-TO-SPEND-PLAN.md.
ToSpend loadToSpend(Ledger ledger, DateTime now) {
  final cycle = BudgetCycles.of(now);
  final bounds = BudgetCycles.bounds(cycle);
  final end = lastDay(bounds);
  final daysLeft = bounds.days - dayOfMonth(bounds.from, now) + 1;

  // Recorded money, from the accounts money is spent from.
  final recorded = <String, int>{};
  final accounts = <String, int>{};
  final negative = <String>{};
  final counted = <String>{};
  for (final account in ledger.accounts()) {
    if (!spendableTypes.contains(account.type) || !account.countsInNetWorth) {
      continue;
    }
    final currency = account.currency;
    counted.add(account.id);
    recorded[currency] = (recorded[currency] ?? 0) + account.balanceMinor;
    accounts[currency] = (accounts[currency] ?? 0) + 1;
    if (account.balanceMinor < 0) negative.add(currency);
  }

  // Goal money in those same accounts, as far as their balances back it.
  final goals = <String, int>{};
  final underfunded = <String>{};
  for (final funding in ledger.goals.funding()) {
    if (!counted.contains(funding.accountId)) continue;
    final currency = funding.account.currency;
    goals[currency] = (goals[currency] ?? 0) + funding.backedMinor;
    if (funding.shortfallMinor > 0) underfunded.add(currency);
  }

  // Planned payments due by the cycle's end, overdue ones included.
  final plans = ledger.plans;
  final today = plans.today;
  final open = plans.paymentsOpenUpTo(
    calendarDay(end.year, end.month, end.day),
  );
  final overdue = <String, int>{};
  final due = <String, int>{};
  final commitments = <String, List<Occurrence>>{};
  for (final occurrence in open) {
    final currency = occurrence.currency;
    final into = occurrence.dueOn.isBefore(today) ? overdue : due;
    into[currency] = (into[currency] ?? 0) + occurrence.remainingMinor;
    (commitments[currency] ??= []).add(occurrence);
  }

  // Essential budgets, each once.
  final essentials = <String, List<EssentialProtection>>{};
  for (final essential in ledger.budgets.essentialProtection()) {
    (essentials[essential.budget.currency] ??= []).add(essential);
  }

  final cushions = ledger.cushions.all();
  final reporting = ledger.reportingCurrency;
  final currencies =
      {
        ...recorded.keys,
        ...commitments.keys,
        ...essentials.keys,
        ...cushions.keys,
      }.toList()..sort((a, b) {
        if (a == reporting) return -1;
        if (b == reporting) return 1;
        return a.compareTo(b);
      });

  return ToSpend(
    cycle: cycle,
    bounds: bounds,
    daysLeft: daysLeft,
    currencies: [
      for (final currency in currencies)
        _figures(
          currency: currency,
          recorded: recorded[currency] ?? 0,
          accountCount: accounts[currency] ?? 0,
          goals: goals[currency] ?? 0,
          overdue: overdue[currency] ?? 0,
          due: due[currency] ?? 0,
          commitments: commitments[currency] ?? const [],
          essentials: essentials[currency] ?? const [],
          cushion: cushions[currency],
          daysLeft: daysLeft,
          isNegative: negative.contains(currency),
          isUnderfunded: underfunded.contains(currency),
        ),
    ],
  );
}

ToSpendFigures _figures({
  required String currency,
  required int recorded,
  required int accountCount,
  required int goals,
  required int overdue,
  required int due,
  required List<Occurrence> commitments,
  required List<EssentialProtection> essentials,
  required int? cushion,
  required int daysLeft,
  required bool isNegative,
  required bool isUnderfunded,
}) {
  final issues = <ToSpendIssue>{
    if (cushion == null) ToSpendIssue.missingCushion,
    if (essentials.isEmpty) ToSpendIssue.noEssentialBudgets,
    if (essentials.any((essential) => essential.remainingMinor == null))
      ToSpendIssue.missingRates,
    if (essentials.any((essential) => essential.unresolved.isNotEmpty))
      ToSpendIssue.possibleOverlap,
    if (isUnderfunded) ToSpendIssue.underfundedGoals,
    if (goals > 0 && commitments.isNotEmpty) ToSpendIssue.goalsAndPlans,
    if (isNegative) ToSpendIssue.negativeBalance,
  };
  return ToSpendFigures(
    currency: currency,
    recordedMinor: recorded,
    accountCount: accountCount,
    goalsMinor: goals,
    overdueMinor: overdue,
    dueMinor: due,
    commitments: List.unmodifiable(commitments),
    essentials: List.unmodifiable(essentials),
    cushionMinor: cushion,
    daysLeft: daysLeft,
    issues: Set.unmodifiable(issues),
  );
}
