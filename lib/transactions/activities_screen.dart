import 'package:flutter/material.dart';

import '../widgets/motion.dart';
import '../accounts/account_labels.dart';
import '../accounts/account_period.dart';
import '../beneficiaries/beneficiary_matching.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../insights/money_figures.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/payment_rail.dart';
import '../payments/payment_status.dart';
import '../payments/payment_status_screen.dart';
import '../theme/tunga_theme.dart';
import '../widgets/tunga_dropdown_field.dart';
import 'activity_labels.dart';
import 'activity_summary.dart';
import 'activity_tile.dart';
import '../planned/planned_calendar.dart';
import 'month_calendar.dart';
import 'transaction_detail_screen.dart';
import '../app/app_menu.dart';

const String _all = 'all';

/// Which transactions each filter chip shows.
const Map<String, Set<TransactionType>> _typeFilters = {
  'Payments': {TransactionType.expense, TransactionType.payment},
  'Transfers': {TransactionType.transfer},
  'Income': {TransactionType.income},
  'Refunds and reversals': {TransactionType.refund, TransactionType.reversal},
  // Every fee, including those inside another transaction. See _showsFees.
  'Fees': {},
  'Balance changes': {
    TransactionType.openingBalance,
    TransactionType.adjustment,
  },
};

/// Which entries to show by how the money moved, or didn't.
enum _StatusFilter {
  all('All'),
  completed('Completed'),
  waiting('Waiting'),
  failed('Failed'),
  cancelled('Cancelled');

  const _StatusFilter(this.label);

  final String label;
}

/// One line in the list: a posted transaction, or a payment that hasn't posted.
class _Entry {
  const _Entry(this.occurredAt, this.build);

  final DateTime occurredAt;
  final Widget Function() build;
}

/// The history of every transaction, and the payments that didn't post: those
/// waiting for an answer, and those that failed or were cancelled.
class ActivitiesScreen extends StatefulWidget {
  const ActivitiesScreen({
    super.key,
    required this.ledger,
    this.payments,
    this.accountId,
    this.beneficiaryId,
    this.payee,
    this.categoryId,
    this.categoryIds,
    this.initialMonth,
    this.days,
    this.initialTypeFilter,
    this.showsCalendar = false,
    this.title = 'Activity',
    this.refreshCount = 0,
    this.now = DateTime.now,
  });

  final Ledger ledger;

  /// Lists payments that didn't post, when given.
  final PaymentOrchestrator? payments;

  /// The account to start filtered to.
  final String? accountId;

  /// The beneficiary to show only payments to.
  final String? beneficiaryId;

  /// Who to show only transactions with, when they aren't a beneficiary.
  final Payee? payee;

  /// The category to show only transactions in.
  final String? categoryId;

  /// Categories to show only transactions in, such as a budget's.
  final Set<String>? categoryIds;

  /// The month the calendar starts on, instead of this one.
  final DateTime? initialMonth;

  /// Only these days, without the calendar: such as Insights' month from
  /// payday, which a calendar month can't show.
  final ({DateTime from, DateTime until})? days;

  /// The filter chip chosen to start with, such as 'Fees'.
  final String? initialTypeFilter;

  /// Whether to show one month or day at a time, with a calendar to choose it.
  final bool showsCalendar;

  final String title;

  /// When this changes, the screen loads its data again.
  final int refreshCount;

  /// The current time. Tests can provide a fixed one.
  final DateTime Function() now;

  @override
  State<ActivitiesScreen> createState() => _ActivitiesScreenState();
}

class _ActivitiesScreenState extends State<ActivitiesScreen> {
  static const int _pageSize = 50;

  final _search = TextEditingController();
  bool _isSearching = false;
  List<TrackedAccount> _accounts = const [];
  late String _accountFilter = widget.accountId ?? _all;
  late String _typeFilter = widget.initialTypeFilter ?? _all;
  _StatusFilter _status = _StatusFilter.all;
  AccountPeriod _period = AccountPeriod.allTime;

  /// A day in the calendar's week, or month when [_isMonth], as a calendar
  /// day. Opened on a month, it shows that month; otherwise this week.
  late DateTime _anchor = _dayOf(widget.initialMonth ?? widget.now());
  late bool _isMonth = widget.initialMonth != null;

