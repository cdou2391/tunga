import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../discovery/spotted.dart';
import '../goals/goal_widgets.dart' show GoalFigure, HidesAmounts;
import '../insights/money_figures.dart' show feeLinesKey;
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/tunga_theme.dart';
import '../transactions/activities_screen.dart';
import '../widgets/figure_parts.dart';
import '../widgets/motion.dart';
import 'budget_cycles.dart';
import 'budget_detail_screen.dart';
import 'budget_form_screen.dart';
import 'budget_types.dart';
import 'budget_widgets.dart';
import '../app/app_menu.dart';

/// Budgets in one cycle: what's spent of each limit, and spending outside
/// them. A cycle at a time, from the current one back.
class BudgetsScreen extends StatefulWidget {
  const BudgetsScreen({
    super.key,
    required this.ledger,
    this.payments,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
    this.refreshCount = 0,
  });

  final Ledger ledger;
  final PaymentOrchestrator? payments;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  /// As a tab, goes up when other tabs may have changed what's spent.
  final int refreshCount;

  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends State<BudgetsScreen> with HidesAmounts {
  late String _cycle = widget.ledger.budgets.currentCycle;
  late BudgetsInCycle _data;
  bool _hasAny = false;

  /// Spending found in the records, offered while there's no budget yet.
  List<SpottedSpending> _spotted = const [];

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(BudgetsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount) {
      _load();
      readPrivacy();
    }
  }

  void _load() {
    final budgets = widget.ledger.budgets;
    _data = budgets.inCycle(_cycle);
    _hasAny = budgets.budgets(includeStopped: true).isNotEmpty;
    _spotted = _hasAny
        ? const []
        : spotSpending(
            widget.ledger,
            now: widget.now(),
            currency: widget.ledger.reportingCurrency,
          );
  }

  Widget _spottedCard() => SpottedCard(
    rows: [
      for (final spent in _spotted)
        SpottedRow(
          title: spent.name,
          detail:
              'About ${budgetMoney(spent.monthlyMinor, widget.ledger.reportingCurrency, isHidden: isHidden)} '
              '${spent.months == 1 ? 'last month' : 'a month, over the last ${spent.months} months'}',
          action: 'Set a limit',
          onTap: () => _open(
            BudgetFormScreen(
              ledger: widget.ledger,
              privacyStore: widget.privacyStore,
              initialCategory: (id: spent.categoryId, name: spent.name),
              initialLimitMinor: spent.monthlyMinor,
              initialCurrency: widget.ledger.reportingCurrency,
            ),
          ),
        ),
    ],
  );

  bool get _isCurrent => _cycle == widget.ledger.budgets.currentCycle;

