import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../categories/category_keys.dart';
import '../insights/money_figures.dart';
import '../insights/month_bounds.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../planned/planned_types.dart';
import 'budget_cycles.dart';
import 'budget_types.dart';

/// Budgets: a limit for one expense category or a group of them, each cycle.
///
/// A budget is a plan. Nothing here posts to the ledger or changes a
/// balance, a goal or a planned payment. What was spent is worked out each
/// time from the ledger, exactly as Insights counts Spent, so a budget and
/// Insights can't disagree. See docs/TUNGA-BUDGETING-PLAN.md.
///
/// A category is in at most one budget in any cycle. Changes to a budget's
/// categories, its usual limit or whether it runs apply from the current
/// cycle on, so earlier cycles stay as they were.
class BudgetBook {
  BudgetBook(
    this._db,
    this._ledger, {
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? const Uuid().v7;

  final Database _db;
  final Ledger _ledger;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Categories that are never spending, so can't be in a budget.
  static const Set<String> _neverBudgeted = {
    loanRepaymentCategoryId,
    loanReceivedCategoryId,
    loanLentCategoryId,
    loanCollectedCategoryId,
    'category:fees',
  };

  /// The cycle today is in.
  String get currentCycle => BudgetCycles.of(_now());

  /// This cycle's budget that [categoryId] counts towards, or null.
  BudgetCycle? forCategory(String categoryId) => inCycle().budgets
      .where((cycle) => cycle.budget.categoryIds.contains(categoryId))
      .firstOrNull;

  /// The budgets over their limit in [cycle], this one by default.
  List<BudgetCycle> over([String? cycle]) => [
    for (final budgetCycle in inCycle(cycle).budgets)
      if ((budgetCycle.overMinor ?? 0) > 0) budgetCycle,
  ];

  /// The budgets over their limit this cycle whose reminder hasn't been
  /// dismissed. A dismissed one stays away until the next cycle.
  List<BudgetCycle> overReminders() {
    final cycle = currentCycle;
    final dismissed = {
      for (final row in _db.select(
        "SELECT key FROM app_settings WHERE key LIKE 'budget_over_dismissed:%'",
      ))
        row['key'] as String,
    };
    return [
      for (final budgetCycle in over(cycle))
        if (!dismissed.contains(_overKey(budgetCycle.budget.id, cycle)))
          budgetCycle,
    ];
  }

  /// Puts away budget [id]'s over-limit reminder for this cycle.
  void dismissOverReminder(String id) => _db.execute(
    'INSERT OR IGNORE INTO app_settings (key, value) VALUES (?, ?)',
    [_overKey(id, currentCycle), 'dismissed'],
  );

  static String _overKey(String id, String cycle) =>
      'budget_over_dismissed:$id:$cycle';

  // ---------------------------------------------------------------- Reading

  /// Budgets covering [cycle], the current one by default, by name. With
  /// [includeStopped], every budget, each with the categories of the last
  /// cycle it covered.
  List<Budget> budgets({String? cycle, bool includeStopped = false}) {
    final at = cycle ?? currentCycle;
    final rows = _db.select('SELECT * FROM budgets ORDER BY name, id');
    return [
      for (final row in rows)
        if (includeStopped || _covers(row, at))
          _budgetFrom(row, _covers(row, at) ? at : _lastCycleOf(row, at)),
    ];
  }

  /// One budget, with its categories in [cycle]: the current one by default,
  /// or the last it covered when it doesn't cover that.
  Budget budget(String id, {String? cycle}) {
    final row = _row(id);
    final at = cycle ?? currentCycle;
    return _budgetFrom(row, _covers(row, at) ? at : _lastCycleOf(row, at));
  }

  /// Every budget covering [cycle], with what was spent against each, and
  /// what was spent outside them.
  BudgetsInCycle inCycle([String? cycle]) {
    final at = cycle ?? currentCycle;
    final bounds = BudgetCycles.bounds(at);
    final budgets = this.budgets(cycle: at);
    final budgetOf = {
      for (final budget in budgets)
        for (final category in budget.categoryIds) category: budget,
    };
    final limits = _cycleLimits(at);
    final figures = MoneyFigures.of(
      _ledger.activities(from: bounds.from, until: bounds.until),
      _ledger.moneyLinks(),
    );
    final rates = _ledger.rates;
    final currency = _ledger.reportingCurrency;

    final spent = <String, Map<String, int>>{};
    final missing = <String, Set<String>>{};
    final transactions = <String, Set<String>>{};
    final names = <String, String>{};
    var uncategorized = 0;
    final unbudgeted = <String, int>{};
    final outsideMissing = <String>{};
    for (final part in figures.parts) {
      if (part.figure != MoneyFigure.spent) continue;
      final key = part.categoryKey!;
      names[key] = part.categoryName!;
      final budget = budgetOf[key];
      if (budget == null) {
        final value = partInCurrency(part, currency, rates);
        if (value == null) {
          outsideMissing.add(part.amount.currency);
        } else if (key == uncategorizedCategoryId(false)) {
          uncategorized += value;
        } else {
          unbudgeted[key] = (unbudgeted[key] ?? 0) + value;
        }
        continue;
      }
      (transactions[budget.id] ??= {}).add(part.transactionId);
      final value = partInCurrency(part, budget.currency, rates);
      if (value == null) {
        (missing[budget.id] ??= {}).add(part.amount.currency);
        continue;
      }
      final byCategory = spent[budget.id] ??= {};
      byCategory[key] = (byCategory[key] ?? 0) + value;
    }

    return BudgetsInCycle(
      cycle: at,
      bounds: bounds,
      budgets: [
        for (final budget in budgets)
          _cycleFor(
            budget,
            at,
            bounds,
            limits[budget.id],
            spent[budget.id] ?? const {},
            missing[budget.id] ?? const {},
            transactions[budget.id] ?? const {},
            names,
          ),
      ],
      currency: currency,
      uncategorizedMinor: outsideMissing.isEmpty ? uncategorized : null,
      unbudgeted: outsideMissing.isEmpty
          ? ([
              for (final MapEntry(:key, :value) in unbudgeted.entries)
                if (value != 0)
                  UnbudgetedSpend(
                    key: key,
                    name: names[key]!,
                    spentMinor: value,
                  ),
            ]..sort((a, b) {
              final byAmount = b.spentMinor.compareTo(a.spentMinor);
              return byAmount != 0 ? byAmount : a.name.compareTo(b.name);
            }))
          : null,
      missingRates: outsideMissing,
    );
  }

  /// One budget in [cycle], the current one by default.
  BudgetCycle cycleOf(String id, [String? cycle]) {
    final at = cycle ?? currentCycle;
    final row = _row(id);
    if (!_covers(row, at)) {
      throw BudgetException(
        BudgetErrorCode.invalidCycle,
        "This budget doesn't cover $at.",
      );
    }
    return inCycle(at).budgets.firstWhere((cycle) => cycle.budget.id == id);
  }

  /// For each essential budget in the current cycle, what To spend should
  /// protect for it beyond planned payments. A planned payment included in
  /// it is offset once, and only when its currency and category still match
  /// the budget; otherwise both are protected in full.
  List<EssentialProtection> essentialProtection() {
    final cycle = currentCycle;
    final bounds = BudgetCycles.bounds(cycle);
    final open = _ledger.plans.paymentsOpenUpTo(lastDay(bounds));
    final plans = {
      for (final plan in _ledger.plans.plans(includeArchived: true))
        plan.id: plan,
    };
    return [
      for (final budgetCycle in inCycle(cycle).budgets)
        if (budgetCycle.budget.kind == BudgetKind.essential)
          _protection(budgetCycle, open, plans),
    ];
  }

  EssentialProtection _protection(
    BudgetCycle budgetCycle,
    List<Occurrence> open,
    Map<String, PlannedPayment> plans,
  ) {
    final budget = budgetCycle.budget;
    final unresolved = <String>[];
    final resolved = <String>{};
    for (final planId in budget.planIds) {
      final plan = plans[planId];
      if (plan != null &&
          plan.status != PlanStatus.archived &&
          plan.currency == budget.currency &&
          budget.categoryIds.contains(plan.categoryId)) {
        resolved.add(planId);
      } else {
        unresolved.add(planId);
      }
    }
    var outstanding = 0;
    for (final occurrence in open) {
      if (resolved.contains(occurrence.planId)) {
        outstanding += occurrence.remainingMinor;
      }
    }
    return EssentialProtection(
      budget: budget,
      remainingMinor: budgetCycle.remainingMinor,
      limitMinor: budgetCycle.limitMinor,
      spentMinor: budgetCycle.spentMinor,
      linkedOutstandingMinor: outstanding,
      unresolved: unresolved,
    );
  }

  /// The categories a budget can have: active expense categories that are
  /// spending.
  List<LedgerCategory> budgetableCategories() => [
    for (final category in _ledger.categories(LedgerAccountKind.expense))
      if (!_neverBudgeted.contains(category.id) &&
          category.id != uncategorizedCategoryId(false))
        category,
  ];

  /// Planned payments that can be included in budget [id]: active payments
  /// in its currency and categories, not loan installments. Those already in
  /// it are left out.
  List<PlannedPayment> includablePlans(String id) {
    final budget = this.budget(id);
    return [
      for (final plan in _ledger.plans.plans())
        if (!plan.isIncome &&
            plan.loanId == null &&
            plan.kind != PlanKind.loanInstallment &&
            plan.status != PlanStatus.archived &&
            plan.currency == budget.currency &&
            budget.categoryIds.contains(plan.categoryId) &&
            !budget.planIds.contains(plan.id))
          plan,
    ];
  }

  // ---------------------------------------------------------------- Writing

  /// Makes a budget from the current cycle, or a later [fromCycle], for
  /// [categoryIds] sharing one limit. It repeats each cycle unless
  /// [repeats] is false. A category already in another budget is refused,
  /// unless [move] says to take it from that budget from then on.
  String create({
    required String name,
    required String currency,
    required int amountMinor,
    required List<String> categoryIds,
    BudgetKind kind = BudgetKind.discretionary,
    bool repeats = true,
    String? fromCycle,
    bool move = false,
  }) {
    final cleanName = _requireName(name);
    _requireAmount(amountMinor);
    final cleanCurrency = currency.trim().toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(cleanCurrency)) {
      throw const BudgetException(
        BudgetErrorCode.invalidAmount,
        'A budget needs a currency, such as RWF.',
      );
    }
    final from = fromCycle ?? currentCycle;
    _requireFromNow(from);
    final until = repeats ? null : BudgetCycles.next(from);
    return _ledger.atomically(() {
      final id = _newId();
      final at = _timestamp();
      _db.execute(
        'INSERT INTO budgets (id, name, currency, amount_minor, kind, '
        'from_cycle, until_cycle, created_at, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          id,
          cleanName,
          cleanCurrency,
          amountMinor,
          kind.wire,
          from,
          until,
          at,
          at,
        ],
      );
      _assign(id, from, until, categoryIds, move: move);
      return id;
    });
  }

