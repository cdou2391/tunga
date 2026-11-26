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
    final shortfall = figures.shortfallMinor ?? 0;
    final String overline;
    final String amount;
    String? caption;
    if (!figures.isAvailable) {
      overline = 'Safe to spend';
      amount = '—';
      caption = 'Needs an exchange rate.';
    } else if (shortfall > 0) {
      overline = 'Short';
      amount = _money(shortfall, currency);
    } else {
      overline = 'Safe to spend';
      amount = _money(figures.spendableMinor!, currency);
      if (figures.isProvisional) caption = 'Provisional';
    }
    return [
      GoalFigure(overline: overline, amount: amount, caption: caption),
      if (figures.isAvailable && shortfall == 0) ...[
        const SizedBox(height: TungaSpacing.base + 4),
        Text(
          'About ${_money(figures.dailyMinor!, currency)} a day',
          semanticsLabel: spokenAmount(
            'About ${_money(figures.dailyMinor!, currency)} a day',
          ),
          style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
        ),
      ],
      if (figures.cushionMinor == null) ...[
        const SizedBox(height: TungaSpacing.base),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => widget.onOpen(ToSpendLink.cushion, currency),
            icon: const Icon(Icons.add, size: 20),
            label: const Text('Set safety cushion'),
          ),
        ),
      ],
      const SizedBox(height: TungaSpacing.screen + 8),
      _Heading('How it adds up'),
      ..._breakdown(figures),
    ];
  }

  List<Widget> _breakdown(ToSpendFigures figures) {
    final currency = figures.currency;
    final essential = figures.essentialMinor;
    final flexible = figures.flexibleMinor;
    final shortfall = figures.shortfallMinor ?? 0;
    String less(int minor) => '− ${_money(minor, currency)}';
    return [
      Divider(color: TungaColors.border, height: 1),
      _Line(
        title: 'Recorded',
        amount: _money(figures.recordedMinor, currency),
        onTap: () => widget.onOpen(ToSpendLink.accounts, currency),
      ),
      if (figures.goalsMinor > 0)
        _Line(
          title: 'Less goals',
          amount: less(figures.goalsMinor),
          onTap: () => widget.onOpen(ToSpendLink.goals, currency),
        ),
      if (figures.overdueMinor > 0)
        _Line(
          title: 'Less overdue payments',
          amount: less(figures.overdueMinor),
          isWarning: true,
          onTap: () => widget.onOpen(ToSpendLink.planned, currency),
        ),
      _Line(
        title: 'Less planned payments',
        amount: less(figures.dueMinor),
        onTap: () => widget.onOpen(ToSpendLink.planned, currency),
      ),
      _Line(
        title: 'Less essential budgets',
        amount: essential == null ? '—' : less(essential),
        onTap: () => widget.onOpen(ToSpendLink.budgets, currency),
      ),
      _Line(
        title: 'Less safety cushion',
        amount: figures.cushionMinor == null
            ? 'Not set'
            : less(figures.cushionMinor!),
        onTap: () => widget.onOpen(ToSpendLink.cushion, currency),
      ),
      Divider(color: TungaColors.text, height: 1),
      _Line(
        title: shortfall > 0 ? 'Short' : 'Safe to spend',
        amount: flexible == null
            ? '—'
            : shortfall > 0
            ? less(shortfall)
            : _money(flexible, currency),
        isTotal: true,
        isWarning: shortfall > 0,
      ),
    ];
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
          'cards, less goal money reserved in them, planned payments due by '
          '$_cycleEnd (overdue ones too), what essential budgets still need '
          'beyond the planned payments in them, and your safety cushion. '
          'Spending already made is in the recorded balances, so it isn\'t '
          'taken off twice. Expected income counts once it arrives. Each '
          'currency is worked out on its own, and the daily amount is what\'s '
          'safe to spend shared over the days left, today included.\n\n'
          'It says provisional while no safety cushion or essential budget is '
          'set. With no exchange rate for something an essential budget '
          'counts, it shows no figure rather than one that\'s too high. A '
          'planned payment you mean to pay with goal money is taken off twice, '
          'so the figure may be on the low side.\n\n'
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

/// One line of the breakdown: what it is, and its amount, wrapping at large
/// text rather than squeezing either.
class _Line extends StatelessWidget {
  const _Line({
    required this.title,
    required this.amount,
    this.onTap,
    this.isTotal = false,
    this.isWarning = false,
  });

  final String title;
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
