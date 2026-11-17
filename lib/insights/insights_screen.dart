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

const List<String> _shortMonths = [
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

  String _noRate(Iterable<String> currencies) =>
      'No rate for ${(currencies.toList()..sort()).join(', ')}';

  String _count(int count, String noun) =>
      '$count $noun${count == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    final data = _data;
    // At large text the month and the eye get a line of their own under the
    // title.
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    final eye = IconButton(
      onPressed: _togglePrivacy,
      tooltip: _isHidden ? 'Show amounts' : 'Hide amounts',
      icon: Icon(
        _isHidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        size: 20,
      ),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(RangaSpacing.tapTarget + 4),
        foregroundColor: RangaColors.text,
        side: BorderSide(color: RangaColors.border),
      ),
    );
    final month = _MonthPill(
      label: '${_shortMonths[_month.month - 1]} ${_month.year}',
      spoken: formatMonth(_month),
      onPrevious: _canGoBack ? () => _move(-1) : null,
      onNext: _canGoOn ? () => _move(1) : null,
    );
    return Scaffold(
      appBar: AppBar(
        titleSpacing: RangaSpacing.gutter,
        title: Text('Insights', style: RangaText.screenTitle),
        actions: [
          if (!isStacked) ...[
            month,
            const SizedBox(width: RangaSpacing.base),
            eye,
            const SizedBox(width: RangaSpacing.gutter),
          ],
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          // Clear of the floating bar, with rows scrolling under it.
          padding: EdgeInsets.fromLTRB(
            RangaSpacing.gutter,
            RangaSpacing.base,
            RangaSpacing.gutter,
            MediaQuery.paddingOf(context).bottom + RangaSpacing.navClearance,
          ),
          children: [
            if (isStacked) ...[
              Wrap(
                spacing: RangaSpacing.base,
                runSpacing: RangaSpacing.base,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [month, eye],
              ),
              const SizedBox(height: RangaSpacing.screen),
            ],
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
              _net(data),
              const SizedBox(height: RangaSpacing.screen * 2),
              Divider(color: RangaColors.border, height: 1),
              if (_showsPace(data)) ...[
                const SizedBox(height: RangaSpacing.screen * 2),
                _pace(data),
              ],
              if (!data.stillDue.isEmpty) ...[
                const SizedBox(height: RangaSpacing.screen * 2),
                _stillDue(data),
              ],
              if (data.report.categories?.isNotEmpty ?? true) ...[
                const SizedBox(height: RangaSpacing.screen * 2),
                _whereItWent(data),
              ],
              const SizedBox(height: RangaSpacing.screen * 2),
              _fees(data),
            ],
          ],
        ),
      ),
    );
  }

  // ----------------------------------------------------------------- Net

  Widget _net(InsightsData data) {
    final report = data.report;
    final net = report.net.total;
    final received = report.received.total;
    final borrowed = report.borrowed.total;
    final spent = report.spent.total;
    final loans = report.loanPayments.total;
    final heading = data.isCurrentMonth
        ? 'Net this month'
        : 'Net in ${formatMonth(data.month)}';
    final missing = {
      ...report.received.missing,
      ...report.borrowed.missing,
      ...report.spent.missing,
      ...report.loanPayments.missing,
    };

    final String subtitle;
    var base = 0;
    if (net == null ||
        received == null ||
        borrowed == null ||
        spent == null ||
        loans == null) {
      subtitle = _noRate(missing);
    } else {
      final cameIn = received.minor + borrowed.minor;
      final wentOut = spent.minor + loans.minor;
      if (cameIn == 0 && wentOut == 0) {
        subtitle = 'Nothing came in or went out';
      } else if (net.minor < 0) {
        subtitle =
            '${_amount(-net.minor, report.currency)} more went out than came in';
        base = wentOut;
      } else {
        final borrowedNote = borrowed.minor > 0
            ? ', ${_money(borrowed)} of it borrowed'
            : '';
        subtitle =
            'Of the ${_amount(cameIn, report.currency)} that came in'
            '$borrowedNote';
        base = cameIn;
      }
    }
    String? share(int minor) => _isHidden || base <= 0 || minor <= 0
        ? null
        : '${(minor * 100 / base).round()}%';
    final rows = [
      if (spent != null)
        _Share(
          label: 'Spent',
          color: RangaColors.text,
          amount: _money(spent),
          share: share(spent.minor),
          minor: spent.minor,
        ),
      if (loans != null && loans.minor != 0)
        _Share(
          label: 'Loan payments',
          color: RangaColors.tertiaryText,
          amount: _money(loans),
          share: share(loans.minor),
          minor: loans.minor,
        ),
      if (net != null && net.minor > 0)
        _Share(
          label: 'Net',
          color: RangaColors.primary,
          amount: _money(net),
          share: share(net.minor),
          minor: net.minor,
        ),
    ];
    final figure = net == null
        ? '—'
        : _isHidden
        ? hiddenAmount
        : formatMoney(
            net.minor,
            net.currency,
          ).replaceFirst('${net.currency} ', '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          heading.toUpperCase(),
          semanticsLabel: heading,
          style: RangaText.overline,
        ),
        const SizedBox(height: RangaSpacing.base),
        Semantics(
          container: true,
          label: spokenAmount(
            '$heading, ${net == null ? 'unavailable' : _money(net)}',
          ),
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
                    report.currency,
                    style: RangaText.currencyPrefix.copyWith(
                      color: RangaColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: RangaSpacing.base + 4),
                Text(figure, style: RangaText.hero),
              ],
            ),
          ),
        ),
        const SizedBox(height: RangaSpacing.fine),
        _Line(subtitle),
        if (_stillToCome(data) case final toCome?) ...[
          const SizedBox(height: 2),
          _Line(toCome),
        ],
        if (base > 0) ...[
          const SizedBox(height: RangaSpacing.screen + 4),
          _ShareBar(
            parts: [
              for (final row in rows)
                (row.minor <= 0 ? 0 : row.minor / base, row.color),
            ],
          ),
        ],
        const SizedBox(height: RangaSpacing.base),
        for (final row in rows) row,
      ],
    );
  }

  /// This month, what's still expected in and still due, when income is
  /// expected: planned amounts, never added into the figures above.
  String? _stillToCome(InsightsData data) {
    final current = data.stillDue.current;
    final expectedTotal = current?.expectedTotal;
    if (current == null || expectedTotal == null) return null;
    final expected = expectedTotal.isComplete
        ? _money(expectedTotal.total)
        : _amounts(_remainingByCurrency(current.expected));
    final open = [...current.overdue, ...current.dueThisMonth];
    final due = open.isEmpty
        ? null
        : current.owed.isComplete
        ? _money(current.owed.total)
        : _amounts(_remainingByCurrency(open));
    return [
      '$expected still expected',
      if (due != null) '$due still due',
    ].join(' · ');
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
    final monthName = formatMonth(data.month).split(' ').first;
    final previousName = formatMonth(data.previousMonth).split(' ').first;
    final short = _shortMonths[data.month.month - 1];

    // The biggest day gets its main category written beside its jump.
    (int, String)? note;
    final total = current.isEmpty ? 0 : current.last;
    final byDay = report.spentByDay ?? const {};
    final biggest = byDay.entries
        .where((entry) => entry.key <= shownDays)
        .fold<MapEntry<int, int>?>(
          null,
          (best, entry) =>
              best == null || entry.value > best.value ? entry : best,
        );
    if (biggest != null && total > 0 && biggest.value * 4 >= total) {
      if (report.topCategoryByDay[biggest.key] case final name?) {
        note = (biggest.key - 1, name.split(' ').first);
      }
    }

    final spoken = StringBuffer(
      'Spending through the month. '
      '${_amount(total, report.currency)} by day $shownDays',
    );
    if (previous != null && previous.isNotEmpty) {
      spoken.write(
        '. $previousName: ${_amount(previous.last, report.currency)} '
        'by day ${previous.length}',
      );
    }
    final change = data.spentChange;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Spending pace', style: RangaText.sectionTitle),
        if (change != null) ...[
          const SizedBox(height: RangaSpacing.base + 4),
          Align(
            alignment: Alignment.centerLeft,
            child: _Chip(
              icon: change > 0
                  ? Icons.north_east
                  : change < 0
                  ? Icons.south_east
                  : Icons.east,
              text: change == 0
                  ? 'The same as this time in $previousName'
                  : '${_amount(change.abs(), report.currency)} '
                        '${change > 0 ? 'more' : 'less'} than this time in '
                        '$previousName',
            ),
          ),
        ],
        const SizedBox(height: RangaSpacing.screen + 4),
        PaceChart(
          current: current,
          previous: previous,
          days: days,
          currentLabel: monthName,
          previousLabel: previousName,
          startLabel: '1 $short',
          endLabel: '$days $short',
          showsToday: data.isCurrentMonth,
          note: note,
          semanticsLabel: spokenAmount('$spoken.'),
        ),
      ],
    );
  }

  // ----------------------------------------------------------- Still due

  Widget _stillDue(InsightsData data) {
    final due = data.stillDue;
    final current = due.current;
    final today = rwandaToday(widget.now());
    final List<Widget> content;
    if (current != null) {
      final open = [...current.overdue, ...current.dueThisMonth];
      final overdue = open.where((item) => item.dueOn.isBefore(today)).length;
      final total = current.owed.isComplete
          ? _money(current.owed.total)
          : _amounts(_remainingByCurrency(open));
      final next = current.next;
      content = [
        _Overline('Still due this month'),
        const SizedBox(height: RangaSpacing.base),
        _Amount(total),
        const SizedBox(height: RangaSpacing.fine),
        Text.rich(
          TextSpan(
            children: [
              TextSpan(text: _count(open.length, 'payment')),
              if (next != null)
                TextSpan(
                  text: ' · next on ${dayLabel(next.dueOn, today: today)}',
                ),
              if (overdue > 0)
                TextSpan(
                  text: ' · $overdue overdue',
                  style: TextStyle(color: RangaColors.error),
                ),
            ],
          ),
          style: RangaText.bodySmall.copyWith(color: RangaColors.secondaryText),
        ),
        const SizedBox(height: RangaSpacing.screen),
        if (!current.canCompare)
          _Badge(
            text: _noRate({
              ...current.owed.missing,
              ...current.recorded.missing,
            }),
          )
        else if (current.shortMinor == 0)
          const _Badge(
            text: 'Covered by recorded balances',
            icon: Icons.check,
            tone: _Tone.good,
          )
        else if (current.canCompareWithIncome && current.coveredOnce != null)
          _Badge(
            text:
                'Covered once '
                '${widget.ledger.plans.plan(current.coveredOnce!.planId).title} '
                'arrives · ${dayLabel(current.coveredOnce!.dueOn, today: today)}',
            icon: Icons.schedule,
            tone: _Tone.good,
          )
        else if (current.canCompareWithIncome)
          _Badge(
            text:
                '${_amount(current.shortWithIncomeMinor, current.owed.total.currency)} '
                'short, even with expected income',
            icon: Icons.error_outline,
            tone: _Tone.warning,
          )
        else
          _Badge(
            text:
                '${_amount(current.shortMinor, current.owed.total.currency)} '
                'more than recorded balances',
            icon: Icons.error_outline,
            tone: _Tone.warning,
          ),
      ];
    } else {
      final expected = <String, int>{};
      for (final item in due.past) {
        final currency = item.occurrence.currency;
        expected[currency] =
            (expected[currency] ?? 0) + item.occurrence.expectedMinor;
      }
      final income = <String, int>{};
      for (final item in due.pastIncome) {
        final currency = item.occurrence.currency;
        income[currency] =
            (income[currency] ?? 0) + item.occurrence.expectedMinor;
      }
      content = [
        if (due.past.isNotEmpty) ...[
          _Overline('Due in ${formatMonth(data.month)}'),
          const SizedBox(height: RangaSpacing.base),
          _Amount(_amounts(expected)),
          const SizedBox(height: RangaSpacing.fine),
          _Line(_outcomes(due.past)),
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
        if (due.pastIncome.isNotEmpty) ...[
          if (due.past.isNotEmpty) const SizedBox(height: RangaSpacing.screen),
          _Overline('Expected in ${formatMonth(data.month)}'),
          const SizedBox(height: RangaSpacing.base),
          _Amount(_amounts(income)),
          const SizedBox(height: RangaSpacing.fine),
          _Line(_outcomes(due.pastIncome)),
          const SizedBox(height: RangaSpacing.base),
          for (final item in due.pastIncome)
            _PastRow(
              title: item.title,
              detail: _pastDetail(item, today),
              amount: item.remainingMinor > 0
                  ? '${_amount(item.remainingMinor, item.occurrence.currency)} to come'
                  : _amount(
                      item.occurrence.expectedMinor,
                      item.occurrence.currency,
                    ),
              isWarning: item.remainingMinor > 0,
            ),
        ],
        if (due.hasArchivedPlans)
          const _Line(
            'Archived plans show only what was paid, skipped or cancelled',
          ),
      ];
    }
    return Semantics(
      container: true,
      button: true,
      child: Material(
        color: RangaColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
          side: BorderSide(color: RangaColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: _openPlanned,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 20, 16, 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: content,
                  ),
                ),
                Icon(
                  Icons.chevron_right,
                  size: 22,
                  color: RangaColors.secondaryText,
                ),
              ],
            ),
          ),
        ),
      ),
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
    final isIncome = past.firstOrNull?.occurrence.isIncome ?? false;
    return [
      for (final outcome in DueOutcome.values)
        if (counts[outcome] case final count?)
          '$count ${_outcomeLabel(outcome, isIncome).toLowerCase()}',
    ].join(' · ');
  }

  /// How it turned out, in words for money out or money in.
  String _outcomeLabel(DueOutcome outcome, bool isIncome) => !isIncome
      ? outcome.label
      : switch (outcome) {
          DueOutcome.paidByMonthEnd => 'Received',
          DueOutcome.paidLater => 'Received later',
          DueOutcome.partlyPaid => 'Partly received',
          DueOutcome.unpaid => 'Not received',
          _ => outcome.label,
        };

  String _pastDetail(PastDue item, DateTime today) {
    final isIncome = item.occurrence.isIncome;
    final day = dayLabel(item.occurrence.dueOn, today: today);
    final due = isIncome ? 'Expected $day' : 'Due $day';
    final paidOn = item.paidOn?.toLocal();
    final outcome = paidOn != null
        ? '${isIncome ? 'Received' : 'Paid'} '
              '${dayLabel(DateTime.utc(paidOn.year, paidOn.month, paidOn.day), today: today)}'
        : _outcomeLabel(item.outcome, isIncome);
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
    final hasMore = (categories?.length ?? 0) > _topCategories;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Where it went', style: RangaText.sectionTitle),
            ),
            if (hasMore)
              TextButton(
                onPressed: () =>
                    setState(() => _showsAllCategories = !_showsAllCategories),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_showsAllCategories ? 'Show fewer' : 'See all'),
                    Icon(
                      _showsAllCategories
                          ? Icons.expand_less
                          : Icons.chevron_right,
                      size: 20,
                    ),
                  ],
                ),
              ),
          ],
        ),
        const SizedBox(height: RangaSpacing.base),
        if (categories == null)
          _Line(_noRate(data.report.spent.missing))
        else
          for (final (index, category) in shown.indexed)
            _CategoryBar(
              name: category.name,
              amount: _money(category.amount),
              share: _isHidden || spent <= 0 || category.amount.minor <= 0
                  ? null
                  : '${(category.amount.minor * 100 / spent).round()}%',
              fraction: biggest <= 0 || category.amount.minor <= 0
                  ? 0
                  : category.amount.minor / biggest,
              isTop: index == 0,
              onTap: category.isFees ? null : () => _openCategory(category),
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
      detail = total.minor == 0 ? 'None this month' : 'Corrections only';
    } else {
      final average = Money(total.minor ~/ count, total.currency);
      detail = '$count charged · average ${_money(average)}';
    }
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: RangaSpacing.screen + 2),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: RangaSpacing.base + 4,
        runSpacing: RangaSpacing.fine,
        children: [
          Text('Fees', style: RangaText.body.copyWith(fontSize: 17)),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: RangaSpacing.base + 4,
            children: [
              Text(
                detail,
                style: RangaText.bodySmall.copyWith(
                  color: RangaColors.secondaryText,
                ),
              ),
              if (total != null)
                Text(
                  _money(total),
                  style: RangaText.figure.copyWith(fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(color: RangaColors.border, height: 1),
        Semantics(
          container: true,
          button: count > 0,
          label: spokenAmount(
            'Fees, ${total == null ? '' : '${_money(total)}, '}$detail',
          ),
          excludeSemantics: true,
          child: count > 0 ? InkWell(onTap: _openFees, child: row) : row,
        ),
        Divider(color: RangaColors.border, height: 1),
      ],
    );
  }
}

