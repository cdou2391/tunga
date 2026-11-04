import 'package:flutter/material.dart';

import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import 'account_detail_screen.dart';
import 'account_form_screen.dart';
import 'account_labels.dart';
import 'amount_row.dart';

/// The directory of tracked accounts, with net worth.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key, required this.ledger});

  final Ledger ledger;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  List<TrackedAccount> _active = const [];
  List<TrackedAccount> _archived = const [];
  Map<String, int> _netWorth = const {};
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final all = widget.ledger.accounts(includeArchived: true);
    _active = [
      for (final account in all)
        if (!account.isArchived) account,
    ];
    _archived = [
      for (final account in all)
        if (account.isArchived) account,
    ];
    _netWorth = widget.ledger.netWorth();
    if (_archived.isEmpty) _showArchived = false;
  }

  void _reload() => setState(_load);

  Future<void> _addAccount() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AccountFormScreen(ledger: widget.ledger),
      ),
    );
    if (created == true && mounted) _reload();
  }

  Future<void> _open(TrackedAccount account) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            AccountDetailScreen(ledger: widget.ledger, accountId: account.id),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final isEmpty = _active.isEmpty && _archived.isEmpty;
    return Scaffold(
      appBar: AppBar(title: const Text('Accounts')),
      floatingActionButton: isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: _addAccount,
              icon: const Icon(Icons.add),
              label: const Text('Add account'),
            ),
      body: SafeArea(
        child: isEmpty
            ? _EmptyState(onAdd: _addAccount)
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.screen,
                  RangaSpacing.base,
                  RangaSpacing.screen,
                  96,
                ),
                children: [
                  _NetWorthCard(netWorth: _netWorth),
                  const SizedBox(height: RangaSpacing.screen),
                  if (_active.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(RangaSpacing.screen),
                      child: Text('All of your accounts are archived.'),
                    ),
                  for (final account in _active)
                    _AccountTile(account: account, onTap: () => _open(account)),
                  if (_archived.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.base),
                    TextButton.icon(
                      onPressed: () =>
                          setState(() => _showArchived = !_showArchived),
                      icon: Icon(
                        _showArchived ? Icons.expand_less : Icons.expand_more,
                      ),
                      label: Text(
                        _showArchived
                            ? 'Hide archived accounts'
                            : 'Show archived accounts (${_archived.length})',
                      ),
                    ),
                    if (_showArchived)
                      for (final account in _archived)
                        _AccountTile(
                          account: account,
                          onTap: () => _open(account),
                        ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.account_balance_wallet_outlined,
              size: 48,
              color: RangaColors.primary,
            ),
            const SizedBox(height: RangaSpacing.screen),
            Text(
              'Add your first account',
              style: text.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: RangaSpacing.base),
            Text(
              'Track a mobile wallet, bank account, cash, or savings. Your '
              'data stays on this phone.',
              style: text.bodyMedium?.copyWith(
                color: RangaColors.secondaryText,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: RangaSpacing.screen * 1.5),
            FilledButton(onPressed: onAdd, child: const Text('Add account')),
          ],
        ),
      ),
    );
  }
}

class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard({required this.netWorth});

  final Map<String, int> netWorth;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final amounts = netWorth.isEmpty ? const {'RWF': 0} : netWorth;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Net worth',
              style: text.labelLarge?.copyWith(
                color: RangaColors.secondaryText,
              ),
            ),
            const SizedBox(height: RangaSpacing.fine),
            for (final entry in amounts.entries)
              Text(
                formatMoney(entry.value, entry.key),
                style: text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            const SizedBox(height: RangaSpacing.fine),
            Text(
              'From your tracked balances',
              style: text.bodySmall?.copyWith(color: RangaColors.secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account, required this.onTap});

  final TrackedAccount account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final subtitle = accountSubtitle(account);
    final balance = formatMoney(account.balanceMinor, account.currency);
    return Padding(
      padding: const EdgeInsets.only(bottom: RangaSpacing.base),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          label:
              '${account.name}, $subtitle, tracked balance $balance'
              '${account.isArchived ? ', archived' : ''}',
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(RangaSpacing.screen),
              child: AmountRow(
                details: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: RangaColors.background,
                      foregroundColor: RangaColors.primary,
                      child: Icon(account.type.icon),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(account.name, style: text.titleMedium),
                          Text(
                            account.isArchived
                                ? '$subtitle · Archived'
                                : subtitle,
                            style: text.bodySmall?.copyWith(
                              color: RangaColors.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                amount: Text(
                  balance,
                  textAlign: TextAlign.end,
                  style: text.titleSmall?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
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