  void rename(String id, String name) {
    final cleanName = _requireName(name);
    _row(id);
    _db.execute('UPDATE budgets SET name = ?, updated_at = ? WHERE id = ?', [
      cleanName,
      _timestamp(),
      id,
    ]);
  }

  /// Essential or discretionary, for the whole budget.
  void setKind(String id, BudgetKind kind) {
    _row(id);
    _db.execute('UPDATE budgets SET kind = ?, updated_at = ? WHERE id = ?', [
      kind.wire,
      _timestamp(),
      id,
    ]);
  }

  /// The usual limit from the current cycle on. Earlier cycles keep the
  /// limit they had.
  void setAmount(String id, int amountMinor) {
    _requireAmount(amountMinor);
    _ledger.atomically(() {
      final row = _row(id);
      final from = row['from_cycle'] as String;
      final old = row['amount_minor'] as int;
      final current = currentCycle;
      final pastUntil =
          _until(row) != null && _until(row)!.compareTo(current) < 0
          ? _until(row)!
          : current;
      final own = _cycleLimitsOf(id);
      final at = _timestamp();
      for (final cycle in BudgetCycles.between(from, pastUntil)) {
        if (own.containsKey(cycle)) continue;
        _db.execute(
          'INSERT INTO budget_cycle_amounts (budget_id, cycle, amount_minor, '
          'updated_at) VALUES (?, ?, ?, ?)',
          [id, cycle, old, at],
        );
      }
      _db.execute(
        'UPDATE budgets SET amount_minor = ?, updated_at = ? WHERE id = ?',
        [amountMinor, at, id],
      );
    });
  }

