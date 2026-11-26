import 'package:flutter/material.dart';

import '../theme/tunga_theme.dart';
import '../widgets/detail_rows.dart';
import '../widgets/hidden_amount.dart';
import 'debt_types.dart';
import 'goal_types.dart';
import 'goal_widgets.dart';

const IconData debtIcon = Icons.account_balance_outlined;

/// `40%`, `About 40%` or `At least 40%`. Null when no percentage is honest.
String? debtPercent(DebtFigures figures) {
  final percent = figures.percent;
  if (percent == null) return null;
  return switch (figures.certainty) {
    DebtCertainty.about => 'About $percent%',
    DebtCertainty.atLeast => 'At least $percent%',
    _ => '$percent%',
  };
}

/// `RWF 60,000 left of RWF 100,000`.
String debtLeft(DebtFigures figures, {required bool isHidden}) {
  String money(int minor) => moneyRange(
    MinorRange.exactly(minor),
    figures.currency,
    isHidden: isHidden,
  );
  return '${money(figures.outstandingMinor)} left of '
      '${money(figures.baselineMinor)}';
}

/// What a goal's or a loan's figures are made of.
List<(IconData, String, String, String?)> debtFacts(
  DebtFigures figures,
  String Function(int minor, String currency) money,
) {
  final currency = figures.currency;
  return [
    (Icons.adjust, 'Left', money(figures.outstandingMinor, currency), null),
    (
      Icons.payments_outlined,
      'Paid',
      money(figures.paidMinor, currency),
      'Repayments since then, with interest and without fees.',
    ),
    (
      Icons.verified_user_outlined,
      'Principal',
      money(figures.confirmedMinor, currency),
      'Taken off the loan, as you or the lender said.',
    ),
    if (figures.estimatedMinor > 0)
      (
        Icons.calculate_outlined,
        'Estimated',
        money(figures.estimatedMinor, currency),
        'Principal worked out from the loan\'s rate.',
      ),
    if (figures.hasUnknown)
      (
        Icons.help_outline,
        'Split unknown',
        money(figures.unknownMinor, currency),
        'Repayments whose principal isn\'t known, so it isn\'t counted. Set it '
            'on the loan.',
      ),
  ];
}

/// Where a loan stands, and how much of it is repaid.
String debtLoanDetail(DebtLoan link, {required bool isHidden}) {
  final percent = debtPercent(link.figures);
  return switch (link.state) {
    DebtState.settled => 'Settled, confirmed by you',
    DebtState.nothingLeft => 'Nothing left on record',
    DebtState.closed => 'Closed',
    _ => [
      if (percent == null)
        'From ${moneyRange(MinorRange.exactly(link.baselineMinor), link.currency, isHidden: isHidden)}'
      else
        '$percent repaid',
      if (link.quality == BalanceQuality.estimated) 'balance estimated',
    ].join(' · '),
  };
}

/// What needs the person's attention on a loan, with no amounts.
String? debtLoanWarning(DebtLoan link) {
  final warnings = [
    if (link.needsCheck)
      'Check this loan'
    else if (link.isSettled && link.outstandingMinor > 0)
      'Still has a balance on record',
    if (link.state == DebtState.closed) 'Still has a balance on record',
    if (link.state == DebtState.uncertain) 'Balance uncertain',
    if (link.isRepaying && link.isOverdue) 'Installment overdue',
  ];
  return warnings.isEmpty ? null : warnings.join(', ');
}

String missingRatesLabel(DebtProgress progress) =>
    'No recent rate for ${progress.missingRates.join(', ')}';

/// How a debt goal stands. Each says it in words, not by colour alone.
class DebtChips extends StatelessWidget {
  const DebtChips({super.key, required this.progress});

  final DebtProgress progress;

  static bool hasAny(DebtProgress progress) =>
      progress.goal.status != GoalStatus.active ||
      progress.isFinished ||
      progress.needsCheck ||
      progress.isUncertain ||
      progress.snowball.overdue.isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final status = progress.goal.status;
    return Wrap(
      spacing: TungaSpacing.base,
      runSpacing: TungaSpacing.base,
      children: [
        if (status != GoalStatus.active) GoalStatusChip(status: status),
        if (progress.isFinished && status != GoalStatus.completed)
          const StatusChip(label: 'All settled'),
        if (progress.snowball.overdue.isNotEmpty)
          const StatusChip(
            label: 'Installment overdue',
            icon: Icons.warning_amber,
            isWarning: true,
          ),
        if (progress.isUncertain)
          const StatusChip(
            label: 'Balance uncertain',
            icon: Icons.help_outline,
            isWarning: true,
          ),
        if (progress.needsCheck)
          const StatusChip(
            label: 'Check a loan',
            icon: Icons.warning_amber,
            isWarning: true,
          ),
      ],
    );
  }
}

/// How much of what was owed is repaid, when a percentage is honest.
class DebtBar extends StatelessWidget {
  const DebtBar({super.key, required this.figures});

  final DebtFigures figures;

  @override
  Widget build(BuildContext context) {
    final share = (figures.repaidMinor / figures.baselineMinor).clamp(0.0, 1.0);
    return ShareBar(
      label: 'Repaid ${debtPercent(figures)?.toLowerCase()}',
      least: share,
      most: share,
    );
  }
}

/// What's repaid of what was owed, or only what's left when no percentage is
/// honest.
class DebtHero extends StatelessWidget {
  const DebtHero({
    super.key,
    required this.figures,
    required this.isHidden,
    this.icon = debtIcon,
  });

  final DebtFigures figures;
  final bool isHidden;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    String money(int minor) => moneyRange(
      MinorRange.exactly(minor),
      figures.currency,
      isHidden: isHidden,
    );
    final percent = debtPercent(figures);
    final isKnown = percent != null;
    return FigureHero(
      icon: icon,
      spoken: isKnown ? 'Repaid' : 'Left',
      amount: money(isKnown ? figures.repaidMinor : figures.outstandingMinor),
      of:
          '${isKnown ? 'repaid' : 'left'} of '
          '${money(figures.baselineMinor)}',
      percent: percent,
      isPercentUnder: figures.certainty != DebtCertainty.exact,
      bar: isKnown ? DebtBar(figures: figures) : null,
    );
  }
}

/// One debt goal in a list: what's left of what it started with.
class DebtRow extends StatelessWidget {
  const DebtRow({
    super.key,
    required this.progress,
    required this.isHidden,
    this.onTap,
  });

  final DebtProgress progress;
  final bool isHidden;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final total = progress.total;
    final percent = total == null ? null : debtPercent(total);
    final removed = progress.removed.length;
    final caption = total != null
        ? debtLeft(total, isHidden: isHidden)
        : progress.loans.isNotEmpty
        ? 'Total unavailable'
        : removed == 0
        ? 'No loans'
        : removed == 1
        ? '1 loan removed'
        : '$removed loans removed';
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
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  spacing: TungaSpacing.base,
                  children: [
                    Text(progress.goal.name, style: TungaText.body),
                    if (percent != null)
                      // The bar reads the percentage out.
                      ExcludeSemantics(
                        child: Text(percent, style: TungaText.figure),
                      ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  caption,
                  semanticsLabel: spokenAmount(caption),
                  style: TungaText.caption,
                ),
                if (total != null && percent != null) ...[
                  const SizedBox(height: TungaSpacing.base + 2),
                  DebtBar(figures: total),
                ],
                if (DebtChips.hasAny(progress)) ...[
                  const SizedBox(height: TungaSpacing.base + 2),
                  DebtChips(progress: progress),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
