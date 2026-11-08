import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../accounts/account_period.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/payment_rail.dart';
import '../payments/payment_status.dart';
import '../payments/payment_status_screen.dart';
import '../theme/ranga_theme.dart';
import '../widgets/detail_rows.dart';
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
    this.showsCalendar = false,
    this.title = 'Activities',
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
  String _typeFilter = _all;
  AccountPeriod _period = AccountPeriod.allTime;
  late DateTime _month = DateTime(widget.now().year, widget.now().month);
  DateTime? _selectedDay;
  List<ActivityItem> _items = const [];
  List<PaymentIntent> _waiting = const [];
  List<PaymentIntent> _didNotGo = const [];
  Map<String, MoneyFlow> _summary = const {};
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
    if (!_usesCalendar) return _period.from(widget.now());
    return _selectedDay ?? _month;
  }

  DateTime? get _until {
    if (!_usesCalendar) return _period.until(widget.now());
    final day = _selectedDay;
    return day == null
        ? DateTime(_month.year, _month.month + 1)
        : DateTime(day.year, day.month, day.day + 1);
  }

  bool get _isThisMonth {
    final now = widget.now();
    return _month.year == now.year && _month.month == now.month;
  }

  bool get _hasFilters =>
      _accountFilter != (widget.accountId ?? _all) ||
      _period != AccountPeriod.allTime;

  bool get _showsFees => _typeFilter == 'Fees';

  List<ActivityItem> _fetch(int offset) {
    return widget.ledger.activities(
      accountId: _accountId,
      beneficiaryId: widget.beneficiaryId,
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
    _items = _fetch(0);
    _hasMore = _items.length == _pageSize;
    _waiting = (widget.payments?.waiting() ?? const <PaymentIntent>[])
        .where(_paymentMatches)
        .toList();
    _didNotGo = (widget.payments?.didNotGo() ?? const <PaymentIntent>[])
        .where(_paymentMatches)
        .toList();
    _summary = summarizeActivity(
      widget.ledger.activities(
        accountId: _accountId,
        beneficiaryId: widget.beneficiaryId,
        // The whole month shown, even when one of its days is chosen.
        from: _usesCalendar ? _month : _summaryPeriod.from(now),
        until: _usesCalendar
            ? DateTime(_month.year, _month.month + 1)
            : _summaryPeriod.until(now),
      ),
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
            icon: Icons.hourglass_empty,
            title:
                payment.recipientName ??
                formatDestination(payment.destinationIdentifier),
            subtitle: formatActivityWhen(payment.createdAt, now),
            status: 'Waiting for your answer',
            isWarning: true,
            // With the fee, as it will be once it posts.
            amount:
                '- ${formatMoney(payment.amountMinor + (payment.knownFeeMinor ?? 0), payment.currency)}',
            isPositive: false,
            onTap: () => _push(
              PaymentStatusScreen(
                payments: widget.payments!,
                intentId: payment.id,
              ),
            ),
          ),
        ),
      for (final payment in _didNotGo)
        _Entry(
          payment.createdAt,
          () => ActivityTile(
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
              ),
            ),
          ),
        ),
      for (final item in _items)
        _Entry(
          item.occurredAt,
          () => ActivityTile(
            icon: _showsFees ? TransactionType.fee.icon : itemIcon(item),
            title: itemListTitle(item),
            subtitle: withConversion(
              formatActivityWhen(item.occurredAt, now),
              item,
            ),
            status: item.evidence.label,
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

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final now = widget.now();
    final entries = _entries();
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: _isSearching ? 'Close search' : 'Search',
            icon: Icon(_isSearching ? Icons.close : Icons.search),
            onPressed: _toggleSearch,
          ),
          IconButton(
            tooltip: 'Filters',
            icon: Badge(
              isLabelVisible: _hasFilters,
              backgroundColor: RangaColors.primaryFill,
              smallSize: 8,
              child: const Icon(Icons.tune),
            ),
            onPressed: _openFilters,
          ),
          const SizedBox(width: RangaSpacing.fine),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            RangaSpacing.screen,
            RangaSpacing.fine,
            RangaSpacing.screen,
            RangaSpacing.screen,
          ),
          children: [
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
                  const SizedBox(height: RangaSpacing.screen),
                  // The calendar already says which earlier day this is.
                  if (!(_usesCalendar &&
                      _selectedDay != null &&
                      day == ActivityDay.earlier))
                    Text(
                      day.label,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  for (final entry in entries)
                    if (ActivityDay.of(entry.occurredAt, now) == day)
                      Padding(
                        padding: const EdgeInsets.only(top: RangaSpacing.base),
                        child: Card(
                          clipBehavior: Clip.antiAlias,
                          child: entry.build(),
                        ),
                      ),
                ],
            if (_hasMore) ...[
              const SizedBox(height: RangaSpacing.base),
              TextButton(onPressed: _loadMore, child: const Text('Load more')),
            ],
          ],
        ),
      ),
    );
  }
}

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
        color: isSelected ? RangaColors.darkEvergreen : RangaColors.background,
        shape: StadiumBorder(
          side: BorderSide(
            color: isSelected ? RangaColors.darkEvergreen : RangaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: isSelected ? Colors.white : RangaColors.text,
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
  });

  final String periodLabel;
  final Map<String, MoneyFlow> summary;
  final String fallbackCurrency;

  String _totals(int Function(MoneyFlow flow) amount) {
    if (summary.isEmpty) return formatMoney(0, fallbackCurrency);
    // Different currencies can't be added together, so each gets its own line.
    return [
      for (final entry in summary.entries)
        formatMoney(amount(entry.value), entry.key),
    ].join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final out = _Total(
      icon: Icons.file_upload_outlined,
      label: 'Total out ($periodLabel)',
      value: _totals((flow) => flow.outMinor),
      color: RangaColors.text,
    );
    final incoming = _Total(
      icon: Icons.file_download_outlined,
      label: 'Total in ($periodLabel)',
      value: _totals((flow) => flow.inMinor),
      color: RangaColors.positive,
    );
    // Side by side can't hold a whole amount at large text, so stack them.
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.3;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: isStacked
            ? Column(
                children: [
                  out,
                  const SizedBox(height: RangaSpacing.base),
                  incoming,
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(child: out),
                    const VerticalDivider(width: RangaSpacing.screen),
                    Expanded(child: incoming),
                  ],
                ),
              ),
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        RowIcon(icon: icon),
        const SizedBox(width: RangaSpacing.base),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Shrinks a little so both totals' labels stay on one line.
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: text.bodySmall?.copyWith(
                    color: RangaColors.secondaryText,
                  ),
                ),
              ),
              Text(
                value,
                style: text.titleSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