  /// A limit for [cycle] only, or back to the usual one with null.
  void setCycleAmount(String id, String cycle, int? amountMinor) {
    if (amountMinor != null) _requireAmount(amountMinor);
    final row = _row(id);
    if (!_covers(row, cycle)) {
      throw BudgetException(
        BudgetErrorCode.invalidCycle,
        "This budget doesn't cover $cycle.",
      );
    }
    if (amountMinor == null) {
      _db.execute(
        'DELETE FROM budget_cycle_amounts WHERE budget_id = ? AND cycle = ?',
        [id, cycle],
      );
      return;
    }
    _db.execute(
      'INSERT INTO budget_cycle_amounts (budget_id, cycle, amount_minor, '
      'updated_at) VALUES (?, ?, ?, ?) '
      'ON CONFLICT (budget_id, cycle) DO UPDATE SET '
      'amount_minor = excluded.amount_minor, updated_at = excluded.updated_at',
      [id, cycle, amountMinor, _timestamp()],
    );
  }

  /// The budget's categories from the current cycle on (or from its first,
  /// if that's later). One in another budget is refused, unless [move] says
  /// to take it from that budget from then on.
  void setCategories(String id, List<String> categoryIds, {bool move = false}) {
    _ledger.atomically(() {
      final row = _row(id);
      final from = _latest(row['from_cycle'] as String, currentCycle);
      if (!_covers(row, from)) {
        throw const BudgetException(
          BudgetErrorCode.pastCycle,
          'A stopped budget can only be restored.',
        );
      }
      _assign(id, from, _until(row), categoryIds, move: move);
      _db.execute('UPDATE budgets SET updated_at = ? WHERE id = ?', [
        _timestamp(),
        id,
      ]);
    });
  }