  /// The calendar day tapped, whose transactions show instead of the rest.
  DateTime? _selectedDay;
  List<ActivityItem> _items = const [];
  List<PaymentIntent> _waiting = const [];
  List<PaymentIntent> _didNotGo = const [];
  MoneyFigures _summary = MoneyFigures.of(const [], const MoneyLinks());

  /// What went out today and yesterday, by currency, for their headings.
  Map<ActivityDay, Map<String, int>> _daySpent = const {};

  /// The summary in the reporting currency, when it's in more than one; in
  /// one currency it shows as it is.
  MoneyReport? get _converted {
    final summary = _summary;
    final codes = {
      ...summary.received.keys,
      ...summary.spent.keys,
      ...summary.loanPayments.keys,
      ...summary.borrowed.keys,
      ...summary.lent.keys,
      ...summary.repaidToYou.keys,
    };
    if (codes.length < 2) return null;
    return MoneyReport.of(
      summary,
      widget.ledger.reportingCurrency,
      widget.ledger.rates,
    );
  }

  bool _hasMore = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(ActivitiesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount) _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  String? get _accountId => _accountFilter == _all ? null : _accountFilter;

  /// The totals cover this month, unless a shorter period is chosen.
  AccountPeriod get _summaryPeriod =>
      _period == AccountPeriod.allTime ? AccountPeriod.thisMonth : _period;

  /// Search looks through every date, so the calendar steps aside for it.
  bool get _usesCalendar => widget.showsCalendar && !_isSearching;

  DateTime get _today {
    final now = widget.now();
    return DateTime(now.year, now.month, now.day);
  }

  /// The calendar day [time] falls on.
  static DateTime _dayOf(DateTime time) =>
      DateTime.utc(time.year, time.month, time.day);

  /// The week or month the calendar shows, from its first day's start to the
  /// end of its last.
  ({DateTime from, DateTime until}) get _shown {
    final (first, last) = calendarRange(_anchor, month: _isMonth);
    return (
      from: DateTime(first.year, first.month, first.day),
      until: DateTime(last.year, last.month, last.day + 1),
    );
  }

  DateTime? get _from {
    if (widget.days case final days?) return days.from;
    if (!_usesCalendar) return _period.from(widget.now());
    final day = _selectedDay;
    return day == null ? _shown.from : DateTime(day.year, day.month, day.day);
  }

  DateTime? get _until {
    if (widget.days case final days?) return days.until;
    if (!_usesCalendar) return _period.until(widget.now());
    final day = _selectedDay;
    return day == null
        ? _shown.until
        : DateTime(day.year, day.month, day.day + 1);
  }

  /// Whether the calendar shows the week or month today is in.
  bool get _isCurrent {
    final shown = _shown;
    final now = widget.now();
    return !now.isBefore(shown.from) && now.isBefore(shown.until);
  }

  /// What the totals cover, as the calendar shows it.
  String get _calendarLabel => _isCurrent
      ? (_isMonth ? 'This month' : 'This week')
      : (_isMonth ? formatMonth(_anchor) : weekLabel(weekStart(_anchor)));

  bool get _hasFilters =>
      _accountFilter != (widget.accountId ?? _all) ||
      _status != _StatusFilter.all ||
      _period != AccountPeriod.allTime;

  bool get _showsFees => _typeFilter == 'Fees';

  List<ActivityItem> _fetch(int offset) {
    return widget.ledger.activities(
      accountId: _accountId,
      beneficiaryId: widget.beneficiaryId,
      payee: widget.payee,
      categoryId: widget.categoryId,
      categoryIds: widget.categoryIds,
      types: _showsFees ? null : _typeFilters[_typeFilter],
      withFeeOnly: _showsFees,
      from: _from,
      until: _until,
      search: _search.text,
      limit: _pageSize,
      offset: offset,
    );
  }

  bool _paymentMatches(PaymentIntent payment) {
    final term = _search.text.trim().toLowerCase();
    if (_typeFilter != _all && _typeFilter != 'Payments') return false;
    if (_accountId != null && payment.sourceAccountId != _accountId) {
      return false;
    }
    final created = payment.createdAt.toLocal();
    final from = _from;
    final until = _until;
    if ((from != null && created.isBefore(from)) ||
        (until != null && !created.isBefore(until))) {
      return false;
    }
    if (widget.beneficiaryId != null &&
        payment.beneficiaryId != widget.beneficiaryId) {
      return false;
    }
    if (widget.payee case final payee?) {
      final number = recipientNumberKey(payment.destinationIdentifier);
      final matches = payee.numberKey != null && number != null
          ? number == payee.numberKey
          : recipientNameKey(payment.recipientName) == payee.nameKey;
      if (!matches) return false;
    }
    return term.isEmpty ||
        (payment.recipientName ?? '').toLowerCase().contains(term) ||
        payment.destinationIdentifier.contains(term) ||
        payment.reference.toLowerCase().contains(term);
  }

