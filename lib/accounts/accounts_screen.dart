import 'package:flutter/material.dart';

import '../widgets/motion.dart';
import '../ledger/currency.dart';
import '../fx/consolidated_total.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/account_finder.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/sms_history.dart';
import '../theme/ranga_theme.dart';
import '../widgets/provider_logo.dart';
import 'account_detail_screen.dart';
import 'account_form_screen.dart';
import 'account_labels.dart';
import 'accounts_found.dart';
import 'amount_row.dart';

/// The round outlined back button of the redesigned screens.
class RangaBackButton extends StatelessWidget {
  const RangaBackButton({super.key});

  @override
  Widget build(BuildContext context) => Center(
    child: BackButton(
      style: IconButton.styleFrom(
        fixedSize: const Size.square(RangaSpacing.tapTarget),
        foregroundColor: RangaColors.text,
        side: BorderSide(color: RangaColors.border),
      ),
    ),
  );
}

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

  /// Accounts the person's texts are about that Ranga doesn't track yet.
  List<FoundAccount> _found = const [];
  bool _hasLooked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasLooked) return;
    _hasLooked = true;
    _lookForAccounts();
  }

  Future<void> _lookForAccounts() async {
    final history = SmsHistoryScope.maybeOf(context);
    if (history == null) return;
    final found = await history.findAccounts();
    if (mounted) setState(() => _found = found);
  }

  Future<void> _reviewFound() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            AccountsFoundScreen(found: _found, ledger: widget.ledger),
      ),
    );
    if (added == true && mounted) {
      setState(() {
        _found = const [];
        _load();
      });
    }
  }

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
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Accounts', style: RangaText.screenTitle),
      ),
      body: SafeArea(
        child: isEmpty
            ? _EmptyState(
                onAdd: _addAccount,
                banner: _found.isEmpty
                    ? null
                    : AccountsFoundBanner(
                        found: _found,
                        onReview: _reviewFound,
                      ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.gutter,
                  RangaSpacing.base,
                  RangaSpacing.gutter,
                  RangaSpacing.screen,
                ),
                children: staggered([
                  if (_found.isNotEmpty) ...[
                    AccountsFoundBanner(found: _found, onReview: _reviewFound),
                    const SizedBox(height: RangaSpacing.base + 4),
                  ],
                  _TotalBalanceCard(
                    totals: _totals,
                    combined: combinedTotal(
                      _totals,
                      widget.ledger.reportingCurrency,
                      widget.ledger.rates,
                    ),
                  ),
                  const SizedBox(height: RangaSpacing.base + 4),
                  // Wraps onto two lines rather than overflowing at large text.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(
                          'Your accounts',
                          style: RangaText.sectionTitle,
                        ),
                      ),
                      TextButton.icon(
                        onPressed: _addAccount,
                        style: TextButton.styleFrom(
                          foregroundColor: RangaColors.primary,
                          textStyle: RangaText.body,
                          minimumSize: const Size(0, RangaSpacing.tapTarget),
                          padding: const EdgeInsets.only(
                            left: RangaSpacing.base,
                          ),
                        ),
                        icon: const Icon(Icons.add, size: 20),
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
                      onTap: () => _open(featured),
                    ),
                    for (final account in holdings)
                      if (account.id != featured.id)
                        _AccountTile(
                          account: account,
                          onTap: () => _open(account),
                        ),
                    Divider(color: RangaColors.border),
                  ],
                  if (owed.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.base),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: RangaSpacing.base,
                      ),
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Liabilities',
                          style: RangaText.sectionTitle,
                        ),
                      ),
                    ),
                    for (final account in owed)
                      _AccountTile(
                        account: account,
                        onTap: () => _open(account),
                      ),
                    Divider(color: RangaColors.border),
                  ],
                  if (_archived.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.fine),
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: RangaColors.secondaryText,
                        textStyle: RangaText.body,
                      ),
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
                ]),
              ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd, this.banner});

  final VoidCallback onAdd;

  /// Accounts found in texts, above the rest.
  final Widget? banner;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (banner case final banner?) ...[
              banner,
              const SizedBox(height: RangaSpacing.screen * 2),
            ],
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

/// What's held in each currency, on the ground: an overline, then each
/// currency's figure beside its accent prefix, split by a vertical hairline.
class _TotalBalanceCard extends StatelessWidget {
  const _TotalBalanceCard({required this.totals, this.combined});

  final Map<String, int> totals;

  /// The balances as one figure, when they're in more than one currency.
  final ConsolidatedTotal? combined;