  /// Stops the budget from the current cycle. Earlier cycles keep it; one
  /// that hadn't started yet, or started this cycle, is removed. Planned
  /// payments included in it are let go.
  void stop(String id) {
    _ledger.atomically(() {
      final row = _row(id);
      final current = currentCycle;
      final until = _until(row);
      if (until != null && until.compareTo(current) <= 0) return;
      _db.execute('DELETE FROM budget_plan_links WHERE budget_id = ?', [id]);
      if ((row['from_cycle'] as String).compareTo(current) >= 0) {
        _db.execute('DELETE FROM budget_categories WHERE budget_id = ?', [id]);
        _db.execute('DELETE FROM budget_cycle_amounts WHERE budget_id = ?', [
          id,
        ]);
        _db.execute('DELETE FROM budgets WHERE id = ?', [id]);
        return;
      }
      _endCategories(id, current);
      _db.execute(
        'DELETE FROM budget_cycle_amounts WHERE budget_id = ? AND cycle >= ?',
        [id, current],
      );
      _db.execute(
        'UPDATE budgets SET until_cycle = ?, updated_at = ? WHERE id = ?',
        [current, _timestamp(), id],
      );
    });
  }

  /// Makes a stopped or one-cycle budget repeat again. When it ended before
  /// the current cycle, a new budget like it starts now, so the cycles in
  /// between stay without it; its ID is given. Otherwise it carries on.
  String restore(String id, {bool move = false}) {
    return _ledger.atomically(() {
      final row = _row(id);
      final until = _until(row);
      if (until == null) return id;
      final last = BudgetCycles.shift(until, -1);
      final categories = _categoriesAt(id, last);
      if (categories.isEmpty) {
        throw const BudgetException(
          BudgetErrorCode.noCategories,
          'A budget needs at least one category.',
        );
      }
      if (until.compareTo(currentCycle) < 0) {
        return create(
          name: row['name'] as String,
          currency: row['currency'] as String,
          amountMinor: row['amount_minor'] as int,
          kind: BudgetKind.fromWire(row['kind'] as String),
          categoryIds: categories,
          move: move,
        );
      }
      _requireFree(id, until, null, categories, move: move);
      _db.execute(
        'UPDATE budget_categories SET until_cycle = NULL '
        'WHERE budget_id = ? AND until_cycle = ?',
        [id, until],
      );
      _db.execute(
        'UPDATE budgets SET until_cycle = NULL, updated_at = ? WHERE id = ?',
        [_timestamp(), id],
      );
      return id;
    });
  }

