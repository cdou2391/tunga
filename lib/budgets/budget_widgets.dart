import 'package:flutter/material.dart';

import '../insights/month_bounds.dart';
import '../ledger/currency.dart';
import '../theme/tunga_theme.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/motion.dart';
import 'budget_cycles.dart';
import 'budget_types.dart';

const List<String> _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// A cycle as people call it: `November 2026`.
String cycleTitle(String cycle) {
  final named = namedMonth(BudgetCycles.bounds(cycle).from);
  return '${_months[named.month - 1]} ${named.year}';
}

/// A cycle's days: `1 – 30 Nov`, or `25 Oct – 24 Nov` from payday.
String cycleDays(String cycle) {
  final bounds = BudgetCycles.bounds(cycle);
  return daySpan(bounds.from, lastDay(bounds));
}

/// An amount, or dots while amounts are hidden.
String budgetMoney(int minor, String currency, {required bool isHidden}) =>
    isHidden ? '$currency $hiddenAmount' : formatMoney(minor, currency);

/// `15%`, or null when there's no share to show.
String? usedLabel(BudgetCycle cycle) {
  final used = cycle.usedFraction;
  if (used == null) return null;
  return '${(used * 100).round()}%';
}

/// What's left or how far over, in words, so it never relies on color.
String standingLabel(BudgetCycle cycle, {required bool isHidden}) {
  if (!cycle.isComplete) return 'Needs an exchange rate';
  final currency = cycle.budget.currency;
  final over = cycle.overMinor!;
  if (over > 0) {
    return '${budgetMoney(over, currency, isHidden: isHidden)} over';
  }
  return '${budgetMoney(cycle.remainingMinor!, currency, isHidden: isHidden)} '
      'left';
}

String kindLabel(BudgetKind kind) => switch (kind) {
  BudgetKind.essential => 'Essential',
  BudgetKind.discretionary => 'Discretionary',
};

/// How much of the limit is used: filled from the start, in the error color
/// once it's over, read out as the share used.
class BudgetBar extends StatelessWidget {
  const BudgetBar({super.key, required this.cycle});

  final BudgetCycle cycle;

  @override
  Widget build(BuildContext context) {
    final used = cycle.usedFraction;
    final isOver = (cycle.overMinor ?? 0) > 0;
    final share = isOver ? 1.0 : (used ?? 0).clamp(0.0, 1.0);
    final label = !cycle.isComplete
        ? 'Spending incomplete'
        : isOver
        ? 'Over the limit'
        : 'Used ${usedLabel(cycle) ?? '0%'}';
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Grow(
          builder: (context, t) => SizedBox(
            height: 6,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: TungaColors.raised),
                FractionallySizedBox(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: share * t,
                  child: ColoredBox(
                    color: isOver ? TungaColors.error : TungaColors.primary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One budget in a list: what's spent of its limit, and how it stands.
class BudgetRow extends StatelessWidget {
  const BudgetRow({
    super.key,
    required this.cycle,
    required this.isHidden,
    this.onTap,
  });

  final BudgetCycle cycle;
  final bool isHidden;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final budget = cycle.budget;
    final names = [for (final category in cycle.categories) category.name];
    final categories = names.length <= 3
        ? names.join(', ')
        : '${names.take(2).join(', ')} and ${names.length - 2} more';
    final spent = cycle.spentMinor;
    final amounts = spent == null
        ? 'Limit ${budgetMoney(cycle.limitMinor, budget.currency, isHidden: isHidden)}'
        : '${budgetMoney(spent, budget.currency, isHidden: isHidden)} of '
              '${budgetMoney(cycle.limitMinor, budget.currency, isHidden: isHidden)}';
    final standing = standingLabel(cycle, isHidden: isHidden);
    final isOver = (cycle.overMinor ?? 0) > 0;
    final plans = budget.planIds.length;
    final percent = usedLabel(cycle);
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
                    Expanded(child: Text(budget.name, style: TungaText.body)),
                    if (percent != null) ...[
                      const SizedBox(width: TungaSpacing.base),
                      // The bar reads the share out.
                      ExcludeSemantics(
                        child: Text(percent, style: TungaText.figure),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(categories, style: TungaText.caption),
                const SizedBox(height: 2),
                Text(
                  amounts,
                  semanticsLabel: spokenAmount(amounts),
                  style: TungaText.caption,
                ),
                const SizedBox(height: TungaSpacing.base + 2),
                BudgetBar(cycle: cycle),
                const SizedBox(height: TungaSpacing.base),
                Text(
                  [
                    standing,
                    if (plans == 1) '1 planned payment',
                    if (plans > 1) '$plans planned payments',
                  ].join(' · '),
                  semanticsLabel: spokenAmount(
                    [
                      standing,
                      if (plans == 1) '1 planned payment',
                      if (plans > 1) '$plans planned payments',
                    ].join(', '),
                  ),
                  style: TungaText.caption.copyWith(
                    color: isOver ? TungaColors.error : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A section's heading, read as a heading.
class BudgetSectionLabel extends StatelessWidget {
  const BudgetSectionLabel(this.label, {super.key});

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: TungaSpacing.fine),
    child: Semantics(
      header: true,
      child: Text(
        label.toUpperCase(),
        semanticsLabel: label,
        style: TungaText.overline,
      ),
    ),
  );
}

/// A name and an amount on one line, tappable, wrapping at large text rather
/// than squeezing either.
class BudgetLine extends StatelessWidget {
  const BudgetLine({
    super.key,
    required this.title,
    required this.amount,
    this.semanticAmount,
    this.leading,
    this.trailing,
    this.onTap,
  });

  final String title;
  final String amount;

  /// What a screen reader says for [amount], when it's different.
  final String? semanticAmount;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      button: onTap != null,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TungaSpacing.tapTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: TungaSpacing.base + 4),
                ],
                Expanded(child: Text(title, style: TungaText.body)),
                const SizedBox(width: TungaSpacing.base),
                Flexible(
                  child: Text(
                    amount,
                    textAlign: TextAlign.end,
                    semanticsLabel: spokenAmount(semanticAmount ?? amount),
                    style: TungaText.figure,
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
