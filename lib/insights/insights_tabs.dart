import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ledger/currency.dart';
import '../planned/due_dates.dart';
import '../theme/tunga_theme.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/motion.dart';
import 'progress.dart';
import 'trends.dart';
import 'month_bounds.dart';
import '../goals/debt_types.dart';
import '../goals/debt_widgets.dart' show DebtRow;
import '../goals/goal_types.dart';
import '../goals/goals_screen.dart' show GoalRow;

/// The views of Insights.
enum InsightsTab {
  month('Month'),
  trends('Trends'),
  progress('Progress'),
  toSpend('To spend');

  const InsightsTab(this.label);

  final String label;
}

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const List<String> _monthNames = [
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

/// A month's short name: from payday, the month most of its days are in.
String _short(DateTime month) => _months[namedMonth(month).month - 1];

/// A month's full name, the same way.
String _name(DateTime month) => _monthNames[namedMonth(month).month - 1];

/// Month, Trends, Progress and To spend, as one segmented switch.
class InsightsTabs extends StatelessWidget {
  const InsightsTabs({
    super.key,
    required this.selected,
    required this.onSelect,
  });

  final InsightsTab selected;
  final ValueChanged<InsightsTab> onSelect;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: TungaColors.raised,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.all(3),
        child: Row(
          children: [
            for (final tab in InsightsTab.values)
              Expanded(
                child: Semantics(
                  button: true,
                  selected: tab == selected,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onSelect(tab),
                    child: AnimatedContainer(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 180),
                      constraints: const BoxConstraints(
                        minHeight: TungaSpacing.tapTarget - 6,
                      ),
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: tab == selected ? TungaColors.card : null,
                        shape: const StadiumBorder(),
                        shadows: tab == selected
                            ? const [
                                BoxShadow(
                                  color: Color(0x14000000),
                                  blurRadius: 2,
                                  offset: Offset(0, 1),
                                ),
                              ]
                            : null,
                      ),
                      child: Text(
                        tab.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TungaText.body.copyWith(
                          fontWeight: FontWeight.w600,
                          color: tab == selected
                              ? TungaColors.text
                              : TungaColors.secondaryText,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The months a tab covers, where Month has its month switcher, with a menu
/// to choose another span.
class SpanPill extends StatelessWidget {
  const SpanPill({
    super.key,
    required this.months,
    required this.spans,
    required this.onChanged,
  });

  final int months;
  final List<int> spans;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<int>(
      tooltip: 'Choose how many months',
      initialValue: months,
      onSelected: onChanged,
      itemBuilder: (_) => [
        for (final span in spans)
          PopupMenuItem(value: span, child: Text('Last $span months')),
      ],
      child: Container(
        constraints: const BoxConstraints(minHeight: TungaSpacing.touchTarget),
        alignment: Alignment.center,
        padding: const EdgeInsets.only(left: 14, right: 8),
        decoration: ShapeDecoration(
          shape: StadiumBorder(side: BorderSide(color: TungaColors.border)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Shrinks only when a narrow phone has very large text.
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  'Last $months months',
                  maxLines: 1,
                  style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.expand_more, size: 20, color: TungaColors.secondaryText),
          ],
        ),
      ),
    );
  }
}

/// How amounts are written: hidden, or in full.
class _Format {
  const _Format(this.currency, this.isHidden);

  final String currency;
  final bool isHidden;

  String money(int minor) =>
      isHidden ? '$currency $hiddenAmount' : formatMoney(minor, currency);

  String signed(int minor) => isHidden
      ? hiddenAmount
      : '${minor < 0 ? '−' : '+'}'
            '${formatMoney(minor.abs(), currency).replaceFirst('$currency ', '')}';
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.overline,
    required this.currency,
    required this.figure,
    required this.spoken,
    this.line,
    this.countTo,
    this.formatCount,
  });

  final String overline;
  final String currency;
  final String figure;
  final String spoken;
  final Widget? line;

  /// When given, the figure counts up to it, written by [formatCount].
  final int? countTo;
  final String Function(int shown)? formatCount;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          overline.toUpperCase(),
          semanticsLabel: overline,
          style: TungaText.overline,
        ),
        const SizedBox(height: TungaSpacing.base),
        Semantics(
          container: true,
          label: spokenAmount('$overline, $spoken'),
          excludeSemantics: true,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    currency,
                    style: TungaText.currencyPrefix.copyWith(
                      color: TungaColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: TungaSpacing.base + 4),
                if (countTo case final value? when formatCount != null)
                  CountUp(
                    value: value,
                    format: (shown) =>
                        Text(formatCount!(shown), style: TungaText.hero),
                  )
                else
                  Text(figure, style: TungaText.hero),
              ],
            ),
          ),
        ),
        if (line != null) ...[const SizedBox(height: TungaSpacing.fine), line!],
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text, {this.color});

  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: spokenAmount(text),
    excludeSemantics: true,
    child: Text(
      text,
      style: TungaText.bodySmall.copyWith(
        color: color ?? TungaColors.secondaryText,
      ),
    ),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.trailing, this.action});

  final String title;
  final String? trailing;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: TungaSpacing.base,
      children: [
        Text(title, style: TungaText.sectionTitle),
        if (action case (final label, final onTap))
          TextButton(onPressed: onTap, child: Text(label))
        else if (trailing case final text?)
          Semantics(
            label: spokenAmount(text),
            excludeSemantics: true,
            child: Text(
              text,
              style: TungaText.bodySmall.copyWith(
                color: TungaColors.secondaryText,
              ),
            ),
          ),
      ],
    );
  }
}