  void _move(int count) => setState(() {
    _cycle = BudgetCycles.shift(_cycle, count);
    _load();
  });

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    setState(_load);
    await readPrivacy();
  }

  void _add() => _open(
    BudgetFormScreen(ledger: widget.ledger, privacyStore: widget.privacyStore),
  );

  void _openBudget(BudgetCycle cycle) => _open(
    BudgetDetailScreen(
      ledger: widget.ledger,
      budgetId: cycle.budget.id,
      cycle: _cycle,
      payments: widget.payments,
      privacyStore: widget.privacyStore,
      now: widget.now,
    ),
  );

  void _openCategory(String? key, String name) {
    final bounds = _data.bounds;
    _open(
      ActivitiesScreen(
        ledger: widget.ledger,
        payments: widget.payments,
        categoryId: key,
        initialTypeFilter: key == null ? 'Fees' : null,
        days: (from: bounds.from, until: bounds.until),
        title: name,
        now: widget.now,
      ),
    );
  }

  /// Amounts in several currencies, joined: `RWF 200,000 + USD 50.00`.
  String _sum(Map<String, int> byCurrency) => byCurrency.isEmpty
      ? money(0, widget.ledger.reportingCurrency)
      : [
          for (final MapEntry(key: currency, value: minor)
              in byCurrency.entries)
            money(minor, currency),
        ].join(' + ');

  Widget _summary() {
    final limits = <String, int>{};
    final spent = <String, int>{};
    var complete = true;
    for (final cycle in _data.budgets) {
      final currency = cycle.budget.currency;
      limits[currency] = (limits[currency] ?? 0) + cycle.limitMinor;
      final minor = cycle.spentMinor;
      if (minor == null) {
        complete = false;
      } else {
        spent[currency] = (spent[currency] ?? 0) + minor;
      }
    }
    final caption = complete
        ? 'Of ${_sum(limits)} budgeted'
        : 'Of ${_sum(limits)} budgeted · some spending needs an exchange rate';
    return GoalFigure(
      overline: 'Spent in budgets',
      amount: complete ? _sum(spent) : '—',
      caption: caption,
    );
  }

  Widget _cyclePicker() {
    final title = cycleTitle(_cycle);
    return Row(
      children: [
        IconButton(
          tooltip: 'Earlier cycle',
          onPressed: () => _move(-1),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Column(
            children: [
              Text(
                title,
                style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(cycleDays(_cycle), style: TungaText.caption),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Later cycle',
          onPressed: _isCurrent ? null : () => _move(1),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  List<Widget> _section(String label, List<BudgetCycle> cycles) => [
    const SizedBox(height: TungaSpacing.screen),
    BudgetSectionLabel(label),
    for (final cycle in cycles) ...[
      Divider(color: TungaColors.border, height: 1),
      BudgetRow(
        key: ValueKey('budget-${cycle.budget.id}'),
        cycle: cycle,
        isHidden: isHidden,
        onTap: () => _openBudget(cycle),
      ),
    ],
    Divider(color: TungaColors.border, height: 1),
  ];

  List<Widget> _outside() {
    final currency = _data.currency;
    final unbudgeted = _data.unbudgeted;
    final uncategorized = _data.uncategorizedMinor;
    if (unbudgeted == null || uncategorized == null) {
      return [
        const SizedBox(height: TungaSpacing.screen),
        const BudgetSectionLabel('Outside budgets'),
        Text(
          'Some spending needs an exchange rate.',
          style: TungaText.bodySmall,
        ),
      ];
    }
    final rows = [
      for (final spend in unbudgeted)
        (
          spend.key == feeLinesKey ? null : spend.key,
          spend.name,
          spend.spentMinor,
        ),
      if (uncategorized != 0)
        ('category:uncategorized_expense', 'Uncategorized', uncategorized),
    ];
    if (rows.isEmpty) return const [];
    return [
      const SizedBox(height: TungaSpacing.screen),
      const BudgetSectionLabel('Outside budgets'),
      for (final (key, name, minor) in rows) ...[
        Divider(color: TungaColors.border, height: 1),
        BudgetLine(
          title: name,
          amount: money(minor, currency),
          onTap: () => _openCategory(key, name),
        ),
      ],
      Divider(color: TungaColors.border, height: 1),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final essential = [
      for (final cycle in _data.budgets)
        if (cycle.budget.kind == BudgetKind.essential) cycle,
    ];
    final discretionary = [
      for (final cycle in _data.budgets)
        if (cycle.budget.kind == BudgetKind.discretionary) cycle,
    ];
    return Scaffold(
      appBar: AppBar(
        leadingWidth: menuButtonWidth,
        // As a tab, the menu; opened from elsewhere, the way back.
        leading:
            menuButton(context) ??
            const Padding(
              padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
              child: TungaBackButton(),
            ),
        titleSpacing: 12,
        title: Text('Budgets', style: TungaText.screenTitle),
        actions: [
          if (_hasAny) privacyButton,
          const SizedBox(width: TungaSpacing.gutter - 4),
        ],
      ),
      floatingActionButton: _hasAny
          ? Padding(
              // As a tab, clear of the bar that floats over it.
              padding: EdgeInsets.only(
                bottom:
                    MediaQuery.paddingOf(context).bottom -
                    MediaQuery.viewPaddingOf(context).bottom,
              ),
              child: AddButton(tooltip: 'Create budget', onPressed: _add),
            )
          : null,
      body: SafeArea(
        child: !_hasAny
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(TungaSpacing.screen),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.pie_chart_outline,
                        size: 48,
                        color: TungaColors.primary,
                      ),
                      const SizedBox(height: TungaSpacing.screen),
                      Text(
                        'Give your money limits',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: TungaSpacing.base),
                      Text(
                        'Set a limit for a category, or a group of them, '
                        'and see what you have left each month. It never '
                        'stops a payment.',
                        textAlign: TextAlign.center,
                        style: TungaText.bodySmall,
                      ),
                      const SizedBox(height: TungaSpacing.screen),
                      FilledButton(
                        onPressed: _add,
                        child: const Text('Create budget'),
                      ),
                      if (_spotted.isNotEmpty) ...[
                        const SizedBox(height: TungaSpacing.screen + 8),
                        _spottedCard(),
                      ],
                    ],
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  TungaSpacing.gutter,
                  TungaSpacing.base,
                  TungaSpacing.gutter,
                  TungaSpacing.fabClearance,
                ),
                children: staggered([
                  _cyclePicker(),
                  const SizedBox(height: TungaSpacing.screen),
                  if (_data.budgets.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No budgets in this cycle.',
                        style: TungaText.bodySmall,
                      ),
                    )
                  else ...[
                    _summary(),
                    if (essential.isNotEmpty)
                      ..._section('Essential', essential),
                    if (discretionary.isNotEmpty)
                      ..._section('Discretionary', discretionary),
                  ],
                  ..._outside(),
                ]),
              ),
      ),
    );
  }
}
