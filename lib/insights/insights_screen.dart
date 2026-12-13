import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart';
import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../budgets/budget_cycles.dart';
import '../budgets/budget_detail_screen.dart';
import '../budgets/budget_types.dart';
import '../budgets/budget_widgets.dart';
import '../budgets/budgets_screen.dart';
import '../goals/goals_screen.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../planned/due_dates.dart';
import '../planned/planned_labels.dart';
import '../planned/planned_payments_screen.dart';
import '../planned/planned_types.dart';
import '../theme/tunga_theme.dart';
import '../transactions/activities_screen.dart';
import '../transactions/month_calendar.dart';
import '../widgets/figure_parts.dart' show dueIn;
import '../widgets/hidden_amount.dart';
import '../planned/plan_form_screen.dart';
import '../discovery/suggestions.dart';
import 'insights_data.dart';
import 'insights_tabs.dart';
import '../widgets/motion.dart';
import 'money_figures.dart';
import '../goals/debt_types.dart';
import '../goals/goal_book.dart' show DebtGoals;
import '../goals/goal_types.dart';
import 'month_bounds.dart';
import 'pace_chart.dart';
import 'progress.dart';
import 'still_due.dart';
import 'to_spend.dart';
import 'to_spend_view.dart';
import 'trends.dart';
import '../app/app_menu.dart';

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
    this.showTab,
    this.showTabCount = 0,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final PaymentOrchestrator? payments;

  /// Shared with Home: hiding balances on one hides them on both.
  final BalancePrivacyStore privacyStore;
  final String reportingCurrency;

  /// When this changes, the screen works its figures out again.
  final int refreshCount;

  /// The tab to show, each time [showTabCount] goes up.
  final InsightsTab? showTab;
  final int showTabCount;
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
  InsightsTab _tab = InsightsTab.month;

  /// Worked out the first time their tab is opened, and again only after the
  /// data changes.
  Trends? _trends;
  Progress? _progress;
  ToSpend? _toSpend;

  /// Goals being saved toward, read again whenever the data may have changed.
  List<GoalProgress>? _goals;
  List<DebtProgress>? _debts;

  /// How many months Trends and Progress cover.
  int _trendSpan = trendMonths;
  int _progressSpan = progressMonths;

  Trends get _trendsData => _trends ??= loadTrends(
    ledger: widget.ledger,
    now: widget.now(),
    currency: widget.reportingCurrency,
    firstTransactionAt: _firstAt,
    months: _trendSpan,
  );

  Progress get _progressData => _progress ??= loadProgress(
    ledger: widget.ledger,
    now: widget.now(),
    currency: widget.reportingCurrency,
    firstTransactionAt: _firstAt,
    months: _progressSpan,
  );

  ToSpend get _toSpendData =>
      _toSpend ??= loadToSpend(widget.ledger, widget.now());

  /// The tabs side by side, so a swipe drags the next one in under the
  /// finger.
  final PageController _pages = PageController();

  /// Opened from elsewhere on a tab: straight there.
  void _showTab(InsightsTab tab) {
    _tab = tab;
    if (_pages.hasClients) _pages.jumpToPage(tab.index);
  }

  /// A tap on a tab slides across to it.
  void _selectTab(InsightsTab tab) {
    if (tab == _tab) return;
    if (!_pages.hasClients) {
      setState(() => _tab = tab);
      return;
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(tab.index);
    } else {
      _pages.animateToPage(
        tab.index,
        duration: const Duration(milliseconds: 340),
        curve: Curves.easeOutCubic,
      );
    }
  }

  /// What [tab] shows, so a new month or span plays its way in again.
  String _contentKey(InsightsTab tab) => switch (tab) {
    InsightsTab.month => 'month-$_month',
    InsightsTab.trends => 'trends-$_trendSpan',
    InsightsTab.progress => 'progress-$_progressSpan',
    InsightsTab.toSpend => 'to-spend',
  };

  /// Forgets everything worked out, after the data changed.
  void _forget() {
    _cache.clear();
    _trends = null;
    _progress = null;
    _toSpend = null;
    _goals = null;
    _debts = null;
  }

  @override
  void initState() {
    super.initState();
    _load();
    _loadPrivacy();
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(InsightsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showTabCount != widget.showTabCount) {
      if (widget.showTab case final tab?) _showTab(tab);
    }
    if (oldWidget.refreshCount != widget.refreshCount ||
        oldWidget.reportingCurrency != widget.reportingCurrency) {
      _forget();
      _load();
      _loadPrivacy();
    }
  }

  /// Insights shows without them if they can't be read.
  List<GoalProgress> _loadGoals() {
    try {
      return [
        for (final progress in widget.ledger.goals.load().goals)
          if (progress.goal.status == GoalStatus.active ||
              progress.goal.status == GoalStatus.paused)
            progress,
      ];
    } on Exception {
      return const [];
    }
  }

  List<DebtProgress> _loadDebts() {
    try {
      return [
        for (final progress in widget.ledger.goals.loadDebts())
          if (progress.goal.status == GoalStatus.active ||
              progress.goal.status == GoalStatus.paused)
            progress,
      ];
    } on Exception {
      return const [];
    }
  }

  /// Works out the month shown, unless it already has been since the data
  /// last changed.
  void _load() {
    final now = widget.now();
    _firstAt = widget.ledger.firstTransactionAt();
    _goals ??= _loadGoals();
    _debts ??= _loadDebts();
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
      _month = shiftMonths(_month, months);
      _showsAllCategories = false;
      _load();
    });
  }

  Future<T?> _push<T>(Widget screen) async {
    final result = await Navigator.of(context)
        .push<T>(MaterialPageRoute(builder: (_) => screen));
    if (!mounted) return result;
    setState(() {
      _forget();
      _load();
    });
    return result;
  }

  /// A new planned payment for a cost spotted in the records.
  /// Saving it settles Home's suggestion for the same cost.
  Future<void> _planCost(RecurringCost cost) async {
    final saved = await _push<bool>(
      PlanFormScreen(
        ledger: widget.ledger,
        now: widget.now,
        initialTitle: cost.name,
        initialAmountMinor: cost.monthlyMinor,
        initialCurrency: widget.reportingCurrency,
      ),
    );
    if (saved == true && cost.payeeKey != null) {
      widget.ledger.discovery.resolve(
        Suggestion.payment(cost, widget.reportingCurrency).key,
      );
    }
  }

  /// The month shown, for Activity: from payday, exactly its days, since
  /// Activity's calendar shows calendar months.
  ({DateTime from, DateTime until})? get _days {
    if (monthStart == MonthStart.first) return null;
    final bounds = monthBounds(_month);
    return (from: bounds.from, until: bounds.until);
  }

  void _openCategory(CategorySpend category) => _push(
    ActivitiesScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      showsCalendar: _days == null,
      initialMonth: _month,
      days: _days,
      categoryId: category.key,
      title: category.name,
      now: widget.now,
    ),
  );

  void _openFees() => _push(
    ActivitiesScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      showsCalendar: _days == null,
      initialMonth: _month,
      days: _days,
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

  /// Where a To spend line leads.
  Future<void> _openToSpend(ToSpendLink link, String currency) async {
    switch (link) {
      case ToSpendLink.accounts:
        await _push(
          AccountsScreen(ledger: widget.ledger, payments: widget.payments),
        );
      case ToSpendLink.goals:
        await _push(
          GoalsScreen(
            ledger: widget.ledger,
            payments: widget.payments,
            privacyStore: widget.privacyStore,
            now: widget.now,
          ),
        );
      case ToSpendLink.planned:
        _openPlanned();
      case ToSpendLink.budgets:
        await _push(
          BudgetsScreen(
            ledger: widget.ledger,
            payments: widget.payments,
            privacyStore: widget.privacyStore,
            now: widget.now,
          ),
        );
      case ToSpendLink.cushion:
        await _setCushion(currency);
    }
    await _loadPrivacy();
  }

  Future<void> _setCushion(String currency) async {
    final cushions = widget.ledger.cushions;
    final current = cushions.of(currency);
    final result = await showDialog<(int?,)>(
      context: context,
      builder: (context) => CushionDialog(
        currency: currency,
        initial: current == null || _isHidden
            ? ''
            : formatAmount(current, currency),
        isSet: current != null,
      ),
    );
    if (result == null || !mounted) return;
    cushions.set(currency, result.$1);
    setState(() {
      _forget();
      _load();
    });
  }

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
    final monthLabel = _monthLabel();
    final eye = IconButton(
      onPressed: _togglePrivacy,
      tooltip: _isHidden ? 'Show amounts' : 'Hide amounts',
      icon: Icon(
        _isHidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        size: 20,
      ),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(TungaSpacing.tapTarget + 4),
        foregroundColor: TungaColors.text,
        side: BorderSide(color: TungaColors.border),
      ),
    );
    final month = _MonthPill(
      label: monthLabel ?? '${_shortMonths[_month.month - 1]} ${_month.year}',
      spoken: monthLabel ?? formatMonth(_month),
      onPrevious: _canGoBack ? () => _move(-1) : null,
      onNext: _canGoOn ? () => _move(1) : null,
    );
    // Month has its switcher; the others say the span they cover. To spend
    // says its cycle beside its figure.
    Widget? spanOf(InsightsTab tab) => switch (tab) {
      InsightsTab.month => month,
      InsightsTab.trends => SpanPill(
        months: _trendSpan,
        spans: insightSpans,
        onChanged: (months) => setState(() {
          _trendSpan = months;
          _trends = null;
        }),
      ),
      InsightsTab.progress => SpanPill(
        months: _progressSpan,
        spans: insightSpans,
        onChanged: (months) => setState(() {
          _progressSpan = months;
          _progress = null;
        }),
      ),
      InsightsTab.toSpend => null,
    };
    final menu = menuButton(context);
    return Scaffold(
      appBar: AppBar(
        leading: menu,
        leadingWidth: menu == null ? null : menuButtonWidth,
        titleSpacing: menu == null ? TungaSpacing.gutter : 12,
        title: Text('Insights', style: TungaText.screenTitle),
        actions: [
          eye,
          const SizedBox(width: TungaSpacing.gutter),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_firstAt == null || data == null)
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(TungaSpacing.screen * 2),
                  children: [
                    Text(
                      'Nothing recorded yet.',
                      textAlign: TextAlign.center,
                      style: TungaText.body.copyWith(
                        color: TungaColors.secondaryText,
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  TungaSpacing.gutter,
                  TungaSpacing.base,
                  TungaSpacing.gutter,
                  TungaSpacing.base + 4,
                ),
                child: InsightsTabs(selected: _tab, onSelect: _selectTab),
              ),
              Expanded(
                child: PageView(
                  controller: _pages,
                  onPageChanged: (index) =>
                      setState(() => _tab = InsightsTab.values[index]),
                  children: [
                    for (final tab in InsightsTab.values)
                      _page(tab, data, spanOf(tab)),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// One tab's page, scrolling on its own.
  /// [span], the full width, tops it and scrolls with it, so a tab without
  /// one doesn't shift the others.
  Widget _page(InsightsTab tab, InsightsData data, Widget? span) => ListView(
    // The tab shown takes the app's scroll-to-top.
    primary: tab == _tab,
    // Clear of the floating bar, with rows scrolling under it.
    padding: EdgeInsets.fromLTRB(
      TungaSpacing.gutter,
      0,
      TungaSpacing.gutter,
      MediaQuery.paddingOf(context).bottom + TungaSpacing.navClearance,
    ),
    children: [
      if (span != null)
        Padding(
          padding: const EdgeInsets.only(bottom: TungaSpacing.screen + 4),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: TungaSpacing.touchTarget,
            ),
            child: span,
          ),
        ),
      KeyedSubtree(
        key: ValueKey(_contentKey(tab)),
        child: switch (tab) {
          InsightsTab.trends => TrendsView(
            trends: _trendsData,
            isHidden: _isHidden,
          ),
          InsightsTab.progress => ProgressView(
            progress: _progressData,
            isHidden: _isHidden,
            onPlan: _planCost,
            months: _progressSpan,
            goals: _goals ?? const [],
            debts: _debts ?? const [],
          ),
          InsightsTab.month => _monthView(data),
          InsightsTab.toSpend => ToSpendView(
            toSpend: _toSpendData,
            isHidden: _isHidden,
            onOpen: _openToSpend,
          ),
        },
      ),
    ],
  );

  /// The Month tab, each section coming in a beat after the one above.
  Widget _monthView(InsightsData data) {
    var order = 0;
    Widget section(List<Widget> parts) => Reveal(
      order: order++,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: parts,
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        section([_net(data)]),
        section([
          const SizedBox(height: TungaSpacing.screen + 8),
          Divider(color: TungaColors.border, height: 1),
          const SizedBox(height: TungaSpacing.screen + 8),
          _moneyIn(data),
        ]),
        section([
          const SizedBox(height: TungaSpacing.screen),
          Divider(color: TungaColors.border, height: 1),
          const SizedBox(height: TungaSpacing.screen + 8),
          _moneyOut(data),
          if (_monthEnd(data) case final card?) ...[
            const SizedBox(height: TungaSpacing.screen),
            card,
          ],
          const SizedBox(height: TungaSpacing.screen + 8),
          Divider(color: TungaColors.border, height: 1),
        ]),
        if (_overBudget(data) case final over when over.isNotEmpty)
          section([
            const SizedBox(height: TungaSpacing.screen * 2),
            Text('Over budget', style: TungaText.sectionTitle),
            const SizedBox(height: TungaSpacing.base),
            for (final cycle in over) ...[
              Divider(color: TungaColors.border, height: 1),
              BudgetRow(
                key: ValueKey('over-${cycle.budget.id}'),
                cycle: cycle,
                isHidden: _isHidden,
                onTap: () => _push<void>(
                  BudgetDetailScreen(
                    ledger: widget.ledger,
                    budgetId: cycle.budget.id,
                    cycle: cycle.cycle,
                    payments: widget.payments,
                    now: widget.now,
                  ),
                ),
              ),
            ],
            Divider(color: TungaColors.border, height: 1),
          ]),
        if (_showsPace(data))
          section([
            const SizedBox(height: TungaSpacing.screen * 2),
            _pace(data),
          ]),
        if (data.report.categories?.isNotEmpty ?? true)
          section([
            const SizedBox(height: TungaSpacing.screen * 2),
            _whereItWent(data),
          ]),
        section([const SizedBox(height: TungaSpacing.screen * 2), _fees(data)]),
      ],
    );
  }

  /// The month's budgets that went past their limit; none for a month that
  /// hasn't started.
  List<BudgetCycle> _overBudget(InsightsData data) {
    final today = widget.now();
    if (data.month.isAfter(today)) return const [];
    return widget.ledger.budgets.over(BudgetCycles.of(data.month));
  }

  /// From payday, the month's days, as `25 Oct – 24 Nov`, with the year
  /// when it isn't this one. Null for calendar months, which go by name.
  String? _monthLabel() {
    if (monthStart == MonthStart.first) return null;
    final bounds = monthBounds(_month);
    final end = lastDay(bounds);
    final span = daySpan(bounds.from, end);
    return bounds.from.year == end.year && end.year != widget.now().year
        ? '$span ${end.year}'
        : span;
  }

  // ----------------------------------------------------------------- Net

  /// The days the month's figures cover: `1 – 18 Nov`, or the whole month.
  /// From payday the switcher already says them, so it's the days left, or
  /// nothing once the month is over.
  String? _span(InsightsData data) {
    final bounds = monthBounds(data.month);
    if (monthStart != MonthStart.first) {
      if (!data.isCurrentMonth) return null;
      final left =
          bounds.days - dayOfMonth(bounds.from, widget.now().toLocal());
      return switch (left) {
        0 => 'Last day',
        1 => '1 day left',
        _ => '$left days left',
      };
    }
    return daySpan(
      bounds.from,
      data.isCurrentMonth ? widget.now().toLocal() : lastDay(bounds),
    );
  }

  /// The parts added up, or null if one is unavailable.
  int? _sum(List<Money?> parts) => parts.any((part) => part == null)
      ? null
      : parts.fold<int>(0, (sum, part) => sum + part!.minor);

  String _titleOf(String planId) {
    try {
      return widget.ledger.plans.plan(planId).title;
    } on PlannedException {
      return '';
    }
  }

  Widget _net(InsightsData data) {
    final report = data.report;
    final net = report.net.total;
    final cameIn = _sum([
      report.received.total,
      report.borrowed.total,
      report.repaidToYou.total,
    ]);
    final wentOut = _sum([
      report.spent.total,
      report.loanPayments.total,
      report.lent.total,
    ]);
    final heading = data.isCurrentMonth
        ? 'Net so far'
        : monthStart == MonthStart.first
        ? 'Net in ${formatMonth(data.month)}'
        : 'Net, ${daySpan(data.month, lastDay(monthBounds(data.month)))}';
    final subtitle = net == null || cameIn == null || wentOut == null
        ? _noRate({
            ...report.received.missing,
            ...report.borrowed.missing,
            ...report.repaidToYou.missing,
            ...report.spent.missing,
            ...report.loanPayments.missing,
            ...report.lent.missing,
          })
        : [
            '${_amount(cameIn, report.currency)} in',
            '${_amount(wentOut, report.currency)} out',
            ?_span(data),
          ].join(' · ');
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
          style: TungaText.overline,
        ),
        const SizedBox(height: TungaSpacing.base),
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
                    style: TungaText.currencyPrefix.copyWith(
                      color: TungaColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: TungaSpacing.base + 4),
                if (net == null || _isHidden)
                  Text(figure, style: TungaText.hero)
                else
                  CountUp(
                    value: net.minor,
                    format: (shown) => Text(
                      formatMoney(
                        shown,
                        net.currency,
                      ).replaceFirst('${net.currency} ', ''),
                      style: TungaText.hero,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: TungaSpacing.fine),
        _Line(subtitle),
      ],
    );
  }

  // ------------------------------------------------------- Money in / out

  /// Expected on a day still to come, or late.
  String _expectedDetail(Occurrence occurrence, DateTime today) {
    final day = dayLabel(occurrence.dueOn, today: today);
    return occurrence.dueOn.isBefore(today)
        ? 'Was expected $day'
        : 'Expected $day · ${dueIn(occurrence.dueOn, today).toLowerCase()}';
  }

  _MoneyRow _pastRow(PastDue item, DateTime today, String leftWord) {
    final occurrence = item.occurrence;
    return _MoneyRow(
      label: item.title,
      detail: [TextSpan(text: _pastDetail(item, today))],
      isWarning: item.remainingMinor > 0,
      amount: item.remainingMinor > 0
          ? '${_amount(item.remainingMinor, occurrence.currency)} $leftWord'
          : _amount(occurrence.expectedMinor, occurrence.currency),
      mark: _Mark.planned,
      color: occurrence.isIncome ? TungaColors.primary : TungaColors.text,
    );
  }

  Widget _moneyIn(InsightsData data) {
    final report = data.report;
    final received = report.received.total;
    final borrowed = report.borrowed.total;
    final repaidToYou = report.repaidToYou.total;
    final current = data.stillDue.current;
    final expected = current?.expected ?? const <Occurrence>[];
    final expectedTotal = current?.expectedTotal;
    final today = rwandaToday(widget.now());
    final got = _sum([received, borrowed, repaidToYou]);
    final coming = expectedTotal != null && expectedTotal.isComplete
        ? expectedTotal.total.minor
        : null;
    final String? headline;
    if (got == null) {
      headline = _noRate({
        ...report.received.missing,
        ...report.borrowed.missing,
        ...report.repaidToYou.missing,
      });
    } else if (expected.isEmpty) {
      headline = _amount(got, report.currency);
    } else if (coming == null) {
      headline = _noRate(expectedTotal?.missing ?? const []);
    } else {
      headline = '${_amount(got + coming, report.currency)} expected';
    }
    return _MoneySection(
      title: 'Money in',
      headline: headline,
      bar: got == null
          ? const []
          : [
              (got, TungaColors.primary, false),
              if (coming != null) (coming, TungaColors.primary, true),
            ],
      rows: [
        if (received != null)
          _MoneyRow(
            label: 'Received',
            amount: _money(received),
            mark: _Mark.counted,
            color: TungaColors.primary,
            amountColor: TungaColors.primary,
          ),
        if (borrowed != null && borrowed.minor != 0)
          _MoneyRow(
            label: 'Borrowed',
            amount: _money(borrowed),
            mark: _Mark.counted,
            color: TungaColors.tertiaryText,
          ),
        if (repaidToYou != null && repaidToYou.minor != 0)
          _MoneyRow(
            label: 'Repaid to you',
            amount: _money(repaidToYou),
            mark: _Mark.counted,
            color: TungaColors.tertiaryText,
          ),
        for (final occurrence in expected)
          _MoneyRow(
            label: _titleOf(occurrence.planId),
            detail: [TextSpan(text: _expectedDetail(occurrence, today))],
            isWarning: occurrence.dueOn.isBefore(today),
            amount: _amount(occurrence.remainingMinor, occurrence.currency),
            mark: _Mark.planned,
            color: TungaColors.primary,
            onTap: _openPlanned,
          ),
        for (final item in data.stillDue.pastIncome)
          _pastRow(item, today, 'to come'),
      ],
    );
  }

  Widget _moneyOut(InsightsData data) {
    final report = data.report;
    final spent = report.spent.total;
    final loans = report.loanPayments.total;
    final lent = report.lent.total;
    final current = data.stillDue.current;
    final open = current == null
        ? const <Occurrence>[]
        : [...current.overdue, ...current.dueThisMonth];
    final today = rwandaToday(widget.now());
    final overdue = open.where((item) => item.dueOn.isBefore(today)).length;
    final owed = current?.owed;
    final due = open.isEmpty
        ? 0
        : owed != null && owed.isComplete
        ? owed.total.minor
        : null;
    final out = _sum([spent, loans, lent]);
    final String headline;
    if (out == null) {
      headline = _noRate({
        ...report.spent.missing,
        ...report.loanPayments.missing,
        ...report.lent.missing,
      });
    } else if (open.isEmpty) {
      headline = _amount(out, report.currency);
    } else if (due == null) {
      headline = _noRate(owed?.missing ?? const []);
    } else {
      headline = '${_amount(out + due, report.currency)} this month';
    }
    final next = current?.next;
    final past = data.stillDue.past;
    return _MoneySection(
      title: 'Money out',
      headline: headline,
      bar: out == null
          ? const []
          : [
              (out, TungaColors.text, false),
              if (open.isNotEmpty && due != null) (due, TungaColors.text, true),
            ],
      rows: [
        if (spent != null)
          _MoneyRow(
            label: 'Spent',
            amount: _money(spent),
            mark: _Mark.counted,
            color: TungaColors.text,
          ),
        if (loans != null && loans.minor != 0)
          _MoneyRow(
            label: 'Loan payments',
            amount: _money(loans),
            mark: _Mark.counted,
            color: TungaColors.tertiaryText,
          ),
        if (lent != null && lent.minor != 0)
          _MoneyRow(
            label: 'Lent',
            amount: _money(lent),
            mark: _Mark.counted,
            color: TungaColors.tertiaryText,
          ),
        if (open.isNotEmpty)
          _MoneyRow(
            label: 'Still due',
            detail: [
              TextSpan(text: _count(open.length, 'planned payment')),
              if (next != null)
                TextSpan(text: ' · next ${dayLabel(next.dueOn, today: today)}'),
              if (overdue > 0)
                TextSpan(
                  text: ' · $overdue overdue',
                  style: TextStyle(color: TungaColors.error),
                ),
            ],
            amount: due != null
                ? _amount(due, report.currency)
                : _amounts(_remainingByCurrency(open)),
            mark: _Mark.planned,
            color: TungaColors.text,
            onTap: _openPlanned,
          ),
        for (final item in past) _pastRow(item, today, 'left'),
      ],
      note:
          data.stillDue.hasArchivedPlans &&
              (past.isNotEmpty || data.stillDue.pastIncome.isNotEmpty)
          ? 'Archived plans show only what was paid, skipped or cancelled'
          : null,
    );
  }

  // ------------------------------------------------------------ Month end

  /// This month as it ends if what's expected comes and what's due is paid,
  /// and whether recorded balances cover what's due. Planned amounts, never
  /// added into the figures above.
  Widget? _monthEnd(InsightsData data) {
    final current = data.stillDue.current;
    if (!data.isCurrentMonth || current == null) return null;
    final open = [...current.overdue, ...current.dueThisMonth];
    if (open.isEmpty && current.expected.isEmpty) return null;
    final report = data.report;
    final net = report.net.total;
    final expectedTotal = current.expectedTotal;
    final today = rwandaToday(widget.now());
    final heading =
        'If everything lands by ${shortDay(lastDay(monthBounds(data.month)))}';
    final complete =
        net != null &&
        (open.isEmpty || current.owed.isComplete) &&
        (expectedTotal?.isComplete ?? true);
    final coming = expectedTotal?.total.minor ?? 0;
    final due = open.isEmpty ? 0 : current.owed.total.minor;
    final projected = complete ? net.minor + coming - due : 0;
    final currency = report.currency;
    final Widget? badge;
    if (open.isEmpty) {
      badge = null;
    } else if (!current.canCompare) {
      badge = _Badge(
        text: _noRate({...current.owed.missing, ...current.recorded.missing}),
      );
    } else if (current.shortMinor == 0) {
      badge = const _Badge(
        text: 'Covered by recorded balances',
        icon: Icons.check,
        tone: _Tone.good,
      );
    } else if (current.canCompareWithIncome && current.coveredOnce != null) {
      badge = _Badge(
        text:
            'Covered once ${_titleOf(current.coveredOnce!.planId)} arrives · '
            // The date stays on one line.
            '${dayLabel(current.coveredOnce!.dueOn, today: today).replaceAll(' ', ' ')}',
        icon: Icons.schedule,
        tone: _Tone.good,
      );
    } else if (current.canCompareWithIncome) {
      badge = _Badge(
        text:
            '${_amount(current.shortWithIncomeMinor, currency)} short, even '
            'with expected income',
        icon: Icons.error_outline,
        tone: _Tone.warning,
      );
    } else {
      badge = _Badge(
        text:
            '${_amount(current.shortMinor, currency)} more than recorded '
            'balances',
        icon: Icons.error_outline,
        tone: _Tone.warning,
      );
    }
    final figure = !complete
        ? '—'
        : projected < 0
        ? '−${_amount(-projected, currency)}'
        : '+${_amount(projected, currency)}';
    final sum = !complete
        ? _noRate({
            ...report.net.missing,
            ...current.owed.missing,
            ...?expectedTotal?.missing,
          })
        : [
            '${_amount(net.minor, currency)} so far',
            if (current.expected.isNotEmpty)
              '+ ${_amount(coming, currency)} expected',
            if (open.isNotEmpty) '− ${_amount(due, currency)} due',
          ].join(' ');
    return Material(
      color: TungaColors.card,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
        side: BorderSide(color: TungaColors.border),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Overline(heading),
            const SizedBox(height: TungaSpacing.base),
            Semantics(
              container: true,
              label: spokenAmount('Month net, $figure'),
              excludeSemantics: true,
              child: Wrap(
                spacing: TungaSpacing.base,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  Text(
                    figure,
                    style: TungaText.sectionTitle.copyWith(
                      fontSize: 30,
                      color: complete && projected < 0
                          ? TungaColors.warningText
                          : TungaColors.primary,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text(
                      'month net',
                      style: TungaText.bodySmall.copyWith(
                        color: TungaColors.secondaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: TungaSpacing.fine),
            _Line(sum),
            if (badge != null) ...[
              const SizedBox(height: TungaSpacing.screen),
              badge,
            ],
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------- Pace

  bool _showsPace(InsightsData data) {
    final days = data.report.spentByDay;
    return days != null && (days.isNotEmpty || data.previous != null);
  }

  Widget _pace(InsightsData data) {
    final report = data.report;
    final bounds = monthBounds(data.month);
    final days = bounds.days;
    final shownDays = data.isCurrentMonth
        ? dayOfMonth(bounds.from, widget.now().toLocal())
        : days;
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
    final monthName = formatMonth(namedMonth(data.month)).split(' ').first;
    final previousName = formatMonth(namedMonth(data.previousMonth))
        .split(' ')
        .first;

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
        Text('Spending pace', style: TungaText.sectionTitle),
        if (change != null) ...[
          const SizedBox(height: TungaSpacing.base + 4),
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
        const SizedBox(height: TungaSpacing.screen + 4),
        Grow(
          builder: (context, t) => PaceChart(
            progress: t,
            current: current,
            previous: previous,
            days: days,
            currentLabel: monthName,
            previousLabel: previousName,
            startLabel: shortDay(bounds.from),
            endLabel: shortDay(lastDay(bounds)),
            showsToday: data.isCurrentMonth,
            note: note,
            semanticsLabel: spokenAmount('$spoken.'),
          ),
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
    final hasMore = (categories?.length ?? 0) > _topCategories;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text('Where it went', style: TungaText.sectionTitle),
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
        const SizedBox(height: TungaSpacing.base),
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
              fraction: spent <= 0 || category.amount.minor <= 0
                  ? 0
                  : category.amount.minor / spent,
              isTop: index == 0,
              order: index,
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
      detail = _count(count, 'charge');
    }
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: TungaSpacing.screen + 2),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: TungaSpacing.base + 4,
        runSpacing: TungaSpacing.fine,
        children: [
          Text('Fees', style: TungaText.body.copyWith(fontSize: 17)),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: TungaSpacing.base + 4,
            children: [
              Text(
                detail,
                style: TungaText.bodySmall.copyWith(
                  color: TungaColors.secondaryText,
                ),
              ),
              if (total != null)
                Text(
                  _money(total),
                  style: TungaText.figure.copyWith(fontWeight: FontWeight.w700),
                ),
            ],
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Divider(color: TungaColors.border, height: 1),
        Semantics(
          container: true,
          button: count > 0,
          label: spokenAmount(
            'Fees, ${total == null ? '' : '${_money(total)}, '}$detail',
          ),
          excludeSemantics: true,
          child: count > 0 ? InkWell(onTap: _openFees, child: row) : row,
        ),
        Divider(color: TungaColors.border, height: 1),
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
      foregroundColor: TungaColors.text,
      disabledForegroundColor: TungaColors.tertiaryText,
      minimumSize: const Size(40, TungaSpacing.tapTarget),
      padding: EdgeInsets.zero,
    );
    return DecoratedBox(
      decoration: ShapeDecoration(
        shape: StadiumBorder(side: BorderSide(color: TungaColors.border)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous month',
            icon: const Icon(Icons.chevron_left, size: 20),
            style: arrow,
            onPressed: onPrevious,
          ),
          // Shrinks only when a narrow phone has very large text.
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label,
                semanticsLabel: spoken,
                maxLines: 1,
                style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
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

/// Counted money is a filled square; planned money an outlined one, as on
/// the bar, so colour isn't all that tells them apart.
enum _Mark { counted, planned }

/// Money in or money out: a heading with its total, a bar, and its rows.
class _MoneySection extends StatelessWidget {
  const _MoneySection({
    required this.title,
    required this.headline,
    required this.bar,
    required this.rows,
    this.note,
  });

  final String title;
  final String? headline;

  /// Each part's amount and colour, and whether it's still to come.
  final List<(int, Color, bool)> bar;
  final List<_MoneyRow> rows;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final total = bar.fold<int>(0, (sum, part) => sum + part.$1.abs());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: TungaSpacing.base,
          children: [
            Text(title, style: TungaText.sectionTitle),
            if (headline case final text?)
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
        ),
        if (total > 0) ...[
          const SizedBox(height: TungaSpacing.screen),
          Grow(
            order: 1,
            builder: (context, t) => FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: t,
              child: _MoneyBar(
                parts: [
                  for (final (minor, color, isPlanned) in bar)
                    if (minor > 0) (minor / total, color, isPlanned),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: TungaSpacing.base),
        for (final (index, row) in rows.indexed) ...[
          if (index > 0) Divider(color: TungaColors.border, height: 1),
          row,
        ],
        if (note case final text?) ...[
          const SizedBox(height: TungaSpacing.base),
          _Line(text),
        ],
      ],
    );
  }
}

/// One line of a section: a mark, what it is, maybe when, and how much.
class _MoneyRow extends StatelessWidget {
  const _MoneyRow({
    required this.label,
    required this.amount,
    required this.mark,
    required this.color,
    this.detail = const [],
    this.isWarning = false,
    this.amountColor,
    this.onTap,
  });

  final String label;
  final List<InlineSpan> detail;
  final bool isWarning;
  final String amount;
  final _Mark mark;
  final Color color;
  final Color? amountColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final words = detail.map((span) => span.toPlainText()).join();
    // At large text the amount goes under the words, so the words keep room.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final figure = Text(
      amount,
      style: TungaText.figure.copyWith(
        fontWeight: FontWeight.w700,
        color: amountColor,
      ),
    );
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base + 4),
      child: Row(
        children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: mark == _Mark.counted ? color : null,
              border: Border.all(color: color, width: 1.5),
              borderRadius: BorderRadius.circular(3),
            ),
          ),
          const SizedBox(width: TungaSpacing.screen),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: TungaText.body),
                if (detail.isNotEmpty)
                  Text.rich(
                    TextSpan(children: detail),
                    style: TungaText.caption.copyWith(
                      color: isWarning
                          ? TungaColors.warningText
                          : TungaColors.secondaryText,
                    ),
                  ),
                if (stacked) ...[const SizedBox(height: 2), figure],
              ],
            ),
          ),
          if (!stacked) ...[const SizedBox(width: TungaSpacing.base), figure],
          if (onTap != null) ...[
            const SizedBox(width: TungaSpacing.base),
            Icon(
              Icons.chevron_right,
              size: 20,
              color: TungaColors.tertiaryText,
            ),
          ],
        ],
      ),
    );
    return Semantics(
      container: true,
      button: onTap != null,
      label: spokenAmount(
        [label, if (words.isNotEmpty) words, amount].join(', '),
      ),
      excludeSemantics: true,
      child: onTap == null ? row : InkWell(onTap: onTap, child: row),
    );
  }
}

