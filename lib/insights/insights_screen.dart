import 'package:flutter/material.dart';

import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../planned/due_dates.dart';
import '../planned/planned_labels.dart';
import '../planned/planned_payments_screen.dart';
import '../planned/planned_types.dart';
import '../theme/ranga_theme.dart';
import '../transactions/activities_screen.dart';
import '../transactions/month_calendar.dart';
import '../widgets/hidden_amount.dart';
import 'insights_data.dart';
import 'money_figures.dart';
import 'month_bounds.dart';
import 'pace_chart.dart';
import 'still_due.dart';

/// What came in, what went out, what's still due and where it went, one
/// month at a time, from the month of the first transaction to this one.
class InsightsScreen extends StatefulWidget {
  const InsightsScreen({
    super.key,
    required this.ledger,
    this.payments,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.reportingCurrency = 'RWF',
    this.refreshCount = 0,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final PaymentOrchestrator? payments;

  /// Shared with Home: hiding balances on one hides them on both.
  final BalancePrivacyStore privacyStore;
  final String reportingCurrency;

  /// When this changes, the screen works its figures out again.
  final int refreshCount;
  final DateTime Function() now;

  @override
  State<InsightsScreen> createState() => _InsightsScreenState();
}

class _InsightsScreenState extends State<InsightsScreen> {
  static const int _topCategories = 5;

  late DateTime _month = monthBounds(widget.now()).from;
  DateTime? _firstAt;
  bool _isHidden = false;
  bool _showsAllCategories = false;
  final Map<DateTime, InsightsData> _cache = {};
  InsightsData? _data;

  @override
  void initState() {
    super.initState();
    _load();
    _loadPrivacy();
  }

  @override
  void didUpdateWidget(InsightsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount ||
        oldWidget.reportingCurrency != widget.reportingCurrency) {
      _cache.clear();
      _load();
      _loadPrivacy();
    }
  }

  /// Works out the month shown, unless it already has been since the data
  /// last changed.
  void _load() {
    final now = widget.now();
    _firstAt = widget.ledger.firstTransactionAt();
    final latest = monthBounds(now).from;
    if (_month.isAfter(latest)) _month = latest;
    _data = _cache[_month] ??= loadInsights(
      ledger: widget.ledger,
      month: _month,
      now: now,
      currency: widget.reportingCurrency,
      firstTransactionAt: _firstAt,
    );
  }

  Future<void> _loadPrivacy() async {
    try {
      final isHidden = await widget.privacyStore.isHidden();
      if (mounted && isHidden != _isHidden) {
        setState(() => _isHidden = isHidden);
      }
    } on Exception {
      // Amounts show if the choice can't be read.
    }
  }

  Future<void> _togglePrivacy() async {
    final isHidden = !_isHidden;
    setState(() => _isHidden = isHidden);
    try {
      await widget.privacyStore.setHidden(isHidden);
    } on Exception {
      // It still applies until the app closes.
    }
  }

  bool get _canGoBack {
    final first = _firstAt;
    return first != null && _month.isAfter(monthBounds(first.toLocal()).from);
  }

  bool get _canGoOn => _month.isBefore(monthBounds(widget.now()).from);

  void _move(int months) {
    setState(() {
      _month = DateTime(_month.year, _month.month + months);
      _showsAllCategories = false;
      _load();
    });
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return;
    setState(() {
      _cache.clear();
      _load();
    });
  }

  void _openCategory(CategorySpend category) => _push(
    ActivitiesScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      showsCalendar: true,
      initialMonth: _month,
      categoryId: category.key,
      title: category.name,
      now: widget.now,
    ),
  );

