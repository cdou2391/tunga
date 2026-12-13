import 'package:flutter/material.dart';

import '../goals/goal_widgets.dart' show GoalFigure;
import '../ledger/currency.dart';
import '../theme/tunga_theme.dart';
import '../widgets/figure_parts.dart';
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

  /// The currencies whose breakdown is open.
  final _open = <String>{};

  void _toggle(String currency) => setState(
    () =>
        _open.contains(currency) ? _open.remove(currency) : _open.add(currency),
  );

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
    bool isShort(ToSpendFigures figures) => (figures.shortfallMinor ?? 0) > 0;
    // What can be spent leads; a currency that's short follows as a card.
    final full = [
      for (final figures in toSpend.currencies)
        if (!isShort(figures)) figures,
    ];
    final short = [
      for (final figures in toSpend.currencies)
        if (isShort(figures)) figures,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (index, figures) in full.indexed) ...[
          if (index > 0) ...[
            const SizedBox(height: TungaSpacing.screen + 8),
            Divider(color: TungaColors.border, height: 1),
            const SizedBox(height: TungaSpacing.screen + 8),
          ],
          ..._currency(figures),
        ],
        for (final (index, figures) in short.indexed) ...[
          if (full.isNotEmpty || index > 0)
            const SizedBox(height: TungaSpacing.screen + 4),
          _short(figures),
        ],
        const SizedBox(height: TungaSpacing.screen + 8),
        Divider(color: TungaColors.border, height: 1),
        _how(),
      ],
    );
  }

  /// A currency with something to spend: the figure, its day's share and
  /// cycle, a bar of where the recorded money goes, and how it adds up.
  List<Widget> _currency(ToSpendFigures figures) {
    final currency = figures.currency;
    final spendable = figures.spendableMinor;
    final days = widget.toSpend.daysLeft;
    final cycle = 'until $_cycleEnd · $days ${days == 1 ? 'day' : 'days'}';
    final caption = spendable == null
        ? 'Needs an exchange rate.'
        : figures.isProvisional
        ? 'Provisional'
        : null;
    return [
      if (spendable == null || widget.isHidden)
        GoalFigure(
          overline: 'Safe to spend',
          amount: spendable == null ? '—' : _money(spendable, currency),
          caption: caption,
        )
      else
        HeroFigure(
          overline: 'Safe to spend',
          minor: spendable,
          currency: currency,
          caption: caption,
        ),
      const SizedBox(height: TungaSpacing.base + 4),
      Wrap(
        spacing: TungaSpacing.base,
        runSpacing: TungaSpacing.base,
        children: [
          if (figures.dailyMinor case final daily?)
            _Pill(text: '${_money(daily, currency)} for today', isFilled: true),
          _Pill(text: cycle),
        ],
      ),
      if (figures.leftTodayMinor case final left?) ...[
        const SizedBox(height: TungaSpacing.base),
        Text(
          _today(figures.spentTodayMinor, left, currency),
          semanticsLabel: spokenAmount(
            _today(figures.spentTodayMinor, left, currency),
          ),
          style: TungaText.caption.copyWith(
            color: left < 0 ? TungaColors.warningText : null,
          ),
        ),
      ],
      if (spendable != null) ...[
        const SizedBox(height: TungaSpacing.screen + 8),
        _split(figures),
      ],
      const SizedBox(height: TungaSpacing.base),
      Divider(color: TungaColors.border, height: 1),
      _Toggle(
        label: 'How it adds up',
        isOpen: _open.contains(currency),
        onTap: () => _toggle(currency),
      ),
      if (_open.contains(currency)) ..._breakdown(figures),
    ];
  }

  /// How today's budget stands: what's been spent from it, and what's left
  /// or over.
  String _today(int spent, int left, String currency) => spent == 0
      ? 'Nothing spent from it yet today'
      : 'Spent ${_money(spent, currency)} today · '
            '${left < 0 ? '${_money(-left, currency)} over' : '${_money(left, currency)} left'}';

  /// Where the recorded money goes: a bar in four parts and what each is.
  Widget _split(ToSpendFigures figures) {
    final currency = figures.currency;
    final parts = [
      (
        'Safe to spend',
        figures.spendableMinor!,
        TungaColors.primary,
        null as ToSpendLink?,
      ),
      (
        'Essential budgets',
        figures.essentialMinor ?? 0,
        TungaColors.text,
        ToSpendLink.budgets,
      ),
      (
        'Safety cushion',
        figures.cushionMinor ?? 0,
        TungaColors.tertiaryText,
        ToSpendLink.cushion,
      ),
      (
        'Planned and goals',
        figures.goalsMinor + figures.commitmentsMinor,
        TungaColors.secondaryText,
        ToSpendLink.planned,
      ),
    ];
    final whole = parts.fold(0, (sum, part) => sum + part.$2);
    Widget legend(int index) {
      final (label, minor, colour, link) = parts[index];
      final notSet =
          link == ToSpendLink.cushion && figures.cushionMinor == null;
      final amount = notSet ? 'Not set' : _money(minor, currency);
      return Expanded(
        child: MergeSemantics(
          child: InkWell(
            onTap: link == null ? null : () => widget.onOpen(link, currency),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: colour,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                  const SizedBox(width: TungaSpacing.base + 2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: TungaText.bodySmall.copyWith(
                            color: TungaColors.secondaryText,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          amount,
                          semanticsLabel: spokenAmount(amount),
                          style: TungaText.body.copyWith(
                            fontWeight: FontWeight.w700,
                            color: notSet ? TungaColors.primary : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (whole > 0)
          ExcludeSemantics(
            child: SizedBox(
              height: 10,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, (_, minor, colour, _)) in parts.indexed)
                    if (minor > 0) ...[
                      if (index > 0 &&
                          parts.take(index).any((part) => part.$2 > 0))
                        const SizedBox(width: 3),
                      Expanded(
                        // Never so thin it disappears.
                        flex: (minor * 1000 / whole).round().clamp(8, 1000),
                        child: DecoratedBox(
                          key: ValueKey('split-$index'),
                          decoration: BoxDecoration(
                            color: colour,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ],
                ],
              ),
            ),
          ),
        const SizedBox(height: TungaSpacing.base),
        Text(
          'of ${_money(figures.recordedMinor, currency)} recorded',
          style: TungaText.bodySmall.copyWith(color: TungaColors.secondaryText),
        ),
        const SizedBox(height: TungaSpacing.base + 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            legend(0),
            const SizedBox(width: TungaSpacing.base),
            legend(1),
          ],
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            legend(2),
            const SizedBox(width: TungaSpacing.base),
            legend(3),
          ],
        ),
      ],
    );
  }

  /// A currency with more set aside than recorded: how much it's short, what
  /// it needs against what's there, and the breakdown when opened.
  Widget _short(ToSpendFigures figures) {
    final currency = figures.currency;
    final shortfall = figures.shortfallMinor!;
    final needed = figures.recordedMinor + shortfall;
    // Only planned payments asked for it, so it's what they come to.
    final onlyPlanned =
        figures.goalsMinor == 0 &&
        (figures.essentialMinor ?? 0) == 0 &&
        (figures.cushionMinor ?? 0) == 0;
    final isOpen = _open.contains(currency);
    final ink = TungaColors.warningText;
    return Material(
      color: TungaColors.warningSurface,
      borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: isOpen,
            child: InkWell(
              onTap: () => _toggle(currency),
              child: Padding(
                padding: const EdgeInsets.all(TungaSpacing.screen),
                child: Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: ink.withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          currency,
                          style: TungaText.bodySmall.copyWith(
                            color: ink,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: TungaSpacing.screen - 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${_money(shortfall, currency)} short',
                            style: TungaText.sectionTitle.copyWith(color: ink),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${_money(needed, currency)} '
                            '${onlyPlanned ? 'planned' : 'needed'} · '
                            '${_money(figures.recordedMinor, currency)} recorded',
                            style: TungaText.bodySmall.copyWith(color: ink),
                          ),
                        ],
                      ),
                    ),
                    Icon(
                      isOpen ? Icons.expand_less : Icons.expand_more,
                      color: ink,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TungaSpacing.screen,
                0,
                TungaSpacing.screen,
                TungaSpacing.base,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _breakdown(figures),
              ),
            ),
        ],
      ),
    );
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
      _Toggle(
        label: "How it's worked out",
        isOpen: _showsHow,
        onTap: () => setState(() => _showsHow = !_showsHow),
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

/// A row that opens and closes what's under it.
class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.isOpen,
    required this.onTap,
  });

  final String label;
  final bool isOpen;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    expanded: isOpen,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TungaText.body.copyWith(
                  color: TungaColors.secondaryText,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(
              isOpen ? Icons.expand_less : Icons.expand_more,
              color: TungaColors.secondaryText,
            ),
          ],
        ),
      ),
    ),
  );
}

/// A rounded label: filled in the accent's tint, or outlined.
class _Pill extends StatelessWidget {
  const _Pill({required this.text, this.isFilled = false});

  final String text;
  final bool isFilled;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: ShapeDecoration(
      color: isFilled ? TungaColors.iconTint : null,
      shape: StadiumBorder(
        side: isFilled
            ? BorderSide.none
            : BorderSide(color: TungaColors.border),
      ),
    ),
    child: Text(
      text,
      semanticsLabel: spokenAmount(text),
      style: TungaText.body.copyWith(
        color: isFilled ? TungaColors.primary : TungaColors.secondaryText,
        fontWeight: isFilled ? FontWeight.w700 : FontWeight.w500,
      ),
    ),
  );
}
