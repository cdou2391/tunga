import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../theme/ranga_theme.dart';
import '../widgets/provider_logo.dart';
import '../transactions/activities_screen.dart';
import '../transactions/activity_labels.dart';
import '../transactions/activity_tile.dart';
import '../transactions/add_transaction_screen.dart';
import '../transactions/transaction_detail_screen.dart';
import '../transactions/transfer_screen.dart';
import 'account_form_screen.dart';
import 'account_labels.dart';
import 'account_period.dart';

/// One account: its balance, history, and management actions.
class AccountDetailScreen extends StatefulWidget {
  const AccountDetailScreen({
    super.key,
    required this.ledger,
    required this.accountId,
    this.now = DateTime.now,
    this.payments,
  });

  final Ledger ledger;
  final String accountId;

  /// Lets the account pay. Without it, there's no Pay button.
  final PaymentOrchestrator? payments;

  /// The current time. Tests can provide a fixed one.
  final DateTime Function() now;

  @override
  State<AccountDetailScreen> createState() => _AccountDetailScreenState();
}

class _AccountDetailScreenState extends State<AccountDetailScreen> {
  late TrackedAccount _account;
  List<AccountActivity> _activity = const [];
  AccountPeriod _period = AccountPeriod.thisMonth;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _account = widget.ledger.account(widget.accountId);
    _activity = widget.ledger.activityOf(widget.accountId);
  }

  void _reload() => setState(_load);

  void _showError(LedgerException error) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error.message)));
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            AccountFormScreen(ledger: widget.ledger, account: _account),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  Future<void> _reconcile() async {
    final actual = await showDialog<int>(
      context: context,
      builder: (_) => _AdjustBalanceDialog(account: _account),
    );
    if (actual == null || !mounted) return;
    final delta = actual - _account.balanceMinor;
    if (delta == 0) return;
    try {
      widget.ledger.recordAdjustment(
        accountId: _account.id,
        deltaMinor: delta,
        idempotencyKey: const Uuid().v7(),
      );
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  Future<void> _archive() async {
    final balance = _account.balanceMinor;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive this account?'),
        content: balance == 0
            ? null
            : Text(
                _account.type.isLiability
                    ? '${formatMoney(balance, _account.currency)} will no '
                          'longer show as owed.'
                    : '${formatMoney(balance, _account.currency)} will leave '
                          'your total balance.',
              ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Archive'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      widget.ledger.archiveAccount(_account.id);
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  void _unarchive() {
    try {
      widget.ledger.unarchiveAccount(_account.id);
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  void _toggleFavorite() {
    try {
      if (_account.isFavorite) {
        widget.ledger.clearFavorite(_account.id);
      } else {
        widget.ledger.setFavorite(_account.id);
      }
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  String get _paymentNote {
    if (_account.fundingProvider != null) {
      return 'Pays through ${_account.fundingProvider}';
    }
    return 'Tracking only';
  }

  /// Opens a screen, then refreshes in case it changed something.
  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final account = _account;
    final archived = account.isArchived;
    final flow = MoneyFlow.of(_activity, _period, widget.now());
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 64,
        leading: Center(
          child: BackButton(
            style: IconButton.styleFrom(
              backgroundColor: RangaColors.darkEvergreen,
              foregroundColor: Colors.white,
            ),
          ),
        ),
        titleSpacing: 0,
        title: Text(
          account.name,
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (!archived && !account.type.isLiability)
            IconButton(
              tooltip: account.isFavorite
                  ? 'Remove as favorite'
                  : 'Set as favorite',
              isSelected: account.isFavorite,
              icon: Icon(
                account.isFavorite ? Icons.star : Icons.star_border,
                color: account.isFavorite ? RangaColors.favoriteStar : null,
              ),
              onPressed: _toggleFavorite,
            ),
          if (!archived)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More actions',
              color: RangaColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
              ),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _archive,
                  child: const Text('Archive account'),
                ),
              ],
            ),
          const SizedBox(width: RangaSpacing.fine),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.all(context.sizes.screen),
          children: [
            if (archived) ...[
              Container(
                padding: EdgeInsets.all(context.sizes.tile),
                decoration: BoxDecoration(
                  color: RangaColors.warningSurface,
                  borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
                ),
                child: Text(
                  'Archived',
                  style: text.bodyMedium?.copyWith(
                    color: RangaColors.warningText,
                  ),
                ),
              ),
              SizedBox(height: context.sizes.gap),
            ],
            _BalanceCard(account: account),
            SizedBox(height: context.sizes.gap),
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
                      onSelected: (_) => setState(() => _period = period),
                    ),
                    const SizedBox(width: RangaSpacing.base),
                  ],
                ],
              ),
            ),
            SizedBox(height: context.sizes.gap),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: _FlowCard(
                      icon: Icons.file_download_outlined,
                      title: 'In',
                      amount: formatMoney(flow.inMinor, account.currency),
                    ),
                  ),
                  const SizedBox(width: RangaSpacing.base),
                  Expanded(
                    child: _FlowCard(
                      icon: Icons.file_upload_outlined,
                      title: 'Out',
                      amount: formatMoney(flow.outMinor, account.currency),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: RangaSpacing.base),
            _ActionTiles(
              tiles: [
                if (!archived) ...[
                  _ActionTile(
                    icon: Icons.add,
                    label: 'Add transaction',
                    onTap: () => _push(
                      AddTransactionScreen(
                        ledger: widget.ledger,
                        accountId: account.id,
                        now: widget.now,
                      ),
                    ),
                  ),
                  if (widget.payments != null)
                    _ActionTile(
                      icon: Icons.receipt_long_outlined,
                      label: 'Pay',
                      onTap: () => _push(
                        SendMoneyScreen(
                          ledger: widget.ledger,
                          payments: widget.payments!,
                          sourceAccountId: account.id,
                          isPaying: true,
                        ),
                      ),
                    ),
                  _ActionTile(
                    icon: Icons.send_outlined,
                    label: 'Transfer',
                    onTap: () => _push(
                      TransferScreen(
                        ledger: widget.ledger,
                        fromAccountId: account.id,
                        now: widget.now,
                      ),
                    ),
                  ),
                  _ActionTile(
                    icon: Icons.balance,
                    label: 'Reconcile',
                    onTap: _reconcile,
                  ),
                ],
                _ActionTile(
                  icon: Icons.edit_outlined,
                  label: 'Edit',
                  onTap: _edit,
                ),
              ],
            ),
            if (archived) ...[
              const SizedBox(height: RangaSpacing.base),
              OutlinedButton(
                onPressed: _unarchive,
                child: const Text('Unarchive account'),
              ),
            ],
            SizedBox(height: context.sizes.gap),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Recent activity',
                    style: text.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (_activity.isNotEmpty)
                  TextButton.icon(
                    iconAlignment: IconAlignment.end,
                    icon: const Icon(Icons.chevron_right),
                    label: const Text('See all'),
                    onPressed: () => _push(
                      ActivitiesScreen(
                        ledger: widget.ledger,
                        accountId: account.id,
                        now: widget.now,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: RangaSpacing.fine),
            if (_activity.isEmpty)
              Text(
                'Nothing has been recorded on this account yet.',
                style: text.bodyMedium?.copyWith(
                  color: RangaColors.secondaryText,
                ),
              )
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (index, item) in _activity.take(5).indexed) ...[
                      if (index > 0) const Divider(),
                      ActivityTile(
                        icon: item.type.icon,
                        title: activityTitle(
                          type: item.type,
                          description: item.description,
                          counterpartyName: item.counterpartyName,
                          counterpartyIdentifier: item.counterpartyIdentifier,
                          categoryName: item.categoryName,
                          transferTitle: item.otherAccountName == null
                              ? null
                              : item.amountMinor < 0
                              ? 'To ${item.otherAccountName}'
                              : 'From ${item.otherAccountName}',
                        ),
                        subtitle: formatDate(item.occurredAt),
                        amount: signedMoney(item.amountMinor, account.currency),
                        isPositive: item.amountMinor > 0,
                        onTap: () => _push(
                          TransactionDetailScreen(
                            ledger: widget.ledger,
                            transactionId: item.transactionId,
                            now: widget.now,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            SizedBox(height: context.sizes.gap),
            Text(
              _paymentNote,
              style: text.bodySmall?.copyWith(color: RangaColors.secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}

/// How big the provider's logo or the account's icon is on the balance card.

class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.account});

  final TrackedAccount account;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final muted = Colors.white.withValues(alpha: 0.8);
    return Container(
      padding: EdgeInsets.all(context.sizes.card),
      decoration: BoxDecoration(
        color: RangaColors.darkEvergreen,
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            if (logoAssetFor(account.institution) != null)
              ProviderLogo(
                provider: account.institution!,
                size: context.sizes.iconBox * 1.5,
              )
            else
              _IconTile(icon: account.type.icon),
            VerticalDivider(
              width: context.sizes.screen * 2,
              color: Colors.white.withValues(alpha: 0.3),
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    formatMoney(account.balanceMinor, account.currency),
                    style: text.headlineSmall?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  // A balance needs no label, but what's owed does.
                  if (account.type.isLiability)
                    Text(
                      'Amount owed',
                      style: text.bodySmall?.copyWith(color: muted),
                    ),
                  Text(
                    accountSubtitle(account),
                    style: text.bodyMedium?.copyWith(color: muted),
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

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: context.sizes.iconBox * 1.5,
      height: context.sizes.iconBox * 1.5,
      decoration: BoxDecoration(
        color: RangaColors.iconTint,
        borderRadius: BorderRadius.circular(RangaSpacing.smallRadius),
      ),
      child: Icon(icon, size: 28, color: RangaColors.primary),
    );
  }
}

class _FlowCard extends StatelessWidget {
  const _FlowCard({
    required this.icon,
    required this.title,
    required this.amount,
  });

  final IconData icon;
  final String title;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Card(
      child: Padding(
        padding: EdgeInsets.all(context.sizes.tile),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: RangaColors.primary),
            const SizedBox(width: RangaSpacing.base),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: text.bodySmall?.copyWith(
                      color: RangaColors.secondaryText,
                    ),
                  ),
                  const SizedBox(height: RangaSpacing.fine),
                  Text(
                    amount,
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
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

/// Action tiles in one row at equal sizes. At very large text a row would break
/// words, so they stack instead.
class _ActionTiles extends StatelessWidget {
  const _ActionTiles({required this.tiles});

  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    final scale = MediaQuery.textScalerOf(context).scale(1);
    if (scale > 1.5) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, tile) in tiles.indexed) ...[
            if (index > 0) const SizedBox(height: RangaSpacing.base),
            tile,
          ],
        ],
      );
    }
    // Room for an icon and two lines of label, in every tile.
    return SizedBox(
      height: context.sizes.tile * 2 + 28 + 36 * scale,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, tile) in tiles.indexed) ...[
            if (index > 0) const SizedBox(width: RangaSpacing.base),
            Expanded(child: tile),
          ],
        ],
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  static const double _labelWidth = 84;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final labelText = Text(
      label,
      textAlign: TextAlign.center,
      style: text.labelLarge?.copyWith(color: RangaColors.text),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: RangaSpacing.fine,
              vertical: context.sizes.tile,
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: RangaColors.primary),
                const SizedBox(height: RangaSpacing.fine),
                if (isStacked)
                  labelText
                else
                  // Wider than some tiles, so that every label shrinks alike.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: SizedBox(width: _labelWidth, child: labelText),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AdjustBalanceDialog extends StatefulWidget {
  const _AdjustBalanceDialog({required this.account});

  final TrackedAccount account;

  @override
  State<_AdjustBalanceDialog> createState() => _AdjustBalanceDialogState();
}

class _AdjustBalanceDialogState extends State<_AdjustBalanceDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller = TextEditingController(
    text: formatAmount(widget.account.balanceMinor, widget.account.currency),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    Navigator.of(context).pop(
      parseAmount(
        _controller.text,
        widget.account.currency,
        allowNegative: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.account.currency;
    final isLiability = widget.account.type.isLiability;
    return AlertDialog(
      title: const Text('Reconcile'),
      content: Form(
        key: _formKey,
        child: TextFormField(
          controller: _controller,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(
            signed: true,
            decimal: true,
          ),
          decoration: InputDecoration(
            labelText: isLiability ? 'Amount owed' : 'Actual balance',
            prefixText: '$currency ',
          ),
          validator: (value) =>
              parseAmount(value ?? '', currency, allowNegative: true) == null
              ? 'Enter a valid amount in $currency.'
              : null,
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _submit, child: const Text('Save')),
      ],
    );
  }
}
