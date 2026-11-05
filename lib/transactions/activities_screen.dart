import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../accounts/account_period.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../widgets/ranga_dropdown_field.dart';
import 'activity_labels.dart';
import 'activity_tile.dart';
import 'transaction_detail_screen.dart';

const String _all = 'all';

/// Which transactions the type filter can show.
const Map<String, Set<TransactionType>> _typeFilters = {
  'Income': {TransactionType.income},
  'Expenses': {TransactionType.expense},
  'Payments': {TransactionType.payment},
  'Transfers': {TransactionType.transfer},
  'Refunds and reversals': {TransactionType.refund, TransactionType.reversal},
  'Fees': {TransactionType.fee},
  'Balance changes': {
    TransactionType.openingBalance,
    TransactionType.adjustment,
  },
};

/// The searchable history of every posted transaction.
class ActivitiesScreen extends StatefulWidget {
  const ActivitiesScreen({
    super.key,
    required this.ledger,
    this.accountId,
    this.beneficiaryId,
    this.title = 'Activities',
    this.refreshCount = 0,
    this.now = DateTime.now,
  });

  final Ledger ledger;

  /// The account to start filtered to.
  final String? accountId;

  /// The beneficiary to show only payments to.
  final String? beneficiaryId;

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
  List<TrackedAccount> _accounts = const [];
  late String _accountFilter = widget.accountId ?? _all;
  String _typeFilter = _all;
  AccountPeriod _period = AccountPeriod.allTime;
  List<ActivityItem> _items = const [];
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

  List<ActivityItem> _fetch(int offset) {
    final now = widget.now();
    return widget.ledger.activities(
      accountId: _accountId,
      beneficiaryId: widget.beneficiaryId,
      types: _typeFilters[_typeFilter],
      from: _period.from(now),
      until: _period.until(now),
      search: _search.text,
      limit: _pageSize,
      offset: offset,
    );
  }

  void _load() {
    _accounts = widget.ledger.accounts(includeArchived: true);
    _items = _fetch(0);
    _hasMore = _items.length == _pageSize;
  }

  void _reload() => setState(_load);

  void _loadMore() {
    final more = _fetch(_items.length);
    setState(() {
      _items = [..._items, ...more];
      _hasMore = more.length == _pageSize;
    });
  }

  Future<void> _open(ActivityItem item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(
          ledger: widget.ledger,
          transactionId: item.id,
          now: widget.now,
        ),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const gap = SizedBox(height: RangaSpacing.base);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.title,
          style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                labelText: 'Search',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (_) => _reload(),
            ),
            gap,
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
              },
            ),
            gap,
            RangaDropdownField<String>(
              label: 'Type',
              value: _typeFilter,
              entries: {
                _all: 'All types',
                for (final type in _typeFilters.keys) type: type,
              },
              onSelected: (value) {
                _typeFilter = value ?? _all;
                _reload();
              },
            ),
            gap,
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final period in AccountPeriod.values) ...[
                    ChoiceChip(
                      label: Text(period.label),
                      showCheckmark: false,
                      selected: period == _period,
                      selectedColor: RangaColors.iconTint,
                      backgroundColor: RangaColors.background,
                      side: BorderSide(
                        color: period == _period
                            ? RangaColors.primary
                            : RangaColors.border,
                      ),
                      shape: const StadiumBorder(),
                      labelStyle: text.labelLarge?.copyWith(
                        color: period == _period
                            ? RangaColors.primary
                            : RangaColors.text,
                      ),
                      onSelected: (_) {
                        _period = period;
                        _reload();
                      },
                    ),
                    const SizedBox(width: RangaSpacing.base),
                  ],
                ],
              ),
            ),
            const SizedBox(height: RangaSpacing.screen),
            if (_items.isEmpty)
              Padding(
                padding: const EdgeInsets.all(RangaSpacing.screen),
                child: Text(
                  'No transactions match these filters.',
                  textAlign: TextAlign.center,
                  style: text.bodyMedium?.copyWith(
                    color: RangaColors.secondaryText,
                  ),
                ),
              )
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (index, item) in _items.indexed) ...[
                      if (index > 0) const Divider(),
                      ActivityTile(
                        icon: item.type.icon,
                        title: itemTitle(item),
                        subtitle: formatDate(item.occurredAt),
                        amount: itemAmount(item, accountId: _accountId),
                        isPositive: itemIsPositive(item, accountId: _accountId),
                        onTap: () => _open(item),
                      ),
                    ],
                  ],
                ),
              ),
            if (_hasMore) ...[
              gap,
              TextButton(onPressed: _loadMore, child: const Text('Load more')),
            ],
          ],
        ),
      ),
    );
  }
}