  /// Includes a planned payment in a budget, so To spend protects it once.
  /// It has to be a payment in the budget's currency, in one of its
  /// categories. One included in another budget is refused, unless [move].
  void includePlan(String budgetId, String planId, {bool move = false}) {
    _ledger.atomically(() {
      final budget = this.budget(budgetId);
      if (!budget.covers(currentCycle)) {
        throw const BudgetException(
          BudgetErrorCode.pastCycle,
          'A stopped budget can only be restored.',
        );
      }
      final plan = _ledger.plans.plan(planId);
      if (plan.isIncome ||
          plan.loanId != null ||
          plan.kind == PlanKind.loanInstallment ||
          plan.status == PlanStatus.archived) {
        throw const BudgetException(
          BudgetErrorCode.planNotAllowed,
          'Only a planned payment for spending can be included.',
        );
      }
      if (plan.currency != budget.currency) {
        throw const BudgetException(
          BudgetErrorCode.planNotAllowed,
          "The planned payment isn't in the budget's currency.",
        );
      }
      if (!budget.categoryIds.contains(plan.categoryId)) {
        throw const BudgetException(
          BudgetErrorCode.planNotAllowed,
          "The planned payment's category isn't in this budget.",
        );
      }
      final current = _db.select(
        'SELECT budget_id FROM budget_plan_links WHERE plan_id = ?',
        [planId],
      ).firstOrNull?['budget_id'];
      if (current == budgetId) return;
      if (current != null && !move) {
        throw BudgetException(
          BudgetErrorCode.planNotAllowed,
          'The planned payment is included in another budget.',
          conflicts: {planId: current as String},
        );
      }
      _db.execute(
        'INSERT INTO budget_plan_links (plan_id, budget_id, created_at) '
        'VALUES (?, ?, ?) ON CONFLICT (plan_id) DO UPDATE SET '
        'budget_id = excluded.budget_id, created_at = excluded.created_at',
        [planId, budgetId, _timestamp()],
      );
    });
  }

  void excludePlan(String planId) =>
      _db.execute('DELETE FROM budget_plan_links WHERE plan_id = ?', [planId]);

  // ------------------------------------------------------------- Categories

  /// Gives budget [id] exactly [categoryIds] from [from] up to [until].
  void _assign(
    String id,
    String from,
    String? until,
    List<String> categoryIds, {
    required bool move,
  }) {
    final wanted = categoryIds.toSet();
    if (wanted.isEmpty) {
      throw const BudgetException(
        BudgetErrorCode.noCategories,
        'A budget needs at least one category.',
      );
    }
    for (final category in wanted) {
      _requireBudgetable(category);
    }
    _requireFree(id, from, until, wanted, move: move);

    final rows = _db.select(
      'SELECT category_id, from_cycle, until_cycle FROM budget_categories '
      'WHERE budget_id = ?',
      [id],
    );
    final have = <String>{};
    for (final row in rows) {
      final category = row['category_id'] as String;
      final rowFrom = row['from_cycle'] as String;
      final rowUntil = row['until_cycle'] as String?;
      final reachesFrom = rowUntil == null || rowUntil.compareTo(from) > 0;
      if (!reachesFrom) continue;
      if (wanted.contains(category) &&
          rowFrom.compareTo(from) <= 0 &&
          rowUntil == null) {
        have.add(category);
      } else if (rowFrom.compareTo(from) >= 0) {
        _db.execute(
          'DELETE FROM budget_categories WHERE budget_id = ? '
          'AND category_id = ? AND from_cycle = ?',
          [id, category, rowFrom],
        );
      } else {
        _db.execute(
          'UPDATE budget_categories SET until_cycle = ? WHERE budget_id = ? '
          'AND category_id = ? AND from_cycle = ?',
          [from, id, category, rowFrom],
        );
      }
    }
    for (final category in wanted.difference(have)) {
      final reopened = _db.select(
        'SELECT 1 FROM budget_categories WHERE budget_id = ? '
        'AND category_id = ? AND until_cycle = ?',
        [id, category, from],
      );
      if (reopened.isNotEmpty) {
        _db.execute(
          'UPDATE budget_categories SET until_cycle = NULL WHERE budget_id = ? '
          'AND category_id = ? AND until_cycle = ?',
          [id, category, from],
        );
      } else {
        _db.execute(
          'INSERT INTO budget_categories (budget_id, category_id, from_cycle) '
          'VALUES (?, ?, ?)',
          [id, category, from],
        );
      }
    }
  }

