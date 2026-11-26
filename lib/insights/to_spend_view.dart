import 'package:flutter/material.dart';

import '../goals/goal_widgets.dart' show GoalFigure;
import '../ledger/currency.dart';
import '../theme/tunga_theme.dart';
import '../widgets/hidden_amount.dart';
import 'month_bounds.dart';
import 'to_spend.dart';

/// Where a To spend line leads.
enum ToSpendLink { accounts, goals, planned, budgets, cushion }

/// The To spend tab: what's safe to spend for the rest of the cycle, a
/// currency at a time, with how it's worked out and what makes it less
/// certain. A guide from what tunga records, never a promise.
class ToSpendView extends StatefulWidget {
  const ToSpendView({
    super.key,
    required this.toSpend,
    required this.isHidden,
    required this.onOpen,
  });

  final ToSpend toSpend;
  final bool isHidden;

  /// Opens where a line leads; for [ToSpendLink.cushion], in that currency.
  final void Function(ToSpendLink link, String currency) onOpen;

  @override
  State<ToSpendView> createState() => _ToSpendViewState();
}

class _ToSpendViewState extends State<ToSpendView> {
  bool _showsHow = false;

  String _money(int minor, String currency) => widget.isHidden
      ? '$currency $hiddenAmount'
      : formatMoney(minor, currency);

  String get _cycleEnd => shortDay(lastDay(widget.toSpend.bounds));

