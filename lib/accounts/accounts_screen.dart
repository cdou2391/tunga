import 'package:flutter/material.dart';

import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/ranga_theme.dart';
import '../widgets/provider_logo.dart';
import 'account_detail_screen.dart';
import 'account_form_screen.dart';
import 'account_labels.dart';
import 'amount_row.dart';

/// The directory of tracked accounts, with the total balance.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key, required this.ledger, this.payments});

  final Ledger ledger;

  /// Lets an account's screen pay.
  final PaymentOrchestrator? payments;

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  List<TrackedAccount> _active = const [];
  List<TrackedAccount> _archived = const [];
  Map<String, int> _totals = const {};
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
    _totals = widget.ledger.totalBalance();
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
        builder: (_) => AccountDetailScreen(
          ledger: widget.ledger,
          accountId: account.id,
          payments: widget.payments,
        ),
      ),
    );
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final isEmpty = _active.isEmpty && _archived.isEmpty;
    final holdings = [
      for (final account in _active)
        if (account.kind != LedgerAccountKind.liability) account,
    ];
    // The favorite is featured. With no favorite, the first account is.
    final featured = holdings.isEmpty
        ? null
        : holdings.firstWhere(
            (account) => account.isFavorite,
            orElse: () => holdings.first,
          );
    final owed = [
      for (final account in _active)
        if (account.kind == LedgerAccountKind.liability) account,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Accounts',
          style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: isEmpty
            ? _EmptyState(onAdd: _addAccount)
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.screen,
                  RangaSpacing.base,
                  RangaSpacing.screen,
                  RangaSpacing.screen,
                ),
                children: [
                  _TotalBalanceCard(totals: _totals),
                  const SizedBox(height: RangaSpacing.screen),
                  // Wraps onto two lines rather than overflowing at large text.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Your accounts',
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _addAccount,
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.add),
                        label: const Text('Add account'),
                      ),
                    ],
                  ),
                  const SizedBox(height: RangaSpacing.fine),
                  if (_active.isEmpty)
                    const Padding(
                      padding: EdgeInsets.symmetric(
                        vertical: RangaSpacing.screen,
                      ),
                      child: Text('All of your accounts are archived.'),
                    )
                  else if (featured == null)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: RangaSpacing.base,
                      ),
                      child: Text(
                        'No accounts holding money yet.',
                        style: text.bodyMedium?.copyWith(
                          color: RangaColors.secondaryText,
                        ),
                      ),
                    )
                  else ...[
                    _FeaturedAccountCard(
                      account: featured,
                      layersBehind: (holdings.length - 1).clamp(0, 2),
                      onTap: () => _open(featured),
                    ),
                    for (final account in holdings)
                      if (account.id != featured.id)
                        _AccountTile(
                          account: account,
                          onTap: () => _open(account),
                        ),
                  ],
                  if (owed.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.base),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: RangaSpacing.base,
                      ),
                      child: Text(
                        'Liabilities',
                        style: text.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    for (final account in owed)
                      _AccountTile(
                        account: account,
                        onTap: () => _open(account),
                      ),
                  ],
                  if (_archived.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.fine),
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
            Icon(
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
            const SizedBox(height: RangaSpacing.screen),
            FilledButton(onPressed: onAdd, child: const Text('Add account')),
          ],
        ),
      ),
    );
  }
}

class _TotalBalanceCard extends StatelessWidget {
  const _TotalBalanceCard({required this.totals});

