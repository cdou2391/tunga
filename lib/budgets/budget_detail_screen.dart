import 'package:flutter/material.dart';

import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../goals/goal_widgets.dart'
    show GoalFigure, HidesAmounts, goalActionStyle;
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/tunga_theme.dart';
import '../transactions/activities_screen.dart';
import '../widgets/form_helpers.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/motion.dart';
import 'budget_cycles.dart';
import 'budget_form_screen.dart';
import 'budget_types.dart';
import 'budget_widgets.dart';

enum _Action { edit, cycleLimit, stop, restore }

/// One budget in one cycle: what's spent of its limit, by category, and the
/// planned payments included in it.
class BudgetDetailScreen extends StatefulWidget {
  const BudgetDetailScreen({
    super.key,
    required this.ledger,
    required this.budgetId,
    this.cycle,
    this.payments,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final String budgetId;

  /// The cycle to show; the current one by default.
  final String? cycle;
  final PaymentOrchestrator? payments;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  @override
  State<BudgetDetailScreen> createState() => _BudgetDetailScreenState();
}

class _BudgetDetailScreenState extends State<BudgetDetailScreen>
    with HidesAmounts {
  late String _id = widget.budgetId;
  late String _cycle = widget.cycle ?? widget.ledger.budgets.currentCycle;
  late Budget _budget;
  BudgetCycle? _spent;
  Map<String, String> _planTitles = const {};

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final budgets = widget.ledger.budgets;
    _budget = budgets.budget(_id, cycle: _cycle);
    if (!_budget.covers(_cycle)) {
      // Stopped: show the last cycle it had.
      final until = _budget.untilCycle;
      _cycle = until == null
          ? _budget.fromCycle
          : BudgetCycles.shift(until, -1);
      if (_cycle.compareTo(_budget.fromCycle) < 0) _cycle = _budget.fromCycle;
      _budget = budgets.budget(_id, cycle: _cycle);
    }
    _spent = budgets.cycleOf(_id, _cycle);
    _planTitles = {
      for (final plan in widget.ledger.plans.plans(includeArchived: true))
        if (_budget.planIds.contains(plan.id)) plan.id: plan.title,
    };
  }

  bool get _isCurrent => _cycle == widget.ledger.budgets.currentCycle;

  bool get _runsNow => _budget.covers(widget.ledger.budgets.currentCycle);

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    setState(_load);
    await readPrivacy();
  }

  void _transactions({String? categoryId, required String title}) {
    final bounds = BudgetCycles.bounds(_cycle);
    _open(
      ActivitiesScreen(
        ledger: widget.ledger,
        payments: widget.payments,
        categoryId: categoryId,
        categoryIds: categoryId == null ? _budget.categoryIds.toSet() : null,
        days: (from: bounds.from, until: bounds.until),
        title: title,
        now: widget.now,
      ),
    );
  }

  Future<void> _do(_Action action) async {
    switch (action) {
      case _Action.edit:
        await _open(
          BudgetFormScreen(
            ledger: widget.ledger,
            budgetId: _id,
            privacyStore: widget.privacyStore,
          ),
        );
      case _Action.cycleLimit:
        await _cycleLimit();
      case _Action.stop:
        await _stop();
      case _Action.restore:
        _restore();
    }
  }

  Future<void> _cycleLimit() async {
    final spent = _spent!;
    // Null to go back to the usual limit; a number for this cycle's own.
    final result = await showDialog<(int?,)>(
      context: context,
      builder: (context) => _CycleLimitDialog(
        title: 'Limit for ${cycleTitle(_cycle)}',
        currency: _budget.currency,
        initial: isHidden
            ? ''
            : formatAmount(spent.limitMinor, _budget.currency),
        hasOwnLimit: spent.hasOwnLimit,
      ),
    );
    if (result == null || !mounted) return;
    try {
      widget.ledger.budgets.setCycleAmount(_id, _cycle, result.$1);
    } on BudgetException catch (error) {
      _tell(error.message);
    }
    setState(_load);
  }