  @override
  Widget build(BuildContext context) {
    final toSpend = widget.toSpend;
    if (toSpend.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: TungaSpacing.screen),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Add an account you spend from, such as your MoMo wallet or '
              "bank account, to see what's safe to spend.",
              style: TungaText.body.copyWith(color: TungaColors.secondaryText),
            ),
            const SizedBox(height: TungaSpacing.base),
            TextButton(
              onPressed: () => widget.onOpen(ToSpendLink.accounts, ''),
              child: const Text('Accounts'),
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, figures) in toSpend.currencies.indexed) ...[
          if (index > 0) ...[
            const SizedBox(height: TungaSpacing.screen + 8),
            Divider(color: TungaColors.border, height: 1),
            const SizedBox(height: TungaSpacing.screen + 8),
          ],
          ..._currency(figures),
        ],
        const SizedBox(height: TungaSpacing.screen + 8),
        Divider(color: TungaColors.border, height: 1),
        _how(),
      ],
    );
  }

  List<Widget> _currency(ToSpendFigures figures) {
    final currency = figures.currency;
    final spendable = figures.spendableMinor;
    final shortfall = figures.shortfallMinor ?? 0;
    final days = figures.daysLeft;
    final dayWord = days == 1 ? 'day' : 'days';
    final String overline;
    final String amount;
    final String caption;
    if (!figures.isAvailable) {
      overline = 'Safe to spend';
      amount = '—';
      caption = 'Needs an exchange rate, so it isn\'t shown.';
    } else if (shortfall > 0) {
      overline = 'Short';
      amount = _money(shortfall, currency);
      caption = 'More is set aside than is recorded.';
    } else {
      overline = 'Safe to spend';
      amount = _money(spendable!, currency);
      caption = figures.isProvisional
          ? 'Provisional: ${_provisionalReason(figures)}.'
          : 'Until $_cycleEnd, from what tunga records.';
    }
    return [
      GoalFigure(overline: overline, amount: amount, caption: caption),
      if (figures.isAvailable) ...[
        const SizedBox(height: TungaSpacing.screen),
        _Guide(
          title: shortfall > 0
              ? 'Nothing to spread over the $days $dayWord left'
              : 'About ${_money(figures.dailyMinor!, currency)} a day',
          detail: shortfall > 0
              ? 'Until $_cycleEnd'
              : 'Suggested average for the $days $dayWord to $_cycleEnd',
        ),
      ],
      const SizedBox(height: TungaSpacing.screen + 8),
      _Heading('How it adds up'),
      ..._breakdown(figures),
      if (_notes(figures) case final notes when notes.isNotEmpty) ...[
        const SizedBox(height: TungaSpacing.screen + 8),
        _Heading('Worth knowing'),
        ...notes,
      ],
      if (figures.essentials.isNotEmpty) ...[
        const SizedBox(height: TungaSpacing.screen + 8),
        _Heading('Essential budgets'),
        for (final essential in figures.essentials) ...[
          Divider(color: TungaColors.border, height: 1),
          _Line(
            title: essential.budget.name,
            detail: essential.remainingMinor == null
                ? 'Needs an exchange rate'
                : [
                    '${_money(essential.remainingMinor!, currency)} left',
                    if (essential.linkedOutstandingMinor > 0)
                      '${_money(essential.linkedOutstandingMinor, currency)} '
                          'in planned payments',
                  ].join(' · '),
            amount: essential.extraMinor == null
                ? '—'
                : _money(essential.extraMinor!, currency),
            onTap: () => widget.onOpen(ToSpendLink.budgets, currency),
          ),
        ],
        Divider(color: TungaColors.border, height: 1),
      ],
    ];
  }

  String _provisionalReason(ToSpendFigures figures) {
    final cushion = figures.issues.contains(ToSpendIssue.missingCushion);
    final essentials = figures.issues.contains(ToSpendIssue.noEssentialBudgets);
    if (cushion && essentials) return 'no safety cushion or essential budget';
    return cushion ? 'no safety cushion set' : 'no essential budget';
  }

  List<Widget> _breakdown(ToSpendFigures figures) {
    final currency = figures.currency;
    final accounts = figures.accountCount;
    final commitments = figures.commitments.length;
    final next = figures.commitments.isEmpty
        ? null
        : figures.commitments
              .where((occurrence) => occurrence.remainingMinor > 0)
              .firstOrNull;
    final essential = figures.essentialMinor;
    final flexible = figures.flexibleMinor;
    final shortfall = figures.shortfallMinor ?? 0;
    return [
      Divider(color: TungaColors.border, height: 1),
      _Line(
        title: 'Recorded',
        detail: accounts == 1 ? 'In 1 account' : 'In $accounts accounts',
        amount: _money(figures.recordedMinor, currency),
        onTap: () => widget.onOpen(ToSpendLink.accounts, currency),
      ),
      if (figures.goalsMinor > 0)
        _Line(
          title: 'Less goals',
          detail: 'Reserved in these accounts',
          amount: '− ${_money(figures.goalsMinor, currency)}',
          onTap: () => widget.onOpen(ToSpendLink.goals, currency),
        ),
      if (figures.overdueMinor > 0)
        _Line(
          title: 'Less overdue payments',
          detail: 'Planned, still to pay',
          amount: '− ${_money(figures.overdueMinor, currency)}',
          isWarning: true,
          onTap: () => widget.onOpen(ToSpendLink.planned, currency),
        ),
      _Line(
        title: 'Less planned payments',
        detail: figures.dueMinor == 0
            ? 'None due by $_cycleEnd'
            : [
                if (commitments == 1) '1 payment' else '$commitments payments',
                if (next != null) 'next ${shortDay(next.dueOn)}',
              ].join(' · '),
        amount: '− ${_money(figures.dueMinor, currency)}',
        onTap: () => widget.onOpen(ToSpendLink.planned, currency),
      ),
      _Line(
        title: 'Less essential budgets',
        detail: figures.essentials.isEmpty
            ? 'None yet'
            : 'Beyond their planned payments',
        amount: essential == null ? '—' : '− ${_money(essential, currency)}',
        onTap: () => widget.onOpen(ToSpendLink.budgets, currency),
      ),
      _Line(
        title: 'Less safety cushion',
        detail: figures.cushionMinor == null ? 'Not set' : 'Kept aside',
        amount: figures.cushionMinor == null
            ? 'Set'
            : '− ${_money(figures.cushionMinor!, currency)}',
        onTap: () => widget.onOpen(ToSpendLink.cushion, currency),
      ),
      Divider(color: TungaColors.text, height: 1),
      _Line(
        title: shortfall > 0 ? 'Short' : 'Safe to spend',
        amount: flexible == null
            ? '—'
            : shortfall > 0
            ? '− ${_money(shortfall, currency)}'
            : _money(flexible, currency),
        isTotal: true,
        isWarning: shortfall > 0,
      ),
    ];
  }

  List<Widget> _notes(ToSpendFigures figures) {
    final currency = figures.currency;
    final notes = <Widget>[];
    for (final issue in ToSpendIssue.values) {
      if (!figures.issues.contains(issue)) continue;
      final (text, action, link) = switch (issue) {
        ToSpendIssue.missingCushion => (
          'No safety cushion set. A cushion keeps some money aside for '
              'surprises; zero is a choice too.',
          'Set cushion',
          ToSpendLink.cushion,
        ),
        ToSpendIssue.noEssentialBudgets => (
          "No essential budgets in $currency, so spending you need, such as "
              "food, isn't set aside.",
          'Budgets',
          ToSpendLink.budgets,
        ),
        ToSpendIssue.missingRates => (
          'An essential budget has spending in another currency with no '
              'rate for that day.',
          'Budgets',
          ToSpendLink.budgets,
        ),
        ToSpendIssue.possibleOverlap => (
          'A planned payment in an essential budget no longer matches it, '
              'so both are set aside in full.',
          'Budgets',
          ToSpendLink.budgets,
        ),
        ToSpendIssue.underfundedGoals => (
          'Goals have more reserved in an account than it holds; only what '
              'it holds is counted.',
          'Goals',
          ToSpendLink.goals,
        ),
        ToSpendIssue.goalsAndPlans => (
          'A planned payment you mean to pay with goal money is set aside '
              'twice here, so this may be on the low side.',
          null,
          null,
        ),
        ToSpendIssue.negativeBalance => (
          'An account is below zero, which lowers this.',
          'Accounts',
          ToSpendLink.accounts,
        ),
      };
      notes.add(
        _Note(
          text: text,
          action: action,
          onAction: link == null ? null : () => widget.onOpen(link, currency),
        ),
      );
    }
    return notes;
  }

  Widget _how() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Semantics(
        button: true,
        expanded: _showsHow,
        child: InkWell(
          onTap: () => setState(() => _showsHow = !_showsHow),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    "How it's worked out",
                    style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(_showsHow ? Icons.expand_less : Icons.expand_more),
              ],
            ),
          ),
        ),
      ),
      if (_showsHow)
        Text(
          'Money recorded in your wallets, bank accounts, cash and prepaid '
          'cards, less goal money they hold, planned payments due by '
          '$_cycleEnd (overdue ones too), what essential budgets still need '
          'beyond their planned payments, and your safety cushion. Spending '
          'already made is in the recorded balances, so it isn\'t taken off '
          'twice. Expected income counts once it arrives. Each currency is '
          'worked out on its own.\n\n'
          "It's a guide from what tunga records, not a balance from your bank "
          'or provider, and it never stops a payment.',
          style: TungaText.bodySmall,
        ),
    ],
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);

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

