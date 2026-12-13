import '../budgets/budget_cycles.dart';
import '../budgets/budget_types.dart';
import '../ledger/ledger.dart';
import '../planned/due_dates.dart';
import '../planned/planned_types.dart';
import 'money_figures.dart';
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
    this.spentTodayMinor = 0,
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

  /// What today's spending took from what's safe to spend: money out of the
  /// accounts counted, less what planned payments and essential budgets had
  /// set aside for it. Money moved between those accounts isn't spending.
  final int spentTodayMinor;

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

  /// Today's budget: what was safe to spend when today started, with
  /// anything received today, spread over the days left, today included.
  /// Rounded down so it's never more than there is. Spending today comes off
  /// it in full; what's left over or overspent moves the days after.
  int? get dailyMinor {
    final flexible = flexibleMinor;
    if (flexible == null) return null;
    final started = flexible + spentTodayMinor;
    return (started > 0 ? started : 0) ~/ (daysLeft < 1 ? 1 : daysLeft);
  }

  /// What's left of today's budget; below zero when it's overspent.
  int? get leftTodayMinor {
    final daily = dailyMinor;
    if (daily == null) return null;
    return daily - spentTodayMinor;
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

  final spentToday = _spentToday(ledger, now, counted, essentials);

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
          spentToday: spentToday[currency] ?? 0,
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
  required int spentToday,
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
    spentTodayMinor: spentToday,
  );
}

/// By currency, what today's spending took from what's safe to spend.
///
/// Money out of the [counted] accounts today, less what was already set
/// aside for it: a planned payment's, in full, and an essential budget's, as
/// far as its remainder covered it. Money in is left out; it's counted in
/// what's safe to spend, and so spread over the days left.
Map<String, int> _spentToday(
  Ledger ledger,
  DateTime now,
  Set<String> counted,
  Map<String, List<EssentialProtection>> essentials,
) {
  final from = DateTime(now.year, now.month, now.day);
  final until = DateTime(now.year, now.month, now.day + 1);
  final planned = ledger.plannedSettlementTransactions();

  // A reversal or refund today goes with the payment it corrects, so a
  // payment undone the same day spends nothing. One correcting an earlier
  // day's payment is money back, shared over the days left like income.
  final groups = <(String, String), ({Set<String> ids, int net})>{};
  for (final movement in ledger.movementsBetween(counted, from, until)) {
    final key = (
      movement.correctsId ?? movement.transactionId,
      movement.currency,
    );
    final group = groups[key];
    groups[key] = (
      ids: {...?group?.ids, movement.transactionId},
      net: (group?.net ?? 0) + movement.netMinor,
    );
  }
  final out = <String, int>{};
  final spending = <String>{};
  for (final MapEntry(key: (original, currency), value: group)
      in groups.entries) {
    if (group.net >= 0 || planned.contains(original)) continue;
    spending.addAll(group.ids);
    out[currency] = (out[currency] ?? 0) - group.net;
  }
  if (out.isEmpty) return out;

  // Spending an essential budget covered: its remainder before today, less
  // what's left of it now, as far as it went beyond its planned payments.
  final parts = MoneyFigures.of(
    ledger.activities(from: from, until: until),
    ledger.moneyLinks(),
  ).parts;
  for (final MapEntry(key: currency, value: list) in essentials.entries) {
    for (final essential in list) {
      final remaining = essential.remainingMinor;
      final spent = essential.spentMinor;
      if (remaining == null || spent == null) continue;
      final categories = essential.budget.categoryIds.toSet();
      var today = 0;
      for (final part in parts) {
        // Only what left the accounts counted, so not a card's spending.
        if (part.figure != MoneyFigure.spent ||
            !categories.contains(part.categoryKey) ||
            !spending.contains(part.transactionId)) {
          continue;
        }
        today += partInCurrency(part, currency, ledger.rates) ?? 0;
      }
      if (today == 0) continue;
      // What was left of it this morning, as its remainder is worked out.
      final limit = essential.limitMinor;
      final before = spent - today;
      final remainingBefore = before >= limit
          ? 0
          : before <= 0
          ? limit
          : limit - before;
      int extra(int left) {
        final beyond = left - essential.linkedOutstandingMinor;
        return beyond > 0 ? beyond : 0;
      }

      final covered = extra(remainingBefore) - extra(remaining);
      out[currency] = (out[currency] ?? 0) - covered;
    }
  }
  return {
    for (final MapEntry(key: currency, value: minor) in out.entries)
      currency: minor > 0 ? minor : 0,
  };
}