/// The parts side by side, each as long as its share: counted money solid,
/// money still to come hatched.
class _MoneyBar extends StatelessWidget {
  const _MoneyBar({required this.parts});

  final List<(double, Color, bool)> parts;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        height: 12,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (index, (share, color, isPlanned)) in parts.indexed) ...[
              if (index > 0) const SizedBox(width: 4),
              Expanded(
                flex: (share * 1000).round().clamp(1, 1000),
                child: isPlanned
                    ? CustomPaint(painter: _HatchPainter(color))
                    : DecoratedBox(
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

class _HatchPainter extends CustomPainter {
  const _HatchPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final shape = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(6),
    );
    canvas.save();
    canvas.clipRRect(shape);
    final stripe = Paint()
      ..color = color.withValues(alpha: 0.45)
      ..strokeWidth = 1.5;
    for (var x = -size.height; x < size.width; x += 6) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        stripe,
      );
    }
    canvas.restore();
    canvas.drawRRect(
      shape.deflate(0.75),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
  }

  @override
  bool shouldRepaint(_HatchPainter old) => old.color != color;
}

class _Overline extends StatelessWidget {
  const _Overline(this.text);

  final String text;

  @override
  Widget build(BuildContext context) =>
      Text(text.toUpperCase(), semanticsLabel: text, style: TungaText.overline);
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
        style: TungaText.bodySmall.copyWith(color: TungaColors.secondaryText),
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
          color: TungaColors.raised,
          shape: const StadiumBorder(),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: TungaColors.text),
              const SizedBox(width: TungaSpacing.base),
              Flexible(
                child: Text(
                  text,
                  style: TungaText.bodySmall.copyWith(color: TungaColors.text),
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
        TungaColors.primary.withValues(alpha: 0.12),
        TungaColors.primary,
      ),
      _Tone.warning => (TungaColors.warningSurface, TungaColors.warningText),
      _Tone.neutral => (TungaColors.raised, TungaColors.secondaryText),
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
                const SizedBox(width: TungaSpacing.base),
              ],
              Flexible(
                child: Text(
                  text,
                  style: TungaText.bodySmall.copyWith(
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
    this.order = 0,
  });

  /// Which bar it is, so each grows a beat after the one above.
  final int order;

  final String name;
  final String amount;
  final String? share;

  /// Its share of what was spent, from 0 to 1.
  final double fraction;

  /// The biggest category is in the accent colour, the rest in grey.
  final bool isTop;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final spoken = share == null ? '$name, $amount' : '$name, $amount, $share';
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The amount moves under the name when both can't fit.
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: TungaSpacing.base,
            children: [
              Text(name, style: TungaText.body),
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
                        style: TextStyle(color: TungaColors.secondaryText),
                      ),
                  ],
                ),
                style: TungaText.bodySmall.copyWith(color: TungaColors.text),
              ),
            ],
          ),
          const SizedBox(height: TungaSpacing.base),
          Grow(
            order: order,
            builder: (context, grown) => ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox(
                height: 8,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(color: TungaColors.border),
                    ),
                    FractionallySizedBox(
                      widthFactor: fraction.clamp(0, 1) * grown,
                      heightFactor: 1,
                      child: ColoredBox(
                        color: isTop
                            ? TungaColors.primary
                            : TungaColors.tertiaryText,
                      ),
                    ),
                  ],
                ),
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