/// A line of a list: what it is, a detail, and a figure on the right.
class _Row extends StatelessWidget {
  const _Row({
    required this.label,
    required this.trailing,
    this.detail,
    this.isFirst = false,
  });

  final String label;
  final String? detail;
  final Widget trailing;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TungaText.body),
        if (detail case final text?)
          Text(
            text,
            style: TungaText.caption.copyWith(color: TungaColors.secondaryText),
          ),
        if (stacked) ...[const SizedBox(height: 2), trailing],
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!isFirst) Divider(color: TungaColors.border, height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base + 4),
          child: Row(
            children: [
              Expanded(child: words),
              if (!stacked) ...[
                const SizedBox(width: TungaSpacing.base),
                trailing,
              ],
            ],
          ),
        ),
      ],
    );
  }
}

Text _figure(String text, {Color? color}) => Text(
  text,
  style: TungaText.figure.copyWith(fontWeight: FontWeight.w700, color: color),
);

const double _gap = TungaSpacing.screen * 2;

// -------------------------------------------------------------------- Trends

/// How months compare: the average month, each month's money in and out, the
/// biggest changes, who money went to, and what each account was charged.
class TrendsView extends StatelessWidget {
  const TrendsView({super.key, required this.trends, required this.isHidden});

  final Trends trends;
  final bool isHidden;