  Future<void> _stop() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Stop ${_budget.name}?'),
        content: const Text(
          'It stops from this cycle, and its categories are free for other '
          'budgets. Earlier cycles keep it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Stop'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final budgets = widget.ledger.budgets;
    final startedNow = _budget.fromCycle.compareTo(budgets.currentCycle) >= 0;
    budgets.stop(_id);
    if (startedNow) {
      // It had no earlier cycles, so it's gone.
      Navigator.of(context).pop();
      return;
    }
    setState(_load);
  }

  void _restore() {
    try {
      _id = widget.ledger.budgets.restore(_id);
      _cycle = widget.ledger.budgets.currentCycle;
      setState(_load);
      _tell('${_budget.name} repeats each cycle.');
    } on BudgetException catch (error) {
      _tell(error.message);
    }
  }

  Future<void> _includePlan() async {
    final plans = widget.ledger.budgets.includablePlans(_id);
    if (plans.isEmpty) {
      _tell("No planned payments in this budget's categories.");
      return;
    }
    final chosen = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final plan in plans)
              ListTile(
                leading: const Icon(Icons.event_repeat),
                title: Text(plan.title),
                onTap: () => Navigator.of(context).pop(plan.id),
              ),
          ],
        ),
      ),
    );
    if (chosen == null || !mounted) return;
    try {
      widget.ledger.budgets.includePlan(_id, chosen);
    } on BudgetException catch (error) {
      if (error.conflicts.isEmpty) {
        _tell(error.message);
        return;
      }
      final move = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Move it to this budget?'),
          content: Text(
            'It\'s included in '
            '${widget.ledger.budgets.budget(error.conflicts.values.first).name}. '
            'A planned payment is in one budget at a time.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Move'),
            ),
          ],
        ),
      );
      if (move == true) {
        widget.ledger.budgets.includePlan(_id, chosen, move: true);
      }
    }
    if (mounted) setState(_load);
  }

  void _excludePlan(String planId) {
    widget.ledger.budgets.excludePlan(planId);
    setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    final spent = _spent!;
    final currency = _budget.currency;
    final spentMinor = spent.spentMinor;
    final standing = standingLabel(spent, isHidden: isHidden);
    final isOver = (spent.overMinor ?? 0) > 0;
    final actions = [
      if (_runsNow) ...[_Action.edit, _Action.cycleLimit, _Action.stop],
      if (!_runsNow) ...[_Action.cycleLimit, _Action.restore],
    ];
    const sectionGap = SizedBox(height: TungaSpacing.screen + 8);
    return Scaffold(
      appBar: AppBar(
        title: Text(_budget.name),
        actions: [
          privacyButton,
          const SizedBox(width: TungaSpacing.fine),
          PopupMenuButton<_Action>(
            tooltip: 'Budget options',
            style: goalActionStyle(),
            icon: const Icon(Icons.more_vert, size: 20),
            onSelected: _do,
            itemBuilder: (_) => [
              for (final action in actions)
                PopupMenuItem(
                  value: action,
                  child: Text(switch (action) {
                    _Action.edit => 'Edit',
                    _Action.cycleLimit => 'Limit for this cycle',
                    _Action.stop => 'Stop budget',
                    _Action.restore => 'Repeat again',
                  }),
                ),
            ],
          ),
          const SizedBox(width: TungaSpacing.gutter - 4),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.screen,
            TungaSpacing.gutter,
            TungaSpacing.screen,
          ),
          children: staggered([
            Text(
              [
                cycleTitle(_cycle),
                cycleDays(_cycle),
                kindLabel(_budget.kind),
              ].join(' · '),
              style: TungaText.caption,
            ),
            if (!_runsNow) ...[
              const SizedBox(height: TungaSpacing.base),
              Text(
                _budget.isOneCycle
                    ? 'For ${cycleTitle(_budget.fromCycle)} only.'
                    : 'Stopped from ${cycleTitle(_budget.untilCycle!)}.',
                style: TungaText.bodySmall,
              ),
            ],
            const SizedBox(height: TungaSpacing.screen),
            GoalFigure(
              overline: 'Spent',
              amount: spentMinor == null
                  ? '—'
                  : budgetMoney(spentMinor, currency, isHidden: isHidden),
              caption: [
                'Of ${budgetMoney(spent.limitMinor, currency, isHidden: isHidden)}',
                if (spent.hasOwnLimit) 'set for this cycle',
              ].join(' · '),
            ),
            const SizedBox(height: TungaSpacing.base + 4),
            BudgetBar(cycle: spent),
            const SizedBox(height: TungaSpacing.base),
            Text(
              [standing, ?usedLabel(spent)].join(' · '),
              semanticsLabel: spokenAmount(standing),
              style: TungaText.bodySmall.copyWith(
                color: isOver ? TungaColors.error : null,
              ),
            ),
            if (!spent.isComplete) ...[
              const SizedBox(height: TungaSpacing.base),
              Text(
                'Spending in ${spent.missingRates.join(', ')} needs an '
                'exchange rate for that day before it can count.',
                style: TungaText.bodySmall,
              ),
            ],
            sectionGap,
            const BudgetSectionLabel('Categories'),
            for (final category in spent.categories) ...[
              Divider(color: TungaColors.border, height: 1),
              BudgetLine(
                title: category.name,
                amount: category.spentMinor == null
                    ? '—'
                    : budgetMoney(
                        category.spentMinor!,
                        currency,
                        isHidden: isHidden,
                      ),
                semanticAmount: category.spentMinor == null
                    ? 'Incomplete'
                    : null,
                onTap: () => _transactions(
                  categoryId: category.categoryId,
                  title: category.name,
                ),
              ),
            ],
            Divider(color: TungaColors.border, height: 1),
            const SizedBox(height: TungaSpacing.base),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () => _transactions(title: _budget.name),
                icon: const Icon(Icons.receipt_long_outlined, size: 20),
                label: const Text('See transactions'),
              ),
            ),
            if (_runsNow && _isCurrent) ...[
              sectionGap,
              const BudgetSectionLabel('Planned payments included'),
              Text(
                _budget.kind == BudgetKind.essential
                    ? 'Payments planned in this budget are set aside once, '
                          'not twice.'
                    : 'Payments planned in this budget, kept together.',
                style: TungaText.bodySmall,
              ),
              for (final planId in _budget.planIds) ...[
                Divider(color: TungaColors.border, height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_repeat),
                  title: Text(
                    _planTitles[planId] ?? 'Planned payment',
                    style: TungaText.body,
                  ),
                  trailing: IconButton(
                    tooltip: 'Remove from budget',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => _excludePlan(planId),
                  ),
                ),
              ],
              if (_budget.planIds.isNotEmpty)
                Divider(color: TungaColors.border, height: 1),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: _includePlan,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('Include a planned payment'),
                ),
              ),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Asks for one cycle's limit. Gives a record holding the amount, or null
/// in it to go back to the usual limit; nothing when cancelled.
class _CycleLimitDialog extends StatefulWidget {
  const _CycleLimitDialog({
    required this.title,
    required this.currency,
    required this.initial,
    required this.hasOwnLimit,
  });

  final String title;
  final String currency;
  final String initial;
  final bool hasOwnLimit;

  @override
  State<_CycleLimitDialog> createState() => _CycleLimitDialogState();
}

class _CycleLimitDialogState extends State<_CycleLimitDialog> {
  final _key = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Form(
      key: _key,
      child: AmountField(
        label: 'Limit',
        controller: _amount,
        currency: widget.currency,
        helperText: 'This cycle only',
      ),
    ),
    actions: [
      if (widget.hasOwnLimit)
        TextButton(
          onPressed: () => Navigator.of(context).pop((null,)),
          child: const Text('Use usual limit'),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () {
          if (!_key.currentState!.validate()) return;
          Navigator.of(context)
              .pop((parseAmount(_amount.text.trim(), widget.currency),));
        },
        child: const Text('Save'),
      ),
    ],
  );
}
