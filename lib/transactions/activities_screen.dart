import 'package:flutter/material.dart';

import '../widgets/motion.dart';
import '../accounts/account_labels.dart';
import '../accounts/account_period.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../insights/money_figures.dart';
import '../insights/month_bounds.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/payment_rail.dart';
import '../payments/payment_status.dart';
import '../payments/payment_status_screen.dart';
import '../theme/ranga_theme.dart';
import '../widgets/ranga_dropdown_field.dart';
import 'activity_labels.dart';
import 'activity_summary.dart';
import 'activity_tile.dart';
import 'month_calendar.dart';
import 'transaction_detail_screen.dart';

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
    this.categoryId,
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

  /// The category to show only transactions in.
  final String? categoryId;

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
  late DateTime _month = monthBounds(
    widget.initialMonth ?? widget.now(),
    start: MonthStart.first,
  ).from;
  DateTime? _selectedDay;
  List<ActivityItem> _items = const [];
  List<PaymentIntent> _waiting = const [];
  List<PaymentIntent> _didNotGo = const [];
  MoneyFigures _summary = MoneyFigures.of(const [], const MoneyLinks());

  /// The summary in the reporting currency, when it's in more than one; in
  /// one currency it shows as it is.
  MoneyReport? get _converted {
    final summary = _summary;
    final codes = {
      ...summary.received.keys,
      ...summary.spent.keys,
      ...summary.loanPayments.keys,
      ...summary.borrowed.keys,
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

  DateTime? get _from {
    if (widget.days case final days?) return days.from;
    if (!_usesCalendar) return _period.from(widget.now());
    return _selectedDay ?? _month;
  }

  DateTime? get _until {
    if (widget.days case final days?) return days.until;
    if (!_usesCalendar) return _period.until(widget.now());
    final day = _selectedDay;
    return day == null
        ? monthBounds(_month, start: MonthStart.first).until
        : DateTime(day.year, day.month, day.day + 1);
  }

  bool get _isThisMonth {
    final now = widget.now();
    return _month.year == now.year && _month.month == now.month;
  }

  bool get _hasFilters =>
      _accountFilter != (widget.accountId ?? _all) ||
      _status != _StatusFilter.all ||
      _period != AccountPeriod.allTime;

  bool get _showsFees => _typeFilter == 'Fees';

  List<ActivityItem> _fetch(int offset) {
    return widget.ledger.activities(
      accountId: _accountId,
      beneficiaryId: widget.beneficiaryId,
      categoryId: widget.categoryId,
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
        categoryId: widget.categoryId,
        // The whole month shown, even when one of its days is chosen.
        from:
            widget.days?.from ??
            (_usesCalendar ? _month : _summaryPeriod.from(now)),
        until:
            widget.days?.until ??
            (_usesCalendar
                ? monthBounds(_month, start: MonthStart.first).until
                : _summaryPeriod.until(now)),
      ),
      widget.ledger.moneyLinks(),
      accountId: _accountId,
    );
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

  void _moveMonth(int months) {
    _month = DateTime(_month.year, _month.month + months);
    _selectedDay = null;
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
      backgroundColor: RangaColors.surface,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) {
          final text = Theme.of(context).textTheme;
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(RangaSpacing.screen),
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
                  const SizedBox(height: RangaSpacing.screen),
                  RangaDropdownField<String>(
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
                  const SizedBox(height: RangaSpacing.screen),
                  Text('Status', style: text.labelLarge),
                  const SizedBox(height: RangaSpacing.base),
                  Wrap(
                    spacing: RangaSpacing.base,
                    runSpacing: RangaSpacing.base,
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
                    const SizedBox(height: RangaSpacing.screen),
                    Text('Period', style: text.labelLarge),
                    const SizedBox(height: RangaSpacing.base),
                    Wrap(
                      spacing: RangaSpacing.base,
                      runSpacing: RangaSpacing.base,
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
                  const SizedBox(height: RangaSpacing.screen),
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
    fixedSize: const Size.square(RangaSpacing.tapTarget),
    foregroundColor: RangaColors.text,
    side: BorderSide(color: RangaColors.border),
  );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = widget.now();
    final entries = _entries();
    return Scaffold(
      appBar: AppBar(
        titleSpacing: RangaSpacing.gutter,
        title: Text(widget.title, style: RangaText.screenTitle),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Close search' : 'Search',
            icon: Icon(_isSearching ? Icons.close : Icons.search, size: 20),
            style: _headerButton,
            onPressed: _toggleSearch,
          ),
          const SizedBox(width: RangaSpacing.base),
          IconButton(
            style: _headerButton,
            tooltip: 'Filters',
            icon: Badge(
              isLabelVisible: _hasFilters,
              backgroundColor: RangaColors.primaryFill,
              smallSize: 8,
              child: const Icon(Icons.tune, size: 20),
            ),
            onPressed: _openFilters,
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
            MediaQuery.paddingOf(context).bottom + RangaSpacing.base,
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
              const SizedBox(height: RangaSpacing.base),
            ],
            if (_usesCalendar) ...[
              MonthCalendar(
                month: _month,
                today: _today,
                selectedDay: _selectedDay,
                onPrevious: () => _moveMonth(-1),
                onNext: _isThisMonth ? null : () => _moveMonth(1),
                onDayTap: _tapDay,
              ),
              const SizedBox(height: RangaSpacing.base + 4),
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
                    const SizedBox(width: RangaSpacing.base),
                  ],
                ],
              ),
            ),
            const SizedBox(height: RangaSpacing.base + 4),
            _SummaryCard(
              periodLabel: _usesCalendar && !_isThisMonth
                  ? formatMonth(_month)
                  : _summaryPeriod.label,
              summary: _summary,
              fallbackCurrency: _accounts.firstOrNull?.currency ?? 'RWF',
              converted: _converted,
            ),
            if (entries.isEmpty)
              Padding(
                padding: const EdgeInsets.all(RangaSpacing.screen * 2),
                child: Text(
                  _usesCalendar
                      ? 'No transactions.'
                      : 'No transactions match these filters.',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(
                    color: RangaColors.secondaryText,
                  ),
                ),
              )
            else
              for (final day in ActivityDay.values)
                if (entries.any(
                  (entry) => ActivityDay.of(entry.occurredAt, now) == day,
                )) ...[
                  const SizedBox(height: RangaSpacing.screen + 4),
                  // The calendar already says which earlier day this is.
                  if (!(_usesCalendar &&
                      _selectedDay != null &&
                      day == ActivityDay.earlier))
                    Padding(
                      padding: const EdgeInsets.only(bottom: RangaSpacing.base),
                      child: Text(
                        day.label.toUpperCase(),
                        semanticsLabel: day.label,
                        style: RangaText.overline,
                      ),
                    ),
                  // Flat rows, each under a hairline.
                  for (final entry in entries)
                    if (ActivityDay.of(entry.occurredAt, now) == day) ...[
                      Divider(color: RangaColors.border),
                      entry.build(),
                    ],
                ],
            if (_hasMore) ...[
              const SizedBox(height: RangaSpacing.base),
              TextButton(onPressed: _loadMore, child: const Text('Load more')),
            ],
          ]),
        ),
      ),
    );
  }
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
        color: isSelected ? RangaColors.raised : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: isSelected ? RangaColors.primary : RangaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: RangaSpacing.tapTarget - 4,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: RangaText.chip.copyWith(
                    color: isSelected ? RangaColors.text : RangaColors.softText,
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

  /// [reported] as one amount when it could be converted, else [amounts]
  /// with each currency on its own line.
  String _figure(Map<String, int> amounts, ReportedMoney? reported) {
    if (reported?.total case final total?) {
      return formatMoney(total.minor, total.currency);
    }
    return _totals(amounts);
  }

  /// The currencies Spent and Received are in, or the fallback.
  List<String> get _currencies {
    final codes = {...summary.spent.keys, ...summary.received.keys}.toList()
      ..sort();
    return codes.isEmpty ? [fallbackCurrency] : codes;
  }

  String _totals(Map<String, int> amounts) {
    // Different currencies can't be added together, so each gets its own line.
    return [
      for (final code in _currencies) formatMoney(amounts[code] ?? 0, code),
    ].join('\n');
  }

  /// Loan payments and money borrowed, which aren't Spent or Received.
  String? get _loans {
    String? part(
      String label,
      Map<String, int> amounts,
      ReportedMoney? reported,
    ) {
      if (amounts.values.every((minor) => minor == 0)) return null;
      if (reported?.total case final total?) {
        return '$label ${formatMoney(total.minor, total.currency)}';
      }
      final shown = [
        for (final MapEntry(key: code, value: minor) in amounts.entries)
          if (minor != 0) formatMoney(minor, code),
      ];
      return shown.isEmpty ? null : '$label ${shown.join(' + ')}';
    }

    final parts = [
      ?part('Loan payments', summary.loanPayments, converted?.loanPayments),
      ?part('Borrowed', summary.borrowed, converted?.borrowed),
    ];
    return parts.isEmpty ? null : parts.join(' · ');
  }

  /// Such as `this month`, or `in October 2026`.
  String get _period => periodLabel == AccountPeriod.thisMonth.label
      ? periodLabel.toLowerCase()
      : 'in $periodLabel';

  @override
  Widget build(BuildContext context) {
    final out = _Total(
      label: 'Spent $_period',
      value: _figure(summary.spent, converted?.spent),
      color: RangaColors.text,
    );
    final incoming = _Total(
      label: 'Received $_period',
      value: _figure(summary.received, converted?.received),
      color: RangaColors.positive,
    );
    // Side by side can't hold a whole amount at large text, so stack them.
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Padding(
      padding: const EdgeInsets.only(top: RangaSpacing.screen),
      child: Column(
        children: [
          Divider(color: RangaColors.border),
          const SizedBox(height: 14),
          if (isStacked)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                out,
                const SizedBox(height: RangaSpacing.base),
                incoming,
              ],
            )
          else
            IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(child: out),
                  VerticalDivider(width: 33, color: RangaColors.border),
                  Expanded(child: incoming),
                ],
              ),
            ),
          if (_loans case final loans?) ...[
            const SizedBox(height: RangaSpacing.base),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(loans, style: RangaText.caption),
            ),
          ],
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
          child: Text(label, maxLines: 1, style: RangaText.caption),
        ),
        const SizedBox(height: 2),
        Text(value, style: RangaText.figure.copyWith(color: color)),
      ],
    );
  }
}