  /// Refuses [categories] another budget has in any cycle from [from] up to
  /// [until], or with [move], takes them from it from [from] on.
  void _requireFree(
    String id,
    String from,
    String? until,
    Iterable<String> categories, {
    required bool move,
  }) {
    final wanted = categories.toSet();
    final conflicts = <String, String>{};
    for (final row in _db.select(
      '''
      SELECT bc.budget_id, bc.category_id, bc.from_cycle, bc.until_cycle,
             b.from_cycle AS budget_from, b.until_cycle AS budget_until
      FROM budget_categories bc JOIN budgets b ON b.id = bc.budget_id
      WHERE bc.budget_id <> ?
      ''',
      [id],
    )) {
      final category = row['category_id'] as String;
      if (!wanted.contains(category)) continue;
      final start = _latest(
        row['from_cycle'] as String,
        row['budget_from'] as String,
      );
      final end = _earliest(
        row['until_cycle'] as String?,
        row['budget_until'] as String?,
      );
      if (_overlaps(start, end, from, until)) {
        conflicts[category] = row['budget_id'] as String;
      }
    }
    if (conflicts.isEmpty) return;
    if (!move) {
      throw BudgetException(
        BudgetErrorCode.categoryInAnotherBudget,
        'A category is already in another budget.',
        conflicts: conflicts,
      );
    }
    for (final other in conflicts.values.toSet()) {
      final otherRow = _row(other);
      final otherFrom = otherRow['from_cycle'] as String;
      final taken = {
        for (final MapEntry(:key, :value) in conflicts.entries)
          if (value == other) key,
      };
      // Earlier than its own first cycle, there's nothing to keep.
      final cut = _latest(from, otherFrom);
      for (final category in taken) {
        _db.execute(
          'DELETE FROM budget_categories WHERE budget_id = ? '
          'AND category_id = ? AND from_cycle >= ?',
          [other, category, cut],
        );
        _db.execute(
          'UPDATE budget_categories SET until_cycle = ? WHERE budget_id = ? '
          'AND category_id = ? AND (until_cycle IS NULL OR until_cycle > ?)',
          [cut, other, category, cut],
        );
      }
      // It still needs a category in every cycle it covers from then on.
      final otherUntil = _until(otherRow);
      if (otherUntil == null || otherUntil.compareTo(cut) > 0) {
        if (_categoriesAt(other, cut).isEmpty) {
          throw BudgetException(
            BudgetErrorCode.noCategories,
            "That would leave ${otherRow['name']} with no categories.",
            conflicts: conflicts,
          );
        }
      }
    }
  }

  void _requireBudgetable(String categoryId) {
    LedgerCategory category;
    try {
      category = _ledger.category(categoryId);
    } on LedgerException {
      throw BudgetException(
        BudgetErrorCode.categoryNotAllowed,
        'There is no category $categoryId.',
      );
    }
    if (category.kind != LedgerAccountKind.expense ||
        category.isArchived ||
        _neverBudgeted.contains(categoryId) ||
        categoryId == uncategorizedCategoryId(false)) {
      throw BudgetException(
        BudgetErrorCode.categoryNotAllowed,
        "${category.name} can't be in a budget.",
      );
    }
  }

  /// Ends every category of [id] at [cycle].
  void _endCategories(String id, String cycle) {
    _db.execute(
      'DELETE FROM budget_categories WHERE budget_id = ? AND from_cycle >= ?',
      [id, cycle],
    );
    _db.execute(
      'UPDATE budget_categories SET until_cycle = ? WHERE budget_id = ? '
      'AND (until_cycle IS NULL OR until_cycle > ?)',
      [cycle, id, cycle],
    );
  }

  List<String> _categoriesAt(String id, String cycle) => [
    for (final row in _db.select(
      'SELECT category_id FROM budget_categories WHERE budget_id = ? '
      'AND from_cycle <= ? AND (until_cycle IS NULL OR until_cycle > ?) '
      'ORDER BY category_id',
      [id, cycle, cycle],
    ))
      row['category_id'] as String,
  ];

  // ---------------------------------------------------------------- Helpers

  Row _row(String id) {
    final row = _db.select('SELECT * FROM budgets WHERE id = ?', [
      id,
    ]).firstOrNull;
    if (row == null) {
      throw BudgetException(BudgetErrorCode.notFound, 'No budget $id.');
    }
    return row;
  }

