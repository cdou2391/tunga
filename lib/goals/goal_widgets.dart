import 'package:flutter/material.dart';

import '../app/home_screen.dart' show BalancePrivacyStore;
import '../ledger/currency.dart';
import '../theme/ranga_theme.dart';
import '../widgets/detail_rows.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/motion.dart';
import 'goal_types.dart';

/// Whether amounts are hidden, from the same choice as Home and Insights.
/// They're hidden until it's been read.
mixin HidesAmounts<T extends StatefulWidget> on State<T> {
  BalancePrivacyStore get privacyStore;

  bool isHidden = true;

  @override
  void initState() {
    super.initState();
    readPrivacy();
  }

  /// Reads the choice again, as it may have changed on another screen.
  Future<void> readPrivacy() async {
    var hidden = false;
    try {
      hidden = await privacyStore.isHidden();
    } on Exception {
      // Amounts show if the choice can't be read, as on Home.
    }
    if (mounted && hidden != isHidden) setState(() => isHidden = hidden);
  }

  Future<void> togglePrivacy() async {
    final hidden = !isHidden;
    setState(() => isHidden = hidden);
    try {
      await privacyStore.setHidden(hidden);
    } on Exception {
      // It still applies until the app closes.
    }
  }

  String money(int minor, String currency) =>
      isHidden ? '$currency $hiddenAmount' : formatMoney(minor, currency);

  String range(MinorRange minor, String currency) =>
      moneyRange(minor, currency, isHidden: isHidden);

  Widget get privacyButton => IconButton(
    onPressed: togglePrivacy,
    tooltip: isHidden ? 'Show amounts' : 'Hide amounts',
    icon: Icon(
      isHidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
      size: 20,
    ),
  );
}

/// One amount, or `RWF 300,000 – 400,000` while it's uncertain.
String moneyRange(MinorRange minor, String currency, {required bool isHidden}) {
  if (isHidden) return '$currency $hiddenAmount';
  return minor.isExact
      ? formatMoney(minor.min, currency)
      : '${formatMoney(minor.min, currency)} – '
            '${formatAmount(minor.max, currency)}';
}

/// `80%`, or `60–80%` while it's uncertain.
String percentLabel(GoalProgress progress) {
  final percent = progress.percent;
  return percent.isExact ? '${percent.min}%' : '${percent.min}–${percent.max}%';
}

String statusLabel(GoalStatus status) => switch (status) {
  GoalStatus.active => 'Active',
  GoalStatus.paused => 'Paused',
  GoalStatus.completed => 'Completed',
  GoalStatus.archived => 'Archived',
};

/// What's wrong with a goal's money in an account, with no amounts.
String? issueLabel(AccountFunding funding) => switch (funding.issue) {
  GoalAccountIssue.archived => 'Archived account',
  GoalAccountIssue.leftOut => 'Not counted in net worth',
  GoalAccountIssue.unsupported => 'Can\'t hold goals',
  null => null,
};

/// How a goal stands. Each says it in words, not by colour alone.
class GoalChips extends StatelessWidget {
  const GoalChips({super.key, required this.progress});

  final GoalProgress progress;

  static bool hasAny(GoalProgress progress) =>
      progress.goal.status != GoalStatus.active ||
      progress.isTargetReached ||
      progress.needsAttention;

  @override
  Widget build(BuildContext context) {
    final status = progress.goal.status;
    return Wrap(
      spacing: RangaSpacing.base,
      runSpacing: RangaSpacing.base,
      children: [
        if (status != GoalStatus.active)
          StatusChip(
            label: statusLabel(status),
            icon: switch (status) {
              GoalStatus.paused => Icons.pause,
              GoalStatus.archived => Icons.inventory_2_outlined,
              _ => Icons.check_circle_outline,
            },
          ),
        if (progress.isTargetReached && status != GoalStatus.completed)
          const StatusChip(label: 'Target reached'),
        if (progress.isUnderfunded)
          const StatusChip(
            label: 'Underfunded',
            icon: Icons.warning_amber,
            isWarning: true,
          ),
        if (progress.isUncertain)
          const StatusChip(
            label: 'Uncertain',
            icon: Icons.help_outline,
            isWarning: true,
          ),
        if (progress.usages.any((usage) => usage.isReturned))
          const StatusChip(
            label: 'Payment returned',
            icon: Icons.undo,
            isWarning: true,
          ),
      ],
    );
  }
}

