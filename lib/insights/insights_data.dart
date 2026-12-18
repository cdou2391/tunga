import '../budgets/budget_cycles.dart';
import '../budgets/budget_types.dart';
import '../ledger/ledger.dart';
import 'money_figures.dart';
import 'month_bounds.dart';
import 'still_due.dart';

/// Everything the Insights screen shows for one month, worked out once when
/// the month or the data changes, never while building.
class InsightsData {
  const InsightsData({
    required this.month,
    required this.isCurrentMonth,
    required this.figures,
    required this.report,
    required this.previous,
    required this.comparedDay,
    required this.stillDue,
    required this.overBudget,
  });

  /// The first day of the month shown: the 1st, or the 25th from payday.
  final DateTime month;
  final bool isCurrentMonth;
  final MoneyFigures figures;
  final MoneyReport report;

  /// The month before, when there's history for all of it. Null otherwise,
  /// so no comparison is made up.
  final MoneyReport? previous;

  /// For the current month, the day of the month both months are compared
  /// up to, counted from each month's first day: today's, or the previous
  /// month's last if it's shorter.
  final int comparedDay;
  final StillDue stillDue;

  /// The month's budgets that went past their limit; none for a month that
  /// hasn't started.
  final List<BudgetCycle> overBudget;

  DateTime get previousMonth => shiftMonths(month, -1);

  /// How much more was spent this month than by the same day of the last
  /// one: negative when less. Null when it can't be compared.
  int? get spentChange {
    final now = report.spent.total;
    final before = previous?.spentThrough(comparedDay);
    if (!isCurrentMonth || now == null || before == null) return null;
    return now.minor - before;
  }
}

/// Works out [month]'s Insights from [ledger]. [firstTransactionAt] is when
/// the person's history starts.
InsightsData loadInsights({
  required Ledger ledger,
  required DateTime month,
  required DateTime now,
  required String currency,
  required DateTime? firstTransactionAt,
}) {
  final bounds = monthBounds(month);
  final links = ledger.moneyLinks();
  final figures = MoneyFigures.of(
    ledger.activities(from: bounds.from, until: bounds.until),
    links,
  );
  final previousBounds = monthBounds(shiftMonths(bounds.from, -1));
  final first = firstTransactionAt?.toLocal();
  // Only a month with history from its first day can be compared.
  final hasPrevious = first != null && !first.isAfter(previousBounds.from);
  final isCurrent = bounds.from == monthBounds(now).from;
  final today = dayOfMonth(bounds.from, now.toLocal());
  return InsightsData(
    month: bounds.from,
    isCurrentMonth: isCurrent,
    figures: figures,
    report: MoneyReport.of(
      figures,
      currency,
      ledger.rates,
      monthFrom: bounds.from,
    ),
    previous: hasPrevious
        ? MoneyReport.of(
            MoneyFigures.of(
              ledger.activities(
                from: previousBounds.from,
                until: previousBounds.until,
              ),
              links,
            ),
            currency,
            ledger.rates,
            monthFrom: previousBounds.from,
          )
        : null,
    comparedDay: isCurrent
        ? (today < previousBounds.days ? today : previousBounds.days)
        : previousBounds.days,
    stillDue: stillDue(ledger, bounds.from, now, currency),
    overBudget: bounds.from.isAfter(now)
        ? const []
        : ledger.budgets.over(BudgetCycles.of(bounds.from)),
  );
}
