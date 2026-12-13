import '../insights/month_bounds.dart';
import '../ledger/currency.dart';
import 'budget_cycles.dart';

/// Whether a budget's remaining limit is protected by To spend.
enum BudgetKind {
  /// Needed spending, such as food or rent: what's left of the limit is
  /// protected, once, after the planned payments included in it.
  essential('ESSENTIAL'),

  /// Flexible spending: the limit guides it, and To spend doesn't set the
  /// rest aside.
  discretionary('DISCRETIONARY');

  const BudgetKind(this.wire);

  final String wire;

  static BudgetKind fromWire(String wire) =>
      values.firstWhere((kind) => kind.wire == wire);
}

/// A spending limit for one expense category or a group of them, shared, in
/// one currency. It's a plan: it holds no money and moves none.
class Budget {
  const Budget({
    required this.id,
    required this.name,
    required this.currency,
    required this.amountMinor,
    required this.kind,
    required this.fromCycle,
    required this.categoryIds,
    required this.planIds,
    this.untilCycle,
  });

  final String id;
  final String name;
  final String currency;

  /// The usual limit, for a cycle without one of its own.
  final int amountMinor;
  final BudgetKind kind;

  /// The first cycle it covers.
  final String fromCycle;

  /// The first cycle it no longer covers; null while it repeats.
  final String? untilCycle;

  /// Its categories in the cycle it was read for.
  final List<String> categoryIds;

  /// Planned payments included in it.
  final List<String> planIds;

  bool covers(String cycle) =>
      fromCycle.compareTo(cycle) <= 0 &&
      (untilCycle == null || untilCycle!.compareTo(cycle) > 0);

  /// Whether it covers one cycle only.
  bool get isOneCycle =>
      untilCycle != null && untilCycle == BudgetCycles.next(fromCycle);
}

/// What one category took of a budget in a cycle, in the budget's currency.
class BudgetCategorySpend {
  const BudgetCategorySpend({
    required this.categoryId,
    required this.name,
    required this.spentMinor,
  });

  final String categoryId;
  final String name;

  /// Null when a rate is missing for something in it.
  final int? spentMinor;
}

/// One budget in one cycle: its limit, and what was spent against it, as
/// Insights counts Spent.
class BudgetCycle {
  const BudgetCycle({
    required this.budget,
    required this.cycle,
    required this.bounds,
    required this.limitMinor,
    required this.hasOwnLimit,
    required this.categories,
    required this.transactionIds,
    required this.missingRates,
    required this.spentMinor,
  });

  final Budget budget;
  final String cycle;
  final MonthBounds bounds;

  /// This cycle's limit.
  final int limitMinor;

  /// Whether the limit was set for this cycle only.
  final bool hasOwnLimit;

  /// Each of its categories, with what it took. They add up to [spentMinor].
  final List<BudgetCategorySpend> categories;

  /// The transactions that counted towards it.
  final Set<String> transactionIds;

  /// Currencies with no rate for something that counted. While any are
  /// missing, [spentMinor] is null: never a partial total.
  final Set<String> missingRates;

  /// Spent in the budget's currency, net of refunds; null when incomplete.
  final int? spentMinor;

  bool get isComplete => spentMinor != null;

  Money get limit => Money(limitMinor, budget.currency);

  /// What's left of the limit: never below zero, and never above the limit,
  /// even when refunds were bigger than spending. A limit, not money in an
  /// account.
  int? get remainingMinor {
    final spent = spentMinor;
    if (spent == null) return null;
    if (spent >= limitMinor) return 0;
    return spent <= 0 ? limitMinor : limitMinor - spent;
  }

  /// How far spending went past the limit, or zero.
  int? get overMinor {
    final spent = spentMinor;
    if (spent == null) return null;
    return spent > limitMinor ? spent - limitMinor : 0;
  }

  /// Spent as a share of the limit: null with no limit, or when incomplete.
  /// Below zero when refunds were bigger than spending.
  double? get usedFraction {
    final spent = spentMinor;
    if (spent == null || limitMinor <= 0) return null;
    return spent / limitMinor;
  }
}

/// Spent that isn't in any budget: by category, in one currency.
class UnbudgetedSpend {
  const UnbudgetedSpend({
    required this.key,
    required this.name,
    required this.spentMinor,
  });

  /// A category ID, or the key for fees outside a payment.
  final String key;
  final String name;
  final int spentMinor;
}

/// Every budget in one cycle, with spending outside them.
class BudgetsInCycle {
  const BudgetsInCycle({
    required this.cycle,
    required this.bounds,
    required this.budgets,
    required this.currency,
    required this.uncategorizedMinor,
    required this.unbudgeted,
    required this.missingRates,
  });

  final String cycle;
  final MonthBounds bounds;
  final List<BudgetCycle> budgets;

  /// The currency [uncategorizedMinor] and [unbudgeted] are in.
  final String currency;

  /// Spent with no category. Null when a rate is missing.
  final int? uncategorizedMinor;

  /// Spent in categories no budget covers, biggest first. Null when a rate
  /// is missing.
  final List<UnbudgetedSpend>? unbudgeted;

  /// Currencies with no rate, for [uncategorizedMinor] and [unbudgeted].
  final Set<String> missingRates;
}

/// What an essential budget asks To spend to protect, in its currency, for
/// the rest of a cycle.
class EssentialProtection {
  const EssentialProtection({
    required this.budget,
    required this.remainingMinor,
    required this.linkedOutstandingMinor,
    required this.unresolved,
    this.limitMinor = 0,
    this.spentMinor,
  });

  final Budget budget;

  /// Its limit this cycle, and what's been spent against it; the remainder
  /// is worked out from them, never below zero.
  final int limitMinor;
  final int? spentMinor;

  /// What's left of its limit; null when its spending is incomplete.
  final int? remainingMinor;

  /// What's still to pay on the included planned payments that still match
  /// the budget, due by the cycle's end or overdue. They're protected as
  /// planned payments already, so the budget offsets them once.
  final int linkedOutstandingMinor;

  /// Included plans that can't be offset safely, such as one whose category
  /// has left the budget. They aren't in [linkedOutstandingMinor]: each is
  /// protected in full as a planned payment, and the budget's remainder too,
  /// so nothing is under-protected. Shown as a possible overlap.
  final List<String> unresolved;

  /// What the budget adds beyond its planned payments: its remainder less
  /// what matching plans already protect, never below zero. Null when
  /// incomplete.
  int? get extraMinor {
    final remaining = remainingMinor;
    if (remaining == null) return null;
    return remaining > linkedOutstandingMinor
        ? remaining - linkedOutstandingMinor
        : 0;
  }
}

enum BudgetErrorCode {
  notFound,
  invalidName,
  invalidAmount,
  invalidCycle,
  noCategories,
  categoryNotAllowed,
  categoryInAnotherBudget,
  pastCycle,
  planNotAllowed,
}

class BudgetException implements Exception {
  const BudgetException(this.code, this.message, {this.conflicts = const {}});

  final BudgetErrorCode code;
  final String message;

  /// For [BudgetErrorCode.categoryInAnotherBudget]: each category, and the
  /// budget it's in.
  final Map<String, String> conflicts;

  @override
  String toString() => 'BudgetException(${code.name}): $message';
}