  @override
  Widget build(BuildContext context) {
    final format = _Format(trends.currency, isHidden);
    final whole = trends.wholeMonths;
    final averageIn = trends.averageIn;
    final averageOut = trends.averageOut;
    final children = <Widget>[];
    if (averageIn != null && averageOut != null) {
      final from = _name(whole.first.month);
      final to = _name(whole.last.month);
      final span = whole.length == 1 ? 'in $to' : '$from to $to';
      children.add(
        _Hero(
          overline: 'Average month',
          currency: trends.currency,
          figure: format.signed(averageIn - averageOut),
          countTo: isHidden ? null : averageIn - averageOut,
          formatCount: format.signed,
          spoken: format.money(averageIn - averageOut),
          line: _Line(
            '${format.money(averageIn)} in · ${format.money(averageOut)} '
            'out, $span',
          ),
        ),
      );
    } else {
      children.add(
        const _Line(
          'Trends compare whole months. They start once a whole month is '
          'recorded.',
        ),
      );
    }

    children.addAll([
      const SizedBox(height: _gap),
      const _Heading('In and out'),
      const SizedBox(height: TungaSpacing.screen),
      _TrendBars(months: trends.months, format: format),
    ]);

    final compared = trends.comparedMonth;
    if (compared != null && trends.changes.isNotEmpty) {
      children.addAll([
        const SizedBox(height: _gap),
        _Heading(
          'Biggest changes',
          trailing: '${_name(compared)} vs your average',
        ),
        const SizedBox(height: TungaSpacing.base),
        for (final (index, change) in trends.changes.take(3).indexed)
          _Row(
            isFirst: index == 0,
            label: change.name,
            detail:
                '${format.money(change.amount)} · usually '
                '${format.money(change.usual)}',
            trailing: _figure(
              isHidden
                  ? (change.difference > 0 ? '↑' : '↓')
                  : change.percent == null
                  ? 'New'
                  : '${change.difference > 0 ? '↑' : '↓'} '
                        '${change.percent!.abs()}%',
              color: change.difference > 0
                  ? TungaColors.warningText
                  : TungaColors.primary,
            ),
          ),
      ]);
    }

    if (trends.payees.isNotEmpty) {
      children.add(const SizedBox(height: _gap));
      children.add(_Payees(payees: trends.payees, format: format));
    }

    if (trends.feesByAccount.isNotEmpty) {
      children.addAll([
        const SizedBox(height: _gap),
        _Heading(
          'Fees by account',
          trailing: '${format.money(trends.feeTotal)} in all',
        ),
        const SizedBox(height: TungaSpacing.base),
        for (final (index, account) in trends.feesByAccount.indexed)
          _Row(
            isFirst: index == 0,
            label: account.name,
            detail: '${account.charged} charged',
            trailing: _figure(format.money(account.amount)),
          ),
      ]);
    }

    if (trends.missing.isNotEmpty) {
      children.addAll([
        const SizedBox(height: TungaSpacing.screen),
        _Line(
          'No rate for ${(trends.missing.toList()..sort()).join(', ')}, so '
          'some amounts are left out',
        ),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: staggered(children),
    );
  }
}

/// The top payees, with the rest a tap away.
class _Payees extends StatefulWidget {
  const _Payees({required this.payees, required this.format});

  final List<PayeeTotal> payees;
  final _Format format;

  @override
  State<_Payees> createState() => _PayeesState();
}

class _PayeesState extends State<_Payees> {
  static const int _top = 5;
  bool _showsAll = false;

  @override
  Widget build(BuildContext context) {
    final payees = widget.payees;
    final shown = _showsAll ? payees : payees.take(_top).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Heading(
          'Top payees',
          action: payees.length > _top
              ? (
                  _showsAll ? 'Show fewer' : 'See all',
                  () => setState(() => _showsAll = !_showsAll),
                )
              : null,
        ),
        const SizedBox(height: TungaSpacing.base),
        for (final (index, payee) in shown.indexed)
          _Row(
            isFirst: index == 0,
            label: payee.name,
            detail:
                '${payee.payments} payment${payee.payments == 1 ? '' : 's'}',
            trailing: _figure(widget.format.money(payee.amount)),
          ),
      ],
    );
  }
}

/// Each month's money in and out as a pair of bars. This month's are paler,
/// as it isn't over.
class _TrendBars extends StatelessWidget {
  const _TrendBars({required this.months, required this.format});

  final List<TrendMonth> months;
  final _Format format;