  void _load() {
    final now = widget.now();
    _accounts = widget.ledger.accounts(includeArchived: true);
    final status = _status;
    // Posted transactions are the completed ones.
    _items = status == _StatusFilter.all || status == _StatusFilter.completed
        ? _fetch(0)
        : const [];
    _hasMore = _items.length == _pageSize;
    _waiting = status == _StatusFilter.all || status == _StatusFilter.waiting
        ? (widget.payments?.waiting() ?? const <PaymentIntent>[])
              .where(_paymentMatches)
              .toList()
        : const [];
    _didNotGo = (widget.payments?.didNotGo() ?? const <PaymentIntent>[])
        .where(
          (payment) => switch (status) {
            _StatusFilter.all => true,
            _StatusFilter.failed => payment.status == PaymentStatus.failed,
            _StatusFilter.cancelled =>
              payment.status == PaymentStatus.cancelled,
            _StatusFilter.completed || _StatusFilter.waiting => false,
          },
        )
        .where(_paymentMatches)
        .toList();
    // Counted the same way as Insights.
    _summary = MoneyFigures.of(
      widget.ledger.activities(
        accountId: _accountId,
        beneficiaryId: widget.beneficiaryId,
        payee: widget.payee,
        categoryId: widget.categoryId,
        categoryIds: widget.categoryIds,
        // The whole week or month shown, even when one of its days is chosen.
        from:
            widget.days?.from ??
            (_usesCalendar ? _shown.from : _summaryPeriod.from(now)),
        until:
            widget.days?.until ??
            (_usesCalendar ? _shown.until : _summaryPeriod.until(now)),
      ),
      widget.ledger.moneyLinks(),
      accountId: _accountId,
    );
    // Counted like the summary's Spent, so a day's figure is part of it.
    _daySpent = {
      for (final (day, ago) in [
        (ActivityDay.today, 0),
        (ActivityDay.yesterday, 1),
      ])
        day: _moneyOut(
          MoneyFigures.of(
            widget.ledger.activities(
              accountId: _accountId,
              beneficiaryId: widget.beneficiaryId,
              payee: widget.payee,
              categoryId: widget.categoryId,
              categoryIds: widget.categoryIds,
              from: DateTime(now.year, now.month, now.day - ago),
              until: DateTime(now.year, now.month, now.day - ago + 1),
            ),
            widget.ledger.moneyLinks(),
            accountId: _accountId,
          ),
        ),
    };
  }

  void _reload() => setState(_load);