  void _openFees() => _push(
    ActivitiesScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      showsCalendar: true,
      initialMonth: _month,
      initialTypeFilter: 'Fees',
      title: 'Fees',
      now: widget.now,
    ),
  );

  void _openPlanned() => _push(
    PlannedPaymentsScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      now: widget.now,
    ),
  );

  String _money(Money money) => _amount(money.minor, money.currency);

  String _amount(int minor, String currency) =>
      _isHidden ? '$currency $hiddenAmount' : formatMoney(minor, currency);

  String _amounts(Map<String, int> amounts) => _isHidden
      ? [
          for (final MapEntry(key: code, value: minor) in amounts.entries)
            if (minor != 0) '$code $hiddenAmount',
        ].join(' + ')
      : formatAmounts(amounts);

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: RangaSpacing.gutter,
        title: Text('Insights', style: RangaText.screenTitle),
        actions: [
          IconButton(
            onPressed: _togglePrivacy,
            tooltip: _isHidden ? 'Show amounts' : 'Hide amounts',
            icon: Icon(
              _isHidden
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
              size: 20,
            ),
            style: IconButton.styleFrom(
              fixedSize: const Size.square(RangaSpacing.tapTarget),
              foregroundColor: RangaColors.text,
              side: BorderSide(color: RangaColors.border),
            ),
          ),
          const SizedBox(width: RangaSpacing.gutter),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          // Clear of the floating bar, with rows scrolling under it.
          padding: EdgeInsets.fromLTRB(
            RangaSpacing.gutter,
            RangaSpacing.fine,
            RangaSpacing.gutter,
            MediaQuery.paddingOf(context).bottom + RangaSpacing.navClearance,
          ),
          children: [
            _MonthSwitcher(
              month: _month,
              onPrevious: _canGoBack ? () => _move(-1) : null,
              onNext: _canGoOn ? () => _move(1) : null,
            ),
            if (_firstAt == null || data == null)
              Padding(
                padding: const EdgeInsets.all(RangaSpacing.screen * 2),
                child: Text(
                  'Nothing recorded yet.',
                  textAlign: TextAlign.center,
                  style: RangaText.body.copyWith(
                    color: RangaColors.secondaryText,
                  ),
                ),
              )
            else ...[
              _summary(data),
              if (!data.stillDue.isEmpty) _stillDue(data),
              if (data.report.categories?.isNotEmpty ?? true)
                _whereItWent(data),
              if (_showsPace(data)) _pace(data),
              _fees(data),
            ],
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- Summary

  Widget _summary(InsightsData data) {
    final report = data.report;
    String figure(ReportedMoney money, {bool signed = false}) {
      final total = money.total;
      if (total == null) return '—';
      final text = _money(total);
      return signed && total.minor > 0 ? '+$text' : text;
    }

    final missing = {
      ...report.received.missing,
      ...report.spent.missing,
      ...report.net.missing,
    };
    final loans = [
      if (_isNonZero(report.loanPayments, data.figures.loanPayments))
        'Loan payments ${_reported(report.loanPayments, data.figures.loanPayments)}',
      if (_isNonZero(report.borrowed, data.figures.borrowed))
        'Borrowed ${_reported(report.borrowed, data.figures.borrowed)}',
    ];
    final change = data.spentChange;
    final byDay = dayLabel(
      calendarDay(
        data.previousMonth.year,
        data.previousMonth.month,
        data.comparedDay,
      ),
    ).replaceFirst(RegExp(r' \d{4}$'), '');
    final comparison = change == null
        ? null
        : change == 0
        ? 'The same as by $byDay'
        : '${_amount(change.abs(), report.currency)} '
              '${change > 0 ? 'more' : 'less'} than by $byDay';
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final figures = [
      _Figure(
        label: 'Received',
        value: figure(report.received),
        color: RangaColors.positive,
      ),
      _Figure(label: 'Spent', value: figure(report.spent)),
      _Figure(label: 'Net', value: figure(report.net, signed: true)),
    ];
    return _Section(
      title: data.isCurrentMonth ? 'This month' : formatMonth(data.month),
      isFirst: true,
      children: [
        if (isStacked)
          for (final item in figures)
            Padding(
              padding: const EdgeInsets.only(bottom: RangaSpacing.base),
              child: item,
            )
        else
          IntrinsicHeight(
            child: Row(
              children: [
                for (final (index, item) in figures.indexed) ...[
                  if (index > 0)
                    VerticalDivider(width: 25, color: RangaColors.border),
                  Expanded(child: item),
                ],
              ],
            ),
          ),
        if (missing.isNotEmpty) _Note(_noRate(missing)),
        if (loans.isNotEmpty) _Note(loans.join(' · ')),
        if (comparison != null) _Note(comparison),
      ],
    );
  }

  /// Whether a figure has anything in it, converted or not.
  bool _isNonZero(ReportedMoney money, Map<String, int> native) =>
      money.total?.minor != 0 || native.values.any((minor) => minor != 0);

  String _reported(ReportedMoney money, Map<String, int> native) {
    final total = money.total;
    return total == null ? _amounts(native) : _money(total);
  }

  String _noRate(Iterable<String> currencies) =>
      'No rate for ${(currencies.toList()..sort()).join(', ')}';

  // ----------------------------------------------------------- Still due

  Widget _stillDue(InsightsData data) {
    final due = data.stillDue;
    final current = due.current;
    final today = rwandaToday(widget.now());
    return _Section(
      title: 'Still due',
      onTap: _openPlanned,
      children: [
        if (current != null) ...[
          if (current.dueThisMonth.isNotEmpty) ...[
            Text(
              _amounts(_remainingByCurrency(current.dueThisMonth)),
              style: RangaText.sectionTitle,
            ),
            _Note(
              '${_count(current.dueThisMonth.length, 'payment')} due this month',
            ),
          ],
          if (current.next case final next?)
            _Note('Next due ${dayLabel(next.dueOn, today: today)}'),
          if (current.overdue.isNotEmpty)
            _Note(
              '${_amounts(_remainingByCurrency(current.overdue))} overdue '
              'from earlier months · ${_count(current.overdue.length, 'payment')}',
              isWarning: true,
            ),
          if (!current.canCompare)
            _Note(
              _noRate({...current.owed.missing, ...current.recorded.missing}),
            )
          else if (current.shortMinor == 0)
            const _Note('Covered by recorded balances')
          else
            _Note(
              '${_amount(current.shortMinor, current.owed.total.currency)} '
              'more than recorded balances',
              isWarning: true,
            ),
        ] else ...[
          _Note(_outcomes(due.past)),
          const SizedBox(height: RangaSpacing.base),
          for (final item in due.past)
            _PastRow(
              title: item.title,
              detail: _pastDetail(item, today),
              amount: item.remainingMinor > 0
                  ? '${_amount(item.remainingMinor, item.occurrence.currency)} left'
                  : _amount(
                      item.occurrence.expectedMinor,
                      item.occurrence.currency,
                    ),
              isWarning: item.remainingMinor > 0,
            ),
        ],
        if (due.hasArchivedPlans && current == null)
          const _Note(
            'Archived plans show only what was paid, skipped or cancelled',
          ),
      ],
    );
  }

  Map<String, int> _remainingByCurrency(List<Occurrence> occurrences) {
    final totals = <String, int>{};
    for (final occurrence in occurrences) {
      totals[occurrence.currency] =
          (totals[occurrence.currency] ?? 0) + occurrence.remainingMinor;
    }
    return totals;
  }

  String _outcomes(List<PastDue> past) {
    final counts = <DueOutcome, int>{};
    for (final item in past) {
      counts[item.outcome] = (counts[item.outcome] ?? 0) + 1;
    }
    return [
      for (final outcome in DueOutcome.values)
        if (counts[outcome] case final count?)
          '$count ${outcome.label.toLowerCase()}',
    ].join(' · ');
  }

  String _pastDetail(PastDue item, DateTime today) {
    final due = 'Due ${dayLabel(item.occurrence.dueOn, today: today)}';
    final paidOn = item.paidOn?.toLocal();
    final outcome = paidOn != null
        ? 'Paid ${dayLabel(DateTime.utc(paidOn.year, paidOn.month, paidOn.day), today: today)}'
        : item.outcome.label;
    return '$due · $outcome';
  }

  // ------------------------------------------------------- Where it went

  Widget _whereItWent(InsightsData data) {
    final categories = data.report.categories;
    final spent = data.report.spent.total?.minor ?? 0;
    final shown = categories == null
        ? const <CategorySpend>[]
        : _showsAllCategories
        ? categories
        : categories.take(_topCategories).toList();
    final biggest = categories?.firstOrNull?.amount.minor ?? 0;
    return _Section(
      title: 'Where it went',
      children: [
        if (categories == null)
          _Note(_noRate(data.report.spent.missing))
        else ...[
          for (final category in shown)
            _CategoryBar(
              name: category.name,
              amount: _money(category.amount),
              share: _isHidden || spent <= 0 || category.amount.minor <= 0
                  ? null
                  : '${(category.amount.minor * 100 / spent).round()}%',
              fraction: biggest <= 0 || category.amount.minor <= 0
                  ? 0
                  : category.amount.minor / biggest,
              onTap: category.isFees ? null : () => _openCategory(category),
            ),
          if (categories.length > _topCategories)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                onPressed: () =>
                    setState(() => _showsAllCategories = !_showsAllCategories),
                child: Text(_showsAllCategories ? 'Show fewer' : 'See all'),
              ),
            ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------- Pace

  bool _showsPace(InsightsData data) {
    final days = data.report.spentByDay;
    return days != null && (days.isNotEmpty || data.previous != null);
  }

  Widget _pace(InsightsData data) {
    final report = data.report;
    final days = monthBounds(data.month).days;
    final shownDays = data.isCurrentMonth ? widget.now().toLocal().day : days;
    final current = [
      for (var day = 1; day <= shownDays; day++) report.spentThrough(day)!,
    ];
    final previousReport = data.previous;
    final previousDays = data.isCurrentMonth
        ? data.comparedDay
        : monthBounds(data.previousMonth).days;
    final previous = previousReport?.spentByDay == null
        ? null
        : [
            for (var day = 1; day <= previousDays; day++)
              previousReport!.spentThrough(day)!,
          ];
    final previousName = formatMonth(data.previousMonth).split(' ').first;
    final now = current.isEmpty ? 0 : current.last;
    final spoken = StringBuffer(
      'Spending through the month. '
      '${_amount(now, report.currency)} by day $shownDays',
    );
    if (previous != null && previous.isNotEmpty) {
      spoken.write(
        '. $previousName: ${_amount(previous.last, report.currency)} '
        'by day ${previous.length}',
      );
    }
    return _Section(
      title: 'Pace',
      children: [
        PaceChart(
          current: current,
          previous: previous,
          days: days,
          previousLabel: previousName,
          markLast: data.isCurrentMonth,
          semanticsLabel: spokenAmount('$spoken.'),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------- Fees

  Widget _fees(InsightsData data) {
    final fees = data.report.fees;
    final total = fees.total;
    final count = data.report.feeTransactionCount;
    final String detail;
    if (total == null) {
      detail = _noRate(fees.missing);
    } else if (count == 0) {
      detail = total.minor == 0 ? 'No fees this month' : 'Fee corrections only';
    } else {
      final average = Money(total.minor ~/ count, total.currency);
      detail =
          '${_count(count, 'transaction')} charged · average ${_money(average)}';
    }
    return _Section(
      title: 'Fees',
      onTap: count > 0 ? _openFees : null,
      children: [
        if (total != null) Text(_money(total), style: RangaText.sectionTitle),
        _Note(detail),
      ],
    );
  }

  String _count(int count, String noun) =>
      '$count $noun${count == 1 ? '' : 's'}';
}

/// `‹ November 2026 ›`, with the arrows off at either end.
class _MonthSwitcher extends StatelessWidget {
  const _MonthSwitcher({
    required this.month,
    required this.onPrevious,
    required this.onNext,
  });

  final DateTime month;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous month',
          icon: const Icon(Icons.chevron_left, size: 20),
          color: RangaColors.secondaryText,
          onPressed: onPrevious,
        ),
        Expanded(
          child: Text(
            formatMonth(month),
            textAlign: TextAlign.center,
            style: RangaText.sectionTitle.copyWith(fontSize: 16),
          ),
        ),
        IconButton(
          tooltip: 'Next month',
          icon: const Icon(Icons.chevron_right, size: 20),
          color: RangaColors.secondaryText,
          onPressed: onNext,
        ),
      ],
    );
  }
}

/// A heading over a hairline, then its content. Tappable as a whole when it
/// opens somewhere.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.children,
    this.onTap,
    this.isFirst = false,
  });

  final String title;
  final List<Widget> children;
  final VoidCallback? onTap;
  final bool isFirst;

  @override
  Widget build(BuildContext context) {
    final heading = Row(
      children: [
        Expanded(child: Text(title, style: RangaText.sectionTitle)),
        if (onTap != null)
          Icon(Icons.chevron_right, size: 20, color: RangaColors.secondaryText),
      ],
    );
    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        heading,
        const SizedBox(height: RangaSpacing.base + 4),
        ...children,
      ],
    );
    return Padding(
      padding: EdgeInsets.only(
        top: isFirst ? RangaSpacing.base : RangaSpacing.screen,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Divider(color: RangaColors.border),
          const SizedBox(height: RangaSpacing.base),
          if (onTap == null)
            content
          else
            Semantics(
              button: true,
              child: InkWell(
                onTap: onTap,
                borderRadius: BorderRadius.circular(RangaSpacing.smallRadius),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: RangaSpacing.fine,
                  ),
                  child: content,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: spokenAmount('$label, $value'),
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, maxLines: 1, style: RangaText.caption),
          const SizedBox(height: 2),
          // A long amount shrinks rather than wrapping or clipping.
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: RangaText.figure.copyWith(
                color: color ?? RangaColors.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.text, {this.isWarning = false});

  final String text;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final color = isWarning
        ? RangaColors.warningText
        : RangaColors.secondaryText;
    return Padding(
      padding: const EdgeInsets.only(top: RangaSpacing.fine),
      child: Semantics(
        container: true,
        label: spokenAmount(text),
        excludeSemantics: true,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // A warning has an icon as well as its colour.
            if (isWarning) ...[
              Icon(Icons.error_outline, size: 16, color: color),
              const SizedBox(width: RangaSpacing.fine),
            ],
            Expanded(
              child: Text(
                text,
                style: RangaText.bodySmall.copyWith(color: color),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryBar extends StatelessWidget {
  const _CategoryBar({
    required this.name,
    required this.amount,
    required this.share,
    required this.fraction,
    required this.onTap,
  });

  final String name;
  final String amount;
  final String? share;

  /// Its length against the biggest category's, from 0 to 1.
  final double fraction;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final figures = share == null ? amount : '$amount · $share';
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: RangaSpacing.base),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: RangaSpacing.base,
            children: [
              Text(name, style: RangaText.body),
              Text(
                figures,
                style: RangaText.bodySmall.copyWith(
                  color: RangaColors.secondaryText,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: SizedBox(
              height: 6,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: RangaColors.border)),
                  FractionallySizedBox(
                    widthFactor: fraction.clamp(0, 1),
                    heightFactor: 1,
                    child: ColoredBox(color: RangaColors.primary),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
    return Semantics(
      container: true,
      button: onTap != null,
      label: spokenAmount('$name, $figures'),
      excludeSemantics: true,
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}

class _PastRow extends StatelessWidget {
  const _PastRow({
    required this.title,
    required this.detail,
    required this.amount,
    required this.isWarning,
  });

  final String title;
  final String detail;
  final String amount;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: spokenAmount('$title, $detail, $amount'),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: RangaSpacing.base),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: RangaSpacing.base,
          runSpacing: RangaSpacing.fine,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: RangaText.body),
                Text(
                  detail,
                  style: RangaText.caption.copyWith(
                    color: isWarning
                        ? RangaColors.warningText
                        : RangaColors.secondaryText,
                  ),
                ),
              ],
            ),
            Text(amount, style: RangaText.figure),
          ],
        ),
      ),
    );
  }
}