  final Map<String, int> totals;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final amounts = (totals.isEmpty ? const {'RWF': 0} : totals).entries
        .toList();
    final amountStyle = text.headlineMedium?.copyWith(
      color: Colors.white,
      height: 1.1,
      fontWeight: FontWeight.w700,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final currencyStyle = text.titleMedium?.copyWith(
      color: darkPalette.primary,
      fontWeight: FontWeight.w700,
      height: 1.25,
    );
    return Card(
      color: Color.alphaBlend(
        Colors.black.withValues(alpha: 0.35),
        RangaColors.darkEvergreen,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: RangaSpacing.screen + RangaSpacing.base,
          vertical: RangaSpacing.screen,
        ),
        child: SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Balances by currency',
                style: text.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.72),
                ),
              ),
              const SizedBox(height: RangaSpacing.base),
              LayoutBuilder(
                builder: (context, constraints) {
                  // Keep full-sized amounts. Use one column when two won't fit.
                  final columnSpace = constraints.maxWidth / 2 - 25;
                  bool fits(String value, TextStyle? style) {
                    final painter = TextPainter(
                      text: TextSpan(text: value, style: style),
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                    )..layout();
                    final result = painter.width <= columnSpace;
                    painter.dispose();
                    return result;
                  }

                  final twoColumns =
                      amounts.length > 1 &&
                      amounts.every(
                        (entry) =>
                            fits(
                              formatAmount(entry.value, entry.key),
                              amountStyle,
                            ) &&
                            fits(entry.key, currencyStyle),
                      );
                  return Wrap(
                    runSpacing: RangaSpacing.screen + RangaSpacing.base,
                    children: [
                      for (var i = 0; i < amounts.length; i++)
                        Container(
                          width: twoColumns
                              ? constraints.maxWidth / 2
                              : constraints.maxWidth,
                          padding: EdgeInsetsDirectional.only(
                            start: twoColumns && i.isOdd ? 24 : 0,
                            end: twoColumns && i.isEven ? 24 : 0,
                          ),
                          decoration: BoxDecoration(
                            border: twoColumns && i.isOdd
                                ? BorderDirectional(
                                    start: BorderSide(
                                      color: Colors.white.withValues(
                                        alpha: 0.15,
                                      ),
                                    ),
                                  )
                                : null,
                          ),
                          child: Semantics(
                            container: true,
                            label: formatMoney(
                              amounts[i].value,
                              amounts[i].key,
                            ),
                            excludeSemantics: true,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(amounts[i].key, style: currencyStyle),
                                const SizedBox(height: RangaSpacing.fine),
                                Text(
                                  formatAmount(
                                    amounts[i].value,
                                    amounts[i].key,
                                  ),
                                  style: amountStyle,
                                ),
                                const SizedBox(height: RangaSpacing.base),
                                Container(
                                  width: 36,
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: darkPalette.primary,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The featured account as a solid evergreen card. Layers behind it show that
/// there are more accounts.
class _FeaturedAccountCard extends StatelessWidget {
  const _FeaturedAccountCard({
    required this.account,
    required this.layersBehind,
    required this.onTap,
  });

  final TrackedAccount account;
  final int layersBehind;
  final VoidCallback onTap;

  static const double _layerOffset = 10;

  Widget _layer(Color color, double right, double left, double top) =>
      Positioned(
        top: top,
        bottom: 0,
        left: left,
        right: right,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final subtitle = accountSubtitle(account);
    final balance = formatMoney(account.balanceMinor, account.currency);
    final radius = BorderRadius.circular(RangaSpacing.cardRadius);
    return Padding(
      padding: const EdgeInsets.only(bottom: RangaSpacing.base),
      child: Stack(
        children: [
          if (layersBehind >= 2)
            _layer(RangaColors.stackBack, 0, _layerOffset * 4, _layerOffset),
          if (layersBehind >= 1)
            _layer(
              RangaColors.stackMiddle,
              layersBehind >= 2 ? _layerOffset : 0,
              _layerOffset * 3,
              _layerOffset / 2,
            ),
          Padding(
            padding: EdgeInsets.only(
              right: _layerOffset * layersBehind,
              bottom: layersBehind > 0 ? _layerOffset / 2 : 0,
            ),
            child: Material(
              color: RangaColors.darkEvergreen,
              borderRadius: radius,
              clipBehavior: Clip.antiAlias,
              child: Semantics(
                button: true,
                label:
                    '${account.name}${account.isFavorite ? ', favorite' : ''}, '
                    '$subtitle, balance $balance',
                excludeSemantics: true,
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const EdgeInsets.all(RangaSpacing.screen),
                    child: AmountRow(
                      details: Row(
                        children: [
                          AccountIcon(
                            account: account,
                            background: RangaColors.iconTint,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        account.name,
                                        style: text.titleMedium?.copyWith(
                                          color: Colors.white,
                                        ),
                                      ),
                                    ),
                                    if (account.isFavorite) ...[
                                      const SizedBox(width: RangaSpacing.fine),
                                      const Icon(
                                        Icons.star,
                                        size: 16,
                                        color: RangaColors.favoriteStar,
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  subtitle,
                                  style: text.bodySmall?.copyWith(
                                    color: Colors.white.withValues(alpha: 0.8),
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
                          color: Colors.white,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class AccountIcon extends StatelessWidget {
  const AccountIcon({
    super.key,
    required this.account,
    required this.background,
  });

  final TrackedAccount account;
  final Color background;

  @override
  Widget build(BuildContext context) {
    final institution = account.institution;
    if (logoAssetFor(institution) != null) {
      return ProviderLogo(provider: institution!);
    }
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(RangaSpacing.smallRadius),
      ),
      child: Icon(account.type.icon, color: RangaColors.primary),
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
              '${account.name}, $subtitle, '
              '${account.kind == LedgerAccountKind.liability ? 'amount owed' : 'balance'} '
              '$balance${account.isArchived ? ', archived' : ''}',
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: AmountRow(
                details: Row(
                  children: [
                    AccountIcon(
                      account: account,
                      background: RangaColors.iconTint,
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
                    fontWeight: FontWeight.w700,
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