  @override
  Widget build(BuildContext context) {
    if (combined case final total?) {
      final money = formatMoney(total.total.minor, total.total.currency);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'TOTAL BALANCE',
            semanticsLabel: 'Total balance',
            style: RangaText.overline,
          ),
          const SizedBox(height: RangaSpacing.base),
          Semantics(
            container: true,
            label: money,
            excludeSemantics: true,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 6, right: 6),
                    child: Text(
                      total.total.currency,
                      style: RangaText.currencyPrefix,
                    ),
                  ),
                  CountUp(
                    value: total.total.minor,
                    format: (shown) => Text(
                      formatAmount(shown, total.total.currency),
                      style: RangaText.hero.copyWith(fontSize: 40),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: RangaSpacing.fine),
          Text(
            '${[for (final MapEntry(:key, :value) in totals.entries) formatMoney(value, key)].join(' · ')}, at today\'s rates',
            style: RangaText.bodySmall.copyWith(
              color: RangaColors.secondaryText,
            ),
          ),
          const SizedBox(height: RangaSpacing.screen),
          Divider(color: RangaColors.border),
        ],
      );
    }
    final amounts = (totals.isEmpty ? const {'RWF': 0} : totals).entries
        .toList();
    final amountStyle = RangaText.hero.copyWith(fontSize: 40);
    final currencyStyle = RangaText.currencyPrefix;
    Widget figure(MapEntry<String, int> entry) => Semantics(
      container: true,
      label: formatMoney(entry.value, entry.key),
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 6, right: 6),
              child: Text(entry.key, style: currencyStyle),
            ),
            Text(formatAmount(entry.value, entry.key), style: amountStyle),
          ],
        ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'BALANCES BY CURRENCY',
          semanticsLabel: 'Balances by currency',
          style: RangaText.overline,
        ),
        const SizedBox(height: RangaSpacing.base),
        LayoutBuilder(
          builder: (context, constraints) {
            // Keep full-sized amounts. Use one column when two won't fit.
            final columnSpace = constraints.maxWidth / 2 - 50;
            bool fits(String value) {
              final painter = TextPainter(
                text: TextSpan(text: value, style: amountStyle),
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
                  (entry) => fits(formatAmount(entry.value, entry.key)),
                );
            return Wrap(
              runSpacing: RangaSpacing.base,
              children: [
                for (var i = 0; i < amounts.length; i++)
                  Container(
                    width: twoColumns
                        ? constraints.maxWidth / 2
                        : constraints.maxWidth,
                    padding: EdgeInsetsDirectional.only(
                      start: twoColumns && i.isOdd ? 20 : 0,
                      end: twoColumns && i.isEven ? 20 : 0,
                    ),
                    decoration: BoxDecoration(
                      border: twoColumns && i.isOdd
                          ? BorderDirectional(
                              start: BorderSide(color: RangaColors.border),
                            )
                          : null,
                    ),
                    child: figure(amounts[i]),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: RangaSpacing.screen),
        Divider(color: RangaColors.border),
      ],
    );
  }
}

/// The featured account, raised on a card above the flat rows.
class _FeaturedAccountCard extends StatelessWidget {
  const _FeaturedAccountCard({required this.account, required this.onTap});

  final TrackedAccount account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: RangaSpacing.fine),
      child: Material(
        color: RangaColors.card,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
          side: BorderSide(color: RangaColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: _AccountRowContent(
          account: account,
          onTap: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        ),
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

/// An account as a flat row under a hairline.
class _AccountTile extends StatelessWidget {
  const _AccountTile({required this.account, required this.onTap});

  final TrackedAccount account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Divider(color: RangaColors.border),
      _AccountRowContent(
        account: account,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      ),
    ],
  );
}

/// An account's icon, name, details and balance.
class _AccountRowContent extends StatelessWidget {
  const _AccountRowContent({
    required this.account,
    required this.onTap,
    required this.padding,
  });

  final TrackedAccount account;
  final VoidCallback onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final subtitle = accountSubtitle(account);
    final balance = formatMoney(account.balanceMinor, account.currency);
    return Semantics(
      button: true,
      label:
          '${account.name}${account.isFavorite ? ', favorite' : ''}, '
          '$subtitle, '
          '${account.kind == LedgerAccountKind.liability ? 'amount owed' : 'balance'} '
          '$balance${account.isArchived ? ', archived' : ''}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: AmountRow(
            details: Row(
              children: [
                AccountIcon(account: account, background: RangaColors.iconTint),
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
                              style: RangaText.body.copyWith(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (account.isFavorite) ...[
                            const SizedBox(width: 6),
                            Icon(
                              Icons.star,
                              size: 16,
                              color: RangaColors.primary,
                            ),
                          ],
                        ],
                      ),
                      Text(
                        account.isArchived ? '$subtitle · Archived' : subtitle,
                        style: RangaText.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            amount: Text(
              balance,
              textAlign: TextAlign.end,
              style: RangaText.figure.copyWith(fontSize: 16),
            ),
          ),
        ),
      ),
    );
  }
}