/// The daily guide: an average, said as one.
class _Guide extends StatelessWidget {
  const _Guide({required this.title, required this.detail});

  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          semanticsLabel: spokenAmount(title),
          style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 2),
        Text(detail, style: TungaText.caption),
      ],
    ),
  );
}

/// One line of the breakdown: what it is, and its amount, wrapping at large
/// text rather than squeezing either.
class _Line extends StatelessWidget {
  const _Line({
    required this.title,
    required this.amount,
    this.detail,
    this.onTap,
    this.isTotal = false,
    this.isWarning = false,
  });

  final String title;
  final String? detail;
  final String amount;
  final VoidCallback? onTap;
  final bool isTotal;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final weight = isTotal ? FontWeight.w700 : FontWeight.w400;
    final color = isWarning ? TungaColors.error : null;
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: TungaSpacing.tapTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: TungaText.body.copyWith(
                            fontWeight: weight,
                            color: color,
                          ),
                        ),
                        if (detail case final detail?)
                          Text(
                            detail,
                            semanticsLabel: spokenAmount(detail),
                            style: TungaText.caption,
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: TungaSpacing.base),
                  Flexible(
                    child: Text(
                      amount,
                      textAlign: TextAlign.end,
                      semanticsLabel: spokenAmount(
                        amount.replaceAll('−', 'less'),
                      ),
                      style: TungaText.figure.copyWith(
                        fontWeight: isTotal ? FontWeight.w700 : null,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Something worth knowing about the figure, in words, with an icon so it
/// never relies on color.
class _Note extends StatelessWidget {
  const _Note({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(
            Icons.info_outline,
            size: 20,
            color: TungaColors.secondaryText,
          ),
        ),
        const SizedBox(width: TungaSpacing.base + 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text, style: TungaText.bodySmall),
              if (action != null && onAction != null)
                TextButton(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    alignment: Alignment.centerLeft,
                  ),
                  onPressed: onAction,
                  child: Text(action!),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