  Budget _budgetFrom(Row row, String cycle) {
    final id = row['id'] as String;
    return Budget(
      id: id,
      name: row['name'] as String,
      currency: row['currency'] as String,
      amountMinor: row['amount_minor'] as int,
      kind: BudgetKind.fromWire(row['kind'] as String),
      fromCycle: row['from_cycle'] as String,
      untilCycle: _until(row),
      categoryIds: _categoriesAt(id, cycle),
      planIds: [
        for (final link in _db.select(
          'SELECT plan_id FROM budget_plan_links WHERE budget_id = ? '
          'ORDER BY created_at, plan_id',
          [id],
        ))
          link['plan_id'] as String,
      ],
    );
  }

  BudgetCycle _cycleFor(
    Budget budget,
    String cycle,
    MonthBounds bounds,
    int? ownLimit,
    Map<String, int> spent,
    Set<String> missing,
    Set<String> transactions,
    Map<String, String> names,
  ) {
    String nameOf(String category) =>
        names[category] ?? _ledger.category(category).name;
    final complete = missing.isEmpty;
    return BudgetCycle(
      budget: budget,
      cycle: cycle,
      bounds: bounds,
      limitMinor: ownLimit ?? budget.amountMinor,
      hasOwnLimit: ownLimit != null,
      categories: [
        for (final category in budget.categoryIds)
          BudgetCategorySpend(
            categoryId: category,
            name: nameOf(category),
            spentMinor: complete ? spent[category] ?? 0 : null,
          ),
      ],
      transactionIds: Set.unmodifiable(transactions),
      missingRates: Set.unmodifiable(missing),
      spentMinor: complete
          ? spent.values.fold<int>(0, (total, value) => total + value)
          : null,
    );
  }

  Map<String, int> _cycleLimits(String cycle) => {
    for (final row in _db.select(
      'SELECT budget_id, amount_minor FROM budget_cycle_amounts WHERE cycle = ?',
      [cycle],
    ))
      row['budget_id'] as String: row['amount_minor'] as int,
  };

  Map<String, int> _cycleLimitsOf(String id) => {
    for (final row in _db.select(
      'SELECT cycle, amount_minor FROM budget_cycle_amounts WHERE budget_id = ?',
      [id],
    ))
      row['cycle'] as String: row['amount_minor'] as int,
  };

  static String? _until(Row row) => row['until_cycle'] as String?;

  static bool _covers(Row row, String cycle) {
    final until = _until(row);
    return (row['from_cycle'] as String).compareTo(cycle) <= 0 &&
        (until == null || until.compareTo(cycle) > 0);
  }

  /// The last cycle [row] covered before [cycle], or its first when it
  /// starts later.
  static String _lastCycleOf(Row row, String cycle) {
    final from = row['from_cycle'] as String;
    final until = _until(row);
    if (from.compareTo(cycle) > 0 || until == null) return from;
    return BudgetCycles.shift(until, -1);
  }

  static bool _overlaps(
    String aFrom,
    String? aUntil,
    String bFrom,
    String? bUntil,
  ) =>
      (aUntil == null || aUntil.compareTo(bFrom) > 0) &&
      (bUntil == null || bUntil.compareTo(aFrom) > 0) &&
      (aUntil == null || aUntil.compareTo(aFrom) > 0) &&
      (bUntil == null || bUntil.compareTo(bFrom) > 0);

  static String _latest(String a, String b) => a.compareTo(b) >= 0 ? a : b;

  static String? _earliest(String? a, String? b) {
    if (a == null) return b;
    if (b == null) return a;
    return a.compareTo(b) <= 0 ? a : b;
  }

  String _requireName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw const BudgetException(
        BudgetErrorCode.invalidName,
        'A budget needs a name.',
      );
    }
    return clean;
  }

  void _requireAmount(int amountMinor) {
    if (amountMinor < 0) {
      throw const BudgetException(
        BudgetErrorCode.invalidAmount,
        "A limit can't be below zero.",
      );
    }
  }

  void _requireFromNow(String cycle) {
    if (!BudgetCycles.isValid(cycle)) {
      throw BudgetException(
        BudgetErrorCode.invalidCycle,
        'Not a cycle: $cycle.',
      );
    }
    if (cycle.compareTo(currentCycle) < 0) {
      throw const BudgetException(
        BudgetErrorCode.pastCycle,
        'A budget starts in the current cycle or later.',
      );
    }
  }

  String _timestamp() => _now().toUtc().toIso8601String();
}
