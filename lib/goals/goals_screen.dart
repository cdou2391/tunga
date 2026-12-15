import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../discovery/spotted.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../planned/planned_payments_screen.dart' show PlanChip;
import '../theme/tunga_theme.dart';
import '../widgets/figure_parts.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/motion.dart';
import 'debt_detail_screen.dart';
import 'debt_form_screen.dart';
import 'debt_types.dart';
import 'debt_widgets.dart';
import 'goal_calculations.dart';
import 'goal_detail_screen.dart';
import 'goal_form_screen.dart';
import 'goal_book.dart' show DebtGoals;
import 'goal_types.dart';
import 'goal_widgets.dart';

enum _Show { active, completed, archived }

/// Savings and debt goals, and how far along each is.
class GoalsScreen extends StatefulWidget {
  const GoalsScreen({
    super.key,
    required this.ledger,
    this.payments,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final PaymentOrchestrator? payments;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> with HidesAmounts {
  _Show _show = _Show.active;
  GoalsSnapshot _snapshot = const GoalsSnapshot(goals: [], funding: {});
  List<DebtProgress> _debts = const [];

  /// Money moved into savings lately, offered while there's no goal yet.
  List<SpottedSaving> _saving = const [];

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _snapshot = widget.ledger.goals.load();
    _debts = widget.ledger.goals.loadDebts();
    if (_in(_show).isEmpty) _show = _Show.active;
    _saving = _isEmpty
        ? spotSaving(widget.ledger, now: widget.now())
        : const [];
  }

  Future<void> _addSaving() => _open(
    GoalFormScreen(
      ledger: widget.ledger,
      privacyStore: widget.privacyStore,
      now: widget.now,
    ),
  );

  bool get _isEmpty => _snapshot.goals.isEmpty && _debts.isEmpty;

  /// The goals to show, oldest first: a [GoalProgress] or a [DebtProgress].
  List<(DateTime, Widget)> _in(_Show show) {
    bool isShown(GoalStatus status) =>
        switch (status) {
          GoalStatus.active || GoalStatus.paused => _Show.active,
          GoalStatus.completed => _Show.completed,
          GoalStatus.archived => _Show.archived,
        } ==
        show;
    return [
      for (final progress in _snapshot.goals)
        if (isShown(progress.goal.status))
          (
            progress.goal.createdAt,
            GoalRow(
              progress: progress,
              isHidden: isHidden,
              onTap: () => _open(
                GoalDetailScreen(
                  ledger: widget.ledger,
                  goalId: progress.goal.id,
                  privacyStore: widget.privacyStore,
                  now: widget.now,
                ),
              ),
            ),
          ),
      for (final progress in _debts)
        if (isShown(progress.goal.status))
          (
            progress.goal.createdAt,
            DebtRow(
              progress: progress,
              isHidden: isHidden,
              onTap: () => _open(
                DebtDetailScreen(
                  ledger: widget.ledger,
                  goalId: progress.goal.id,
                  payments: widget.payments,
                  privacyStore: widget.privacyStore,
                  now: widget.now,
                ),
              ),
            ),
          ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    setState(_load);
    await readPrivacy();
  }

  Future<void> _add() async {
    final isDebt = await showModalBottomSheet<bool>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final (icon, label, isDebt) in [
              (Icons.flag_outlined, 'Save money', false),
              (debtIcon, 'Pay off loans', true),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.of(context).pop(isDebt),
              ),
          ],
        ),
      ),
    );
    if (isDebt == null || !mounted) return;
    await _open(
      isDebt
          ? DebtFormScreen(
              ledger: widget.ledger,
              privacyStore: widget.privacyStore,
              now: widget.now,
            )
          : GoalFormScreen(
              ledger: widget.ledger,
              privacyStore: widget.privacyStore,
              now: widget.now,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = _in(_show);
    final tabs = [
      for (final show in _Show.values)
        if (show == _Show.active || _in(show).isNotEmpty) show,
    ];
    // Reserved is reserved whatever a goal's status.
    final reserved = <String, int>{};
    for (final progress in _snapshot.goals) {
      if (progress.reservedMinor == 0) continue;
      final currency = progress.goal.currency;
      reserved[currency] = (reserved[currency] ?? 0) + progress.reservedMinor;
    }
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Goals', style: TungaText.screenTitle),
        actions: [
          if (!_isEmpty) privacyButton,
          const SizedBox(width: TungaSpacing.gutter - 4),
        ],
      ),
      floatingActionButton: _isEmpty
          ? null
          : AddButton(tooltip: 'Add goal', onPressed: _add),
      body: SafeArea(
        child: _isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(TungaSpacing.screen),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.flag_outlined,
                        size: 48,
                        color: TungaColors.primary,
                      ),
                      const SizedBox(height: TungaSpacing.screen),
                      Text(
                        'Make plans happen',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: TungaSpacing.base),
                      Text(
                        'Save towards something, such as school fees or a '
                        'phone, or clear a debt, and see how close you are.',
                        textAlign: TextAlign.center,
                        style: TungaText.bodySmall,
                      ),
                      const SizedBox(height: TungaSpacing.screen),
                      FilledButton(
                        onPressed: _add,
                        child: const Text('Add a goal'),
                      ),
                      if (_saving.isNotEmpty) ...[
                        const SizedBox(height: TungaSpacing.screen + 8),
                        SpottedCard(
                          rows: [
                            for (final saved in _saving)
                              SpottedRow(
                                icon: Icons.savings_outlined,
                                title: 'Into ${saved.accountName}',
                                detail:
                                    '${isHidden ? '${saved.currency} $hiddenAmount' : formatMoney(saved.totalMinor, saved.currency)} '
                                    'moved ${saved.times} times in 3 months',
                                action: 'Give it a goal',
                                onTap: _addSaving,
                              ),
                          ],
                        ),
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
                  if (reserved.isNotEmpty) ...[
                    GoalFigure(
                      overline: 'Reserved',
                      amount: [
                        for (final MapEntry(key: currency, value: minor)
                            in reserved.entries)
                          money(minor, currency),
                      ].join(' + '),
                    ),
                    const SizedBox(height: TungaSpacing.screen + 8),
                  ],
                  if (tabs.length > 1) ...[
                    Wrap(
                      spacing: TungaSpacing.base,
                      runSpacing: TungaSpacing.base,
                      children: [
                        for (final show in tabs)
                          PlanChip(
                            label: switch (show) {
                              _Show.active => 'Active',
                              _Show.completed => 'Completed',
                              _Show.archived => 'Archived',
                            },
                            isSelected: show == _show,
                            onTap: () => setState(() => _show = show),
                          ),
                      ],
                    ),
                    const SizedBox(height: TungaSpacing.base + 4),
                  ],
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No active goals.',
                        style: TungaText.bodySmall,
                      ),
                    )
                  else ...[
                    for (final (_, row) in shown) ...[
                      Divider(color: TungaColors.border, height: 1),
                      row,
                    ],
                    Divider(color: TungaColors.border, height: 1),
                  ],
                ]),
              ),
      ),
    );
  }
}

/// One goal in a list: its progress against its target, and how it stands.
class GoalRow extends StatelessWidget {
  const GoalRow({
    super.key,
    required this.progress,
    required this.isHidden,
    this.onTap,
  });

  final GoalProgress progress;
  final bool isHidden;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final goal = progress.goal;
    final amounts =
        '${moneyRange(progress.progress, goal.currency, isHidden: isHidden)} '
        'of ${moneyRange(MinorRange.exactly(goal.targetMinor), goal.currency, isHidden: isHidden)}';
    // One thing to a screen reader, with all it says.
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Text(goal.name, style: TungaText.body)),
                    const SizedBox(width: TungaSpacing.base),
                    // The bar reads the percentage out.
                    ExcludeSemantics(
                      child: Text(
                        percentLabel(progress),
                        style: TungaText.figure,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  amounts,
                  semanticsLabel: spokenAmount(amounts),
                  style: TungaText.caption,
                ),
                const SizedBox(height: TungaSpacing.base + 2),
                GoalBar(progress: progress),
                if (GoalChips.hasAny(progress)) ...[
                  const SizedBox(height: TungaSpacing.base + 2),
                  GoalChips(progress: progress),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