/// `‹ Nov 2026 ›` in an outlined pill, with the arrows off at either end.
class _MonthPill extends StatelessWidget {
  const _MonthPill({
    required this.label,
    required this.spoken,
    required this.onPrevious,
    required this.onNext,
  });

  final String label;
  final String spoken;
  final VoidCallback? onPrevious;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    final arrow = IconButton.styleFrom(
      foregroundColor: RangaColors.text,
      disabledForegroundColor: RangaColors.tertiaryText,
      minimumSize: const Size(40, RangaSpacing.tapTarget),
      padding: EdgeInsets.zero,
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: StadiumBorder(side: BorderSide(color: RangaColors.border)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            tooltip: 'Previous month',
            icon: const Icon(Icons.chevron_left, size: 20),
            style: arrow,
            onPressed: onPrevious,
          ),
          // Shrinks only when a narrow phone has very large text.
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                semanticsLabel: spoken,
                maxLines: 1,
                style: RangaText.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            icon: const Icon(Icons.chevron_right, size: 20),
            style: arrow,
            onPressed: onNext,
          ),
        ],
      ),
    );
  }
}

/// One part of the month's money: a swatch, what it is, and how much.
class _Share extends StatelessWidget {
  const _Share({
    required this.label,
    required this.color,
    required this.amount,
    required this.share,
    required this.minor,
  });