/// How far along a goal is. While it's uncertain, what may be there is paler.
/// The percentage is read out; no amount is.
class GoalBar extends StatelessWidget {
  const GoalBar({super.key, required this.progress});

  final GoalProgress progress;

  @override
  Widget build(BuildContext context) {
    final target = progress.goal.targetMinor;
    final least = (progress.progress.min / target).clamp(0.0, 1.0);
    final most = (progress.progress.max / target).clamp(0.0, 1.0);
    return Semantics(
      label: 'Progress ${percentLabel(progress)}',
      excludeSemantics: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(3),
        child: Grow(
          builder: (context, t) => SizedBox(
            height: 6,
            child: Stack(
              fit: StackFit.expand,
              children: [
                ColoredBox(color: RangaColors.raised),
                for (final (share, alpha) in [(most, 0.35), (least, 1.0)])
                  FractionallySizedBox(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: share * t,
                    child: ColoredBox(
                      color: RangaColors.primary.withValues(alpha: alpha),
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

/// A large amount under its label, hidden when amounts are.
class GoalFigure extends StatelessWidget {
  const GoalFigure({
    super.key,
    required this.overline,
    required this.amount,
    this.caption,
  });

  final String overline;
  final String amount;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          overline.toUpperCase(),
          semanticsLabel: overline,
          style: RangaText.overline,
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            amount,
            semanticsLabel: spokenAmount(amount),
            style: RangaText.hero.copyWith(fontSize: 34),
          ),
        ),
        if (caption case final text?) ...[
          const SizedBox(height: RangaSpacing.fine),
          Text(
            text,
            semanticsLabel: spokenAmount(text),
            style: RangaText.bodySmall,
          ),
        ],
      ],
    );
  }
}

/// A label and an amount, or other value, that may be hidden.
class GoalFact extends StatelessWidget {
  const GoalFact(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final name = Text(
      label,
      style: RangaText.body.copyWith(
        color: RangaColors.secondaryText,
        fontWeight: FontWeight.w400,
      ),
    );
    final style = RangaText.body.copyWith(fontWeight: FontWeight.w600);
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return Semantics(
      label: '$label, ${spokenAmount(value)}',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: isStacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  name,
                  const SizedBox(height: RangaSpacing.fine),
                  Text(value, style: style),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 2, child: name),
                  const SizedBox(width: RangaSpacing.base),
                  Expanded(
                    flex: 3,
                    child: Text(value, textAlign: TextAlign.end, style: style),
                  ),
                ],
              ),
      ),
    );
  }
}

/// A title over a line of detail, with an amount at its end, or under it at
/// large text. Amounts that may be hidden are read out as hidden.
class GoalLine extends StatelessWidget {
  const GoalLine({
    super.key,
    required this.title,
    required this.detail,
    required this.amount,
    this.warning,
    this.trailing,
  });

  final String title;
  final String detail;
  final String amount;
  final String? warning;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final figure = Text(amount, style: RangaText.figure);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: Semantics(
                label: [
                  title,
                  detail,
                  ?warning,
                  amount,
                ].map(spokenAmount).join(', '),
                excludeSemantics: true,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(title, style: RangaText.body),
                          if (detail.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(detail, style: RangaText.caption),
                          ],
                          if (warning case final text?) ...[
                            const SizedBox(height: 2),
                            Text(
                              text,
                              style: RangaText.caption.copyWith(
                                color: RangaColors.warningText,
                              ),
                            ),
                          ],
                          if (isStacked) ...[
                            const SizedBox(height: RangaSpacing.fine),
                            figure,
                          ],
                        ],
                      ),
                    ),
                    if (!isStacked) ...[
                      const SizedBox(width: RangaSpacing.base),
                      figure,
                    ],
                  ],
                ),
              ),
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