  void _loadMore() {
    final more = _fetch(_items.length);
    setState(() {
      _items = [..._items, ...more];
      _hasMore = more.length == _pageSize;
    });
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) _reload();
  }

  void _toggleSearch() {
    setState(() {
      _isSearching = !_isSearching;
      if (!_isSearching) _search.clear();
      _load();
    });
  }

  /// Back or on a week, or a month, showing all of it.
  void _move(int by) {
    _anchor = _isMonth
        ? DateTime.utc(_anchor.year, _anchor.month + by, 1)
        : DateTime.utc(_anchor.year, _anchor.month, _anchor.day + 7 * by);
    _selectedDay = null;
    _reload();
  }

  /// Between a week and the whole month. Back to a week, it's the chosen
  /// day's, else today's when today is in the month, else the month's first.
  void _toggle() {
    final today = _dayOf(widget.now());
    if (_isMonth) {
      _anchor =
          _selectedDay ??
          (today.year == _anchor.year && today.month == _anchor.month
              ? today
              : DateTime.utc(_anchor.year, _anchor.month, 1));
    }
    _isMonth = !_isMonth;
    if (_selectedDay case final day?
        when !_isMonth && weekStart(day) != weekStart(_anchor)) {
      _selectedDay = null;
    }
    _reload();
  }

  void _tapDay(DateTime day) {
    _selectedDay = day == _selectedDay ? null : day;
    _reload();
  }

  Future<void> _openFilters() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: TungaColors.surface,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final text = Theme.of(context).textTheme;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Filters',
                    style: text.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: TungaSpacing.screen),
                  TungaDropdownField<String>(
                    label: 'Account',
                    value: _accountFilter,
                    entries: {
                      _all: 'All accounts',
                      for (final account in _accounts) account.id: account.name,
                    },
                    onSelected: (value) {
                      _accountFilter = value ?? _all;
                      _reload();
                      setSheetState(() {});
                    },
                  ),
                  const SizedBox(height: TungaSpacing.screen),
                  Text('Status', style: text.labelLarge),
                  const SizedBox(height: TungaSpacing.base),
                  Wrap(
                    spacing: TungaSpacing.base,
                    runSpacing: TungaSpacing.base,
                    children: [
                      for (final status in _StatusFilter.values)
                        _FilterChip(
                          label: status.label,
                          isSelected: status == _status,
                          onTap: () {
                            _status = status;
                            _reload();
                            setSheetState(() {});
                          },
                        ),
                    ],
                  ),
                  if (!widget.showsCalendar) ...[
                    const SizedBox(height: TungaSpacing.screen),
                    Text('Period', style: text.labelLarge),
                    const SizedBox(height: TungaSpacing.base),
                    Wrap(
                      spacing: TungaSpacing.base,
                      runSpacing: TungaSpacing.base,
                      children: [
                        for (final period in AccountPeriod.values)
                          _FilterChip(
                            label: period.label,
                            isSelected: period == _period,
                            onTap: () {
                              _period = period;
                              _reload();
                              setSheetState(() {});
                            },
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: TungaSpacing.screen),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Done'),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// What most identifies a transaction, with its category when that adds
  /// something, such as `Groceries – Nakumatt`.
  List<_Entry> _entries() {
    final now = widget.now();
    return [
      for (final payment in _waiting)
        _Entry(
          payment.createdAt,
          () => ActivityTile(
            padding: const EdgeInsets.symmetric(vertical: 12),
            icon: Icons.hourglass_empty,
            title:
                payment.recipientName ??
                formatDestination(payment.destinationIdentifier),
            subtitle: formatActivityWhen(payment.createdAt, now),
            status: 'Waiting for your answer',
            isWarning: true,
            // With the fee, as it will be once it posts.
            amount:
                '−${formatMoney(payment.amountMinor + (payment.knownFeeMinor ?? 0), payment.currency)}',
            isPositive: false,
            onTap: () => _push(
              PaymentStatusScreen(
                payments: widget.payments!,
                intentId: payment.id,
                ledger: widget.ledger,
              ),
            ),
          ),
        ),
      for (final payment in _didNotGo)
        _Entry(
          payment.createdAt,
          () => ActivityTile(
            padding: const EdgeInsets.symmetric(vertical: 12),
            icon: payment.status == PaymentStatus.failed
                ? Icons.error_outline
                : Icons.cancel_outlined,
            title:
                payment.recipientName ??
                formatDestination(payment.destinationIdentifier),
            subtitle: formatActivityWhen(payment.createdAt, now),
            status: payment.status == PaymentStatus.failed
                ? 'Failed'
                : 'Cancelled',
            // No sign, because no money moved.
            amount: formatMoney(payment.amountMinor, payment.currency),
            isPositive: false,
            onTap: () => _push(
              PaymentStatusScreen(
                payments: widget.payments!,
                intentId: payment.id,
                ledger: widget.ledger,
              ),
            ),
          ),
        ),
      for (final item in _items)
        _Entry(
          item.occurredAt,
          () => ActivityTile(
            padding: const EdgeInsets.symmetric(vertical: 12),
            icon: _showsFees ? TransactionType.fee.icon : itemIcon(item),
            leading: _showsFees ? null : itemLeading(item),
            title: itemListTitle(item),
            subtitle: withConversion(
              formatActivityWhen(item.occurredAt, now),
              item,
            ),
            status: item.needsReview ? 'Check this' : evidenceLabel(item),
            isWarning: item.needsReview,
            amount: _showsFees
                ? itemFeeAmount(item, accountId: _accountId)
                : itemAmount(item, accountId: _accountId),
            isPositive: itemIsPositive(item, accountId: _accountId),
            onTap: () => _push(
              TransactionDetailScreen(
                ledger: widget.ledger,
                transactionId: item.id,
                now: widget.now,
              ),
            ),
          ),
        ),
    ]..sort((a, b) => b.occurredAt.compareTo(a.occurredAt));
  }

  /// A round outlined button in the header.
  ButtonStyle get _headerButton => IconButton.styleFrom(
    fixedSize: const Size.square(TungaSpacing.tapTarget),
    foregroundColor: TungaColors.text,
    side: BorderSide(color: TungaColors.border),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = widget.now();
    final entries = _entries();
    final menu = menuButton(context);
    return Scaffold(
      appBar: AppBar(
        leading: menu,
        leadingWidth: menu == null ? null : menuButtonWidth,
        titleSpacing: menu == null ? TungaSpacing.gutter : 12,
        title: Text(widget.title, style: TungaText.screenTitle),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Close search' : 'Search',
            icon: Icon(_isSearching ? Icons.close : Icons.search, size: 20),
            style: _headerButton,
            onPressed: _toggleSearch,
          ),
          const SizedBox(width: TungaSpacing.base),
          IconButton(
            style: _headerButton,
            tooltip: 'Filters',
            icon: Badge(
              isLabelVisible: _hasFilters,
              backgroundColor: TungaColors.primaryFill,
              smallSize: 8,
              child: const Icon(Icons.tune, size: 20),
            ),
            onPressed: _openFilters,
          ),
          const SizedBox(width: TungaSpacing.gutter),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          // Clear of the floating bar, with rows scrolling under it.
          padding: EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.fine,
            TungaSpacing.gutter,
            MediaQuery.paddingOf(context).bottom + TungaSpacing.base,
          ),
          children: staggered([
            if (_isSearching) ...[
              TextField(
                controller: _search,
                autofocus: true,
                textInputAction: TextInputAction.search,
                decoration: const InputDecoration(
                  labelText: 'Search',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => _reload(),
              ),
              const SizedBox(height: TungaSpacing.base),
            ],
            if (_usesCalendar) ...[
              PlannedCalendar(
                anchor: _anchor,
                isMonth: _isMonth,
                today: _dayOf(_today),
                selectedDay: _selectedDay,
                marks: const {},
                lastDay: _dayOf(_today),
                onMove: _move,
                onToggle: _toggle,
                onDayTap: _tapDay,
              ),
              const SizedBox(height: TungaSpacing.base + 4),
            ],
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final filter in [_all, ..._typeFilters.keys]) ...[
                    _FilterChip(
                      label: filter == _all ? 'All' : filter,
                      isSelected: filter == _typeFilter,
                      onTap: () {
                        _typeFilter = filter;
                        _reload();
                      },
                    ),
                    const SizedBox(width: TungaSpacing.base),
                  ],
                ],
              ),
            ),
            const SizedBox(height: TungaSpacing.base + 4),
            _SummaryCard(
              periodLabel: _usesCalendar
                  ? _calendarLabel
                  : _summaryPeriod.label,
              summary: _summary,
              fallbackCurrency: _accounts.firstOrNull?.currency ?? 'RWF',
              converted: _converted,
            ),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.all(TungaSpacing.screen * 2),
                child: Text(
                  _usesCalendar
                      ? 'No transactions.'
                      : 'No transactions match these filters.',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(
                    color: TungaColors.secondaryText,
                  ),
                ),
              )
            else
              for (final day in ActivityDay.values)
                if (entries.any(
                  (entry) => ActivityDay.of(entry.occurredAt, now) == day,
                )) ...[
                  const SizedBox(height: TungaSpacing.screen + 4),
                  // The calendar already says which earlier day this is.
                  if (!(_usesCalendar &&
                      _selectedDay != null &&
                      day == ActivityDay.earlier))
                    Padding(
                      padding: const EdgeInsets.only(bottom: TungaSpacing.base),
                      child: Row(
                        children: [
                          Text(
                            day.label.toUpperCase(),
                            semanticsLabel: day.label,
                            style: TungaText.overline,
                          ),
                          const SizedBox(width: TungaSpacing.base),
                          // Wraps under itself at large text, on the right.
                          if (_daySpent[day] case final spent?
                              when spent.values.any((minor) => minor != 0))
                            Expanded(
                              child: Text(
                                'Spent ${[for (final code in spent.keys.toList()..sort()) formatMoney(spent[code]!, code)].join(' · ')}',
                                textAlign: TextAlign.end,
                                style: TungaText.caption,
                              ),
                            ),
                        ],
                      ),
                    ),
                  // Flat rows, each under a hairline.
                  for (final entry in entries)
                    if (ActivityDay.of(entry.occurredAt, now) == day) ...[
                      Divider(color: TungaColors.border),
                      entry.build(),
                    ],
                ],
            if (_hasMore) ...[
              const SizedBox(height: TungaSpacing.base),
              TextButton(onPressed: _loadMore, child: const Text('Load more')),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Spent with loan payments and money lent, the way Insights counts money out.
Map<String, int> _moneyOut(MoneyFigures figures) {
  final parts = [figures.spent, figures.loanPayments, figures.lent];
  return {
    for (final code in {for (final part in parts) ...part.keys})
      code: parts.fold(0, (sum, part) => sum + (part[code] ?? 0)),
  };
}

/// A text-only chip. Chosen, it has an accent outline on a raised surface.
class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? TungaColors.raised : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: isSelected ? TungaColors.primary : TungaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: TungaSpacing.tapTarget - 4,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: TungaText.chip.copyWith(
                    color: isSelected ? TungaColors.text : TungaColors.softText,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.periodLabel,
    required this.summary,
    required this.fallbackCurrency,
    this.converted,
  });

  final String periodLabel;
  final MoneyFigures summary;
  final String fallbackCurrency;

  /// The figures in the reporting currency, when they're in more than one.
  final MoneyReport? converted;

  /// [reported] added up as one amount when they could all be converted,
  /// else [amounts] with each currency on its own line.
  String _figure(Map<String, int> amounts, List<ReportedMoney?> reported) {
    final totals = [for (final part in reported) part?.total];
    if (totals.every((total) => total != null)) {
      final sum = totals.fold<int>(0, (sum, total) => sum + total!.minor);
      return formatMoney(sum, totals.first!.currency);
    }
    return _totals(amounts);
  }

  /// Spent with loan payments and money lent, and Received with money
  /// borrowed and repaid to the person, the way Insights counts money out and
  /// in, so the two never differ.
  Map<String, int> _add(List<Map<String, int>> parts) => {
    for (final code in {for (final part in parts) ...part.keys})
      code: parts.fold(0, (sum, part) => sum + (part[code] ?? 0)),
  };

  Map<String, int> get _out => _moneyOut(summary);

  Map<String, int> get _in =>
      _add([summary.received, summary.borrowed, summary.repaidToYou]);

  /// The currencies money went out and came in, or the fallback.
  List<String> get _currencies {
    final codes = {..._out.keys, ..._in.keys}.toList()..sort();
    return codes.isEmpty ? [fallbackCurrency] : codes;
  }

  String _totals(Map<String, int> amounts) {
    // Different currencies can't be added together, so each gets its own line.
    return [
      for (final code in _currencies) formatMoney(amounts[code] ?? 0, code),
    ].join('\n');
  }

  /// Such as `this month`, or `in October 2026`.
  String get _period =>
      periodLabel == AccountPeriod.thisMonth.label || periodLabel == 'This week'
      ? periodLabel.toLowerCase()
      : 'in $periodLabel';

  @override
  Widget build(BuildContext context) {
    final out = _Total(
      label: 'Spent $_period',
      value: _figure(_out, [
        converted?.spent,
        converted?.loanPayments,
        converted?.lent,
      ]),
      color: TungaColors.text,
    );
    final incoming = _Total(
      label: 'Received $_period',
      value: _figure(_in, [
        converted?.received,
        converted?.borrowed,
        converted?.repaidToYou,
      ]),
      color: TungaColors.positive,
    );
    // Side by side can't hold a whole amount at large text, so stack them.
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Padding(
      padding: const EdgeInsets.only(top: TungaSpacing.screen),
      child: Column(
        children: [
          Divider(color: TungaColors.border),
          const SizedBox(height: 14),
          if (isStacked)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                out,
                const SizedBox(height: TungaSpacing.base),
                incoming,
              ],
            )
          else
            IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(child: out),
                  VerticalDivider(width: 33, color: TungaColors.border),
                  Expanded(child: incoming),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({required this.label, required this.value, required this.color});

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Shrinks a little so both totals' labels stay on one line.
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, maxLines: 1, style: TungaText.caption),
        ),
        const SizedBox(height: 2),
        Text(value, style: TungaText.figure.copyWith(color: color)),
      ],
    );
  }
}