  @override
  Widget build(BuildContext context) {
    final spoken = [
      for (final month in months)
        '${_name(month.month)}'
            '${month.isCurrent ? ' so far' : ''}: '
            '${month.moneyIn == null ? 'unavailable' : '${format.money(month.moneyIn!)} in'}, '
            '${month.moneyOut == null ? 'unavailable' : '${format.money(month.moneyOut!)} out'}',
    ].join('. ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: spokenAmount('Money in and out by month. $spoken.'),
          excludeSemantics: true,
          child: SizedBox(
            height: 150,
            child: Grow(
              order: 1,
              builder: (context, t) => CustomPaint(
                painter: _BarsPainter(
                  months: months,
                  moneyIn: TungaColors.primary,
                  moneyOut: TungaColors.text,
                  ground: TungaColors.border,
                  grow: t,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: TungaSpacing.base),
        ExcludeSemantics(
          child: Row(
            children: [
              for (final month in months)
                Expanded(
                  child: Text(
                    _short(month.month),
                    textAlign: TextAlign.center,
                    style: TungaText.caption.copyWith(
                      color: TungaColors.secondaryText,
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: TungaSpacing.base + 4),
        ExcludeSemantics(
          child: Wrap(
            spacing: TungaSpacing.screen + 4,
            runSpacing: TungaSpacing.fine,
            children: [
              _Key('In', TungaColors.primary),
              _Key('Out', TungaColors.text),
              if (months.isNotEmpty && months.last.isCurrent)
                Text(
                  '${_short(months.last.month)} so far',
                  style: TungaText.bodySmall.copyWith(
                    color: TungaColors.secondaryText,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Key extends StatelessWidget {
  const _Key(this.label, this.color);

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      const SizedBox(width: TungaSpacing.base),
      Text(
        label,
        style: TungaText.bodySmall.copyWith(color: TungaColors.secondaryText),
      ),
    ],
  );
}

class _BarsPainter extends CustomPainter {
  const _BarsPainter({
    required this.months,
    required this.moneyIn,
    required this.moneyOut,
    required this.ground,
    this.grow = 1,
  });

  /// How far the bars have grown, from 0 to 1, each a little after the one
  /// before.
  final double grow;
  final List<TrendMonth> months;
  final Color moneyIn;
  final Color moneyOut;
  final Color ground;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()
        ..color = ground
        ..strokeWidth = 1,
    );
    if (months.isEmpty) return;
    final top = months.fold<int>(
      1,
      (best, month) =>
          math.max(best, math.max(month.moneyIn ?? 0, month.moneyOut ?? 0)),
    );
    final slot = size.width / months.length;
    final bar = math.min(16.0, slot * 0.28);
    for (final (index, month) in months.indexed) {
      final centre = slot * index + slot / 2;
      final alpha = month.isCurrent ? 0.45 : 1.0;
      // Left to right, each bar starting a little after the last.
      final lag = months.length <= 1 ? 0.0 : 0.4 * index / (months.length - 1);
      final grown = ((grow - lag) / (1 - lag)).clamp(0.0, 1.0);
      for (final (value, colour, side) in [
        (month.moneyIn, moneyIn, -1.0),
        (month.moneyOut, moneyOut, 1.0),
      ]) {
        if (value == null || value <= 0) continue;
        final height = size.height * value / top * grown;
        if (height <= 0) continue;
        final left = side < 0 ? centre - bar - 1 : centre + 1;
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(left, size.height - height, bar, height),
            topLeft: const Radius.circular(3),
            topRight: const Radius.circular(3),
          ),
          Paint()..color = colour.withValues(alpha: alpha),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_BarsPainter old) =>
      old.grow != grow ||
      old.months != months ||
      old.moneyIn != moneyIn ||
      old.moneyOut != moneyOut ||
      old.ground != ground;
}

// ------------------------------------------------------------------ Progress

/// The long view: net worth over the months, loans, and what's paid every
/// month.
class ProgressView extends StatelessWidget {
  const ProgressView({
    super.key,
    required this.progress,
    required this.isHidden,
    required this.onPlan,
    this.months,
    this.goals = const [],
    this.debts = const [],
  });

  final Progress progress;

  /// Goals being saved toward.
  final List<GoalProgress> goals;

  /// Goals of paying off loans.
  final List<DebtProgress> debts;
  final bool isHidden;

  /// The span chosen, to say when the records don't go back that far.
  final int? months;

  /// Opens a new planned payment for a cost spotted in the records.
  final ValueChanged<RecurringCost> onPlan;

  @override
  Widget build(BuildContext context) {
    final format = _Format(progress.currency, isHidden);
    final latest = progress.latest?.minor;
    final change = progress.change;
    final first = progress.netWorth.firstOrNull?.month;
    final children = <Widget>[
      _Hero(
        overline: 'Net worth',
        currency: progress.currency,
        figure: latest == null
            ? '—'
            : isHidden
            ? hiddenAmount
            : formatMoney(
                latest,
                progress.currency,
              ).replaceFirst('${progress.currency} ', ''),
        spoken: latest == null ? 'unavailable' : format.money(latest),
        countTo: isHidden ? null : latest,
        formatCount: (shown) => formatMoney(
          shown,
          progress.currency,
        ).replaceFirst('${progress.currency} ', ''),
        line: change == null || first == null
            ? null
            : _Line(
                '${change >= 0 ? '↑' : '↓'} ${format.money(change.abs())} '
                'since the end of ${_name(first)} ${namedMonth(first).year}',
                color: change >= 0
                    ? TungaColors.primary
                    : TungaColors.warningText,
              ),
      ),
    ];
    final points = progress.netWorth;
    final known = points.where((point) => point.minor != null).length;
    if (known >= 2) {
      children.addAll([
        const SizedBox(height: TungaSpacing.screen + 4),
        _NetWorthLine(points: points, format: format),
      ]);
      if (months case final span? when points.length < span) {
        final from = points.first.month;
        children.addAll([
          const SizedBox(height: TungaSpacing.fine),
          _Line(
            'Your records start in ${_monthNames[from.month - 1]} '
            '${from.year}, so this goes back no further',
          ),
        ]);
      }
    } else if (first != null) {
      // One month's end isn't a line yet: say why, rather than nothing.
      children.addAll([
        const SizedBox(height: TungaSpacing.screen),
        _Line(
          'Your records start in ${_monthNames[first.month - 1]} '
          '${first.year}. Each month that ends adds to the history.',
        ),
      ]);
    }

    if (progress.loans.isNotEmpty) {
      final left = <String, int>{};
      for (final loan in progress.loans) {
        left[loan.left.currency] =
            (left[loan.left.currency] ?? 0) + loan.left.minor;
      }
      children.addAll([
        const SizedBox(height: _gap),
        _Heading(
          'Loans',
          trailing:
              '${[for (final MapEntry(:key, :value) in left.entries) isHidden ? '$key $hiddenAmount' : formatMoney(value, key)].join(' + ')} left',
        ),
        const SizedBox(height: TungaSpacing.base),
        for (final (index, loan) in progress.loans.indexed)
          _LoanRow(loan: loan, isFirst: index == 0, isHidden: isHidden),
      ]);
    }

    if (goals.isNotEmpty || debts.isNotEmpty) {
      children.addAll([
        const SizedBox(height: _gap),
        const _Heading('Goals'),
        const SizedBox(height: TungaSpacing.base),
        for (final goal in goals) ...[
          Divider(color: TungaColors.border, height: 1),
          GoalRow(progress: goal, isHidden: isHidden),
        ],
        for (final debt in debts) ...[
          Divider(color: TungaColors.border, height: 1),
          DebtRow(progress: debt, isHidden: isHidden),
        ],
      ]);
    }

    final recurringMonthly = progress.recurringMonthly;
    if (progress.recurring.isNotEmpty || !progress.isRecurringComplete) {
      children.addAll([
        const SizedBox(height: _gap),
        _Heading(
          'Recurring',
          trailing: recurringMonthly == null
              ? 'Total unavailable'
              : '${format.money(recurringMonthly)} a month',
        ),
        if (!progress.isRecurringComplete) ...[
          const SizedBox(height: TungaSpacing.fine),
          _Line(
            'Missing exchange rates for '
            '${(progress.recurringMissing.toList()..sort()).join(', ')}. '
            'Some recurring costs are not included.',
          ),
        ],
        const SizedBox(height: TungaSpacing.base),
        for (final (index, cost) in progress.recurring.indexed)
          _Row(
            isFirst: index == 0,
            label: cost.name,
            detail: cost.isPlanned
                ? 'Planned · ${switch (cost.repeat) {
                    Repeat.weekly => 'weekly',
                    Repeat.yearly => 'yearly',
                    _ => 'monthly',
                  }}'
                : 'Looks monthly · not planned',
            trailing: cost.isPlanned
                ? _figure(format.money(cost.monthlyMinor))
                : OutlinedButton(
                    // The theme's buttons fill the width; this one sits in a row.
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, TungaSpacing.tapTarget),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                    onPressed: () => onPlan(cost),
                    child: const Text('Plan it'),
                  ),
          ),
      ]);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: staggered(children),
    );
  }
}

class _LoanRow extends StatelessWidget {
  const _LoanRow({
    required this.loan,
    required this.isFirst,
    required this.isHidden,
  });

  final LoanProgress loan;
  final bool isFirst;
  final bool isHidden;

  @override
  Widget build(BuildContext context) {
    final share = loan.repaidShare;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Row(
          isFirst: isFirst,
          label: loan.name,
          detail: share == null ? null : '${(share * 100).round()}% repaid',
          trailing: _figure(
            isHidden
                ? '${loan.left.currency} $hiddenAmount'
                : formatMoney(loan.left.minor, loan.left.currency),
          ),
        ),
        if (share != null)
          Padding(
            padding: const EdgeInsets.only(bottom: TungaSpacing.base),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: Grow(
                builder: (context, t) => LinearProgressIndicator(
                  value: share * t,
                  minHeight: 6,
                  color: TungaColors.primary,
                  backgroundColor: TungaColors.raised,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Net worth at each month's end as a line, ending with a dot on now.
class _NetWorthLine extends StatelessWidget {
  const _NetWorthLine({required this.points, required this.format});

  final List<NetWorthPoint> points;
  final _Format format;

  @override
  Widget build(BuildContext context) {
    final known = [for (final point in points) ?point.minor];
    final spoken = known.length < 2
        ? ''
        : 'Net worth from ${format.money(known.first)} to '
              '${format.money(known.last)} over ${points.length} months.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          container: true,
          label: spokenAmount(spoken),
          excludeSemantics: true,
          child: SizedBox(
            height: 130,
            child: Grow(
              order: 1,
              duration: const Duration(milliseconds: 900),
              builder: (context, t) => CustomPaint(
                painter: _NetWorthPainter(
                  points: points,
                  line: TungaColors.primary,
                  ground: TungaColors.border,
                  drawn: t,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: TungaSpacing.base),
        ExcludeSemantics(
          child: Row(
            children: [
              Text(
                _short(points.first.month),
                style: TungaText.caption.copyWith(
                  color: TungaColors.secondaryText,
                ),
              ),
              const Spacer(),
              Text(
                'Now',
                style: TungaText.caption.copyWith(
                  color: TungaColors.secondaryText,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: TungaSpacing.fine),
        const _Line('Each month\'s end, from your records'),
      ],
    );
  }
}

class _NetWorthPainter extends CustomPainter {
  const _NetWorthPainter({
    required this.points,
    required this.line,
    required this.ground,
    this.drawn = 1,
  });

  final List<NetWorthPoint> points;
  final Color line;
  final Color ground;

  /// How much of the line is drawn, from 0 to 1, as it draws itself in.
  final double drawn;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, size.height),
      Paint()
        ..color = ground
        ..strokeWidth = 1,
    );
    final values = [for (final point in points) ?point.minor];
    if (values.length < 2) return;
    final top = values.reduce(math.max);
    final bottom = values.reduce(math.min);
    final range = math.max(top - bottom, 1);
    const headroom = 8.0;
    final height = size.height - headroom * 2;
    Offset at(int index, int value) => Offset(
      size.width * index / (points.length - 1),
      headroom + height - height * (value - bottom) / range,
    );
    final path = Path();
    var started = false;
    Offset? last;
    for (final (index, point) in points.indexed) {
      final value = point.minor;
      if (value == null) continue;
      final spot = at(index, value);
      if (started) {
        path.lineTo(spot.dx, spot.dy);
      } else {
        path.moveTo(spot.dx, spot.dy);
        started = true;
      }
      last = spot;
    }
    var shown = path;
    if (drawn < 1) {
      // Only as far as it has drawn so far.
      shown = Path();
      for (final metric in path.computeMetrics()) {
        shown.addPath(
          metric.extractPath(0, metric.length * drawn),
          Offset.zero,
        );
      }
    }
    canvas.drawPath(
      shown,
      Paint()
        ..color = line
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
    if (last != null && drawn >= 1) {
      canvas.drawCircle(last, 5, Paint()..color = line);
    }
  }

  @override
  bool shouldRepaint(_NetWorthPainter old) =>
      old.drawn != drawn ||
      old.points != points ||
      old.line != line ||
      old.ground != ground;
}
