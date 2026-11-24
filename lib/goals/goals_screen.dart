import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show RangaBackButton;
import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/ledger.dart';
import '../planned/planned_payments_screen.dart' show PlanChip;
import '../theme/ranga_theme.dart';
import '../widgets/figure_parts.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/motion.dart';
import 'goal_calculations.dart';
import 'goal_detail_screen.dart';
import 'goal_form_screen.dart';
import 'goal_types.dart';
import 'goal_widgets.dart';

enum _Show { active, completed, archived }

/// Savings goals: what's reserved for each, and how far along it is.
class GoalsScreen extends StatefulWidget {
  const GoalsScreen({
    super.key,
    required this.ledger,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> with HidesAmounts {
  _Show _show = _Show.active;
  GoalsSnapshot _snapshot = const GoalsSnapshot(goals: [], funding: {});

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _snapshot = widget.ledger.goals.load();
    if (_in(_show).isEmpty) _show = _Show.active;
  }

  List<GoalProgress> _in(_Show show) => [
    for (final progress in _snapshot.goals)
      if (switch (progress.goal.status) {
            GoalStatus.active || GoalStatus.paused => _Show.active,
            GoalStatus.completed => _Show.completed,
            GoalStatus.archived => _Show.archived,
          } ==
          show)
        progress,
  ];

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    setState(_load);
    await readPrivacy();
  }

  void _add() => _open(
    GoalFormScreen(
      ledger: widget.ledger,
      privacyStore: widget.privacyStore,
      now: widget.now,
    ),
  );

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
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Goals', style: RangaText.screenTitle),
        actions: [
          if (_snapshot.goals.isNotEmpty) ...[
            privacyButton,
            AddButton(tooltip: 'Add goal', onPressed: _add),
          ],
          const SizedBox(width: RangaSpacing.gutter - 4),
        ],
      ),
      body: SafeArea(
        child: _snapshot.goals.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(RangaSpacing.screen),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.flag_outlined,
                        size: 48,
                        color: RangaColors.primary,
                      ),
                      const SizedBox(height: RangaSpacing.screen),
                      Text(
                        'No goals yet',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: RangaSpacing.screen),
                      FilledButton(
                        onPressed: _add,
                        child: const Text('Add a goal'),
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.gutter,
                  RangaSpacing.base,
                  RangaSpacing.gutter,
                  RangaSpacing.screen,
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
                    const SizedBox(height: RangaSpacing.screen + 8),
                  ],
                  if (tabs.length > 1) ...[
                    Wrap(
                      spacing: RangaSpacing.base,
                      runSpacing: RangaSpacing.base,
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
                    const SizedBox(height: RangaSpacing.base + 4),
                  ],
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No active goals.',
                        style: RangaText.bodySmall,
                      ),
                    )
                  else ...[
                    for (final progress in shown) ...[
                      Divider(color: RangaColors.border, height: 1),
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
                    ],
                    Divider(color: RangaColors.border, height: 1),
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
                    Expanded(child: Text(goal.name, style: RangaText.body)),
                    const SizedBox(width: RangaSpacing.base),
                    // The bar reads the percentage out.
                    ExcludeSemantics(
                      child: Text(
                        percentLabel(progress),
                        style: RangaText.figure,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  amounts,
                  semanticsLabel: spokenAmount(amounts),
                  style: RangaText.caption,
                ),
                const SizedBox(height: RangaSpacing.base + 2),
                GoalBar(progress: progress),
                if (GoalChips.hasAny(progress)) ...[
                  const SizedBox(height: RangaSpacing.base + 2),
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