/// Asks for the safety cushion in one currency. Gives a record holding the
/// amount, zero included, or null in it to unset it; nothing when cancelled.
class CushionDialog extends StatefulWidget {
  const CushionDialog({
    super.key,
    required this.currency,
    required this.initial,
    required this.isSet,
  });

  final String currency;
  final String initial;
  final bool isSet;

  @override
  State<CushionDialog> createState() => _CushionDialogState();
}

class _CushionDialogState extends State<CushionDialog> {
  final _key = GlobalKey<FormState>();
  late final _amount = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text('Safety cushion in ${widget.currency}'),
    content: Form(
      key: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            "Kept out of what's safe to spend, for surprises. It holds no "
            "money; it's only left out. Zero is fine.",
            style: TungaText.bodySmall,
          ),
          const SizedBox(height: TungaSpacing.base),
          TextFormField(
            controller: _amount,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Cushion',
              prefixText: '${widget.currency} ',
            ),
            validator: (value) {
              final text = value?.trim() ?? '';
              if (text.isEmpty) return 'Enter an amount, or 0.';
              if (parseAmount(text, widget.currency) == null) {
                return 'Enter a valid amount in ${widget.currency}.';
              }
              return null;
            },
          ),
        ],
      ),
    ),
    actions: [
      if (widget.isSet)
        TextButton(
          onPressed: () => Navigator.of(context).pop((null,)),
          child: const Text('Remove'),
        ),
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: () {
          if (!_key.currentState!.validate()) return;
          Navigator.of(context)
              .pop((parseAmount(_amount.text.trim(), widget.currency),));
        },
        child: const Text('Save'),
      ),
    ],
  );
}