  final String label;
  final Color color;
  final String amount;
  final String? share;
  final int minor;

  @override
  Widget build(BuildContext context) {
    final spoken = share == null
        ? '$label, $amount'
        : '$label, $amount, $share';
    return Semantics(
      container: true,
      label: spokenAmount(spoken),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: RangaSpacing.base + 2),
        child: Row(
          children: [
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: RangaSpacing.screen),
            Expanded(
              // The amount moves under the label when both can't fit.
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: RangaSpacing.base,
                children: [
                  Text(
                    label,
                    style: RangaText.body.copyWith(
                      color: RangaColors.secondaryText,
                    ),
                  ),
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: amount,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        if (share != null)
                          TextSpan(
                            text: ' · $share',
                            style: TextStyle(color: RangaColors.secondaryText),
                          ),
                      ],
                    ),
                    style: RangaText.figure,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The parts side by side, each as long as its share, with a gap between.
class _ShareBar extends StatelessWidget {
  const _ShareBar({required this.parts});

  final List<(double, Color)> parts;

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final (share, color) in parts)
        if (share > 0) (share, color),
    ];
    return ExcludeSemantics(
      child: SizedBox(
        height: 12,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (share, color)) in shown.indexed) ...[
              if (index > 0) const SizedBox(width: 4),
              Expanded(
                flex: (share * 1000).round().clamp(1, 1000),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Overline extends StatelessWidget {
  const _Overline(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), semanticsLabel: text, style: RangaText.overline);
}

class _Amount extends StatelessWidget {
  const _Amount(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: spokenAmount(text),
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(
          text,
          maxLines: 1,
          style: RangaText.sectionTitle.copyWith(fontSize: 30),
        ),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: spokenAmount(text),
      excludeSemantics: true,
      child: Text(
        text,
        style: RangaText.bodySmall.copyWith(color: RangaColors.secondaryText),
      ),
    );
  }
}

/// A rounded tag, such as the comparison over the pace chart.
class _Chip extends StatelessWidget {
  const _Chip({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      label: spokenAmount(text),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: RangaColors.raised,
          shape: const StadiumBorder(),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: RangaColors.text),
              const SizedBox(width: RangaSpacing.base),
              Flexible(
                child: Text(
                  text,
                  style: RangaText.bodySmall.copyWith(color: RangaColors.text),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

enum _Tone { neutral, good, warning }

/// What the recorded balances say about what's due, with an icon as well as
/// a colour.
class _Badge extends StatelessWidget {
  const _Badge({required this.text, this.icon, this.tone = _Tone.neutral});

  final String text;
  final IconData? icon;
  final _Tone tone;

  @override
  Widget build(BuildContext context) {
    final (background, foreground) = switch (tone) {
      _Tone.good => (
        RangaColors.primary.withValues(alpha: 0.12),
        RangaColors.primary,
      ),
      _Tone.warning => (RangaColors.warningSurface, RangaColors.warningText),
      _Tone.neutral => (RangaColors.raised, RangaColors.secondaryText),
    };
    return Semantics(
      container: true,
      label: spokenAmount(text),
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          color: background,
          shape: const StadiumBorder(),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 16, color: foreground),
                const SizedBox(width: RangaSpacing.base),
              ],
              Flexible(
                child: Text(
                  text,
                  style: RangaText.bodySmall.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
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
    required this.isTop,
    required this.onTap,
  });

  final String name;
  final String amount;
  final String? share;

  /// Its length against the biggest category's, from 0 to 1.
  final double fraction;

  /// The biggest category is in the accent colour, the rest in grey.
  final bool isTop;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final spoken = share == null ? '$name, $amount' : '$name, $amount, $share';
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: RangaSpacing.base + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The amount moves under the name when both can't fit.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: RangaSpacing.base,
            children: [
              Text(name, style: RangaText.body),
              Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: amount,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    if (share != null)
                      TextSpan(
                        text: ' · $share',
                        style: TextStyle(color: RangaColors.secondaryText),
                      ),
                  ],
                ),
                style: RangaText.bodySmall.copyWith(color: RangaColors.text),
              ),
            ],
          ),
          const SizedBox(height: RangaSpacing.base),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 8,
              child: Stack(
                children: [
                  Positioned.fill(child: ColoredBox(color: RangaColors.border)),
                  FractionallySizedBox(
                    widthFactor: fraction.clamp(0, 1),
                    heightFactor: 1,
                    child: ColoredBox(
                      color: isTop
                          ? RangaColors.primary
                          : RangaColors.tertiaryText,
                    ),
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
      label: spokenAmount(spoken),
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
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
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
            ),
            const SizedBox(width: RangaSpacing.base),
            Text(amount, style: RangaText.figure),
          ],
        ),
      ),
    );
  }
}
