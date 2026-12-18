import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../theme/tunga_theme.dart';
import '../widgets/provider_logo.dart';
import '../transactions/activities_screen.dart';
import '../transactions/activity_labels.dart';
import '../transactions/activity_tile.dart';
import '../transactions/add_transaction_screen.dart';
import '../transactions/transaction_detail_screen.dart';
import '../transactions/transfer_screen.dart';
import 'account_form_screen.dart';
import 'account_labels.dart';
import 'account_open_route.dart';
import 'account_period.dart';
import 'accounts_screen.dart' show TungaBackButton;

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

  /// How many goals have money reserved here, if any. Its amount isn't said,
  /// as amounts may be hidden. Archiving works without it.
  int? _reservedForGoals() {
    try {
      final reserved = widget.ledger.goals.reservedIn(_account.id);
      return reserved.goals == 0 ? null : reserved.goals;
    } on Exception {
      return null;
    }
  }

  Future<void> _archive() async {
    final balance = _account.balanceMinor;
    final reserved = _reservedForGoals();
    final lines = [
      if (balance != 0)
        _account.type.isLiability
            ? '${formatMoney(balance, _account.currency)} will no '
                  'longer show as owed.'
            : '${formatMoney(balance, _account.currency)} will leave '
                  'your total balance.',
      if (reserved != null)
        'Money reserved for '
            '${reserved == 1 ? '1 goal' : '$reserved goals'} will no longer be '
            'backed.',
    ];
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Archive this account?'),
        content: lines.isEmpty ? null : Text(lines.join('\n')),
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
    final pays = _account.fundingProvider == null
        ? 'Tracking only'
        : 'Pays through ${_account.fundingProvider}';
    return _account.countsInNetWorth ? pays : '$pays · Not in net worth';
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
    // Everything below the header comes in as one group.
    List<Widget> rises(List<Widget> children) => [
      AccountContentRise(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children,
        ),
      ),
    ];
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(account.name, style: TungaText.screenTitle),
        actions: [
          if (!archived && !account.type.isLiability)
            IconButton(
              tooltip: account.isFavorite
                  ? 'Remove as favorite'
                  : 'Set as favorite',
              isSelected: account.isFavorite,
              icon: Icon(
                account.isFavorite ? Icons.star : Icons.star_border,
                color: account.isFavorite ? TungaColors.primary : null,
              ),
              onPressed: _toggleFavorite,
            ),
          if (!archived)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More actions',
              color: TungaColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
              ),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _archive,
                  child: const Text('Archive account'),
                ),
              ],
            ),
          const SizedBox(width: TungaSpacing.base),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.base,
            TungaSpacing.gutter,
            TungaSpacing.screen,
          ),
          children: [
            if (archived) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: TungaColors.warningSurface,
                  borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
                ),
                child: Text(
                  'Archived',
                  style: text.bodyMedium?.copyWith(
                    color: TungaColors.warningText,
                  ),
                ),
              ),
              const SizedBox(height: TungaSpacing.screen),
            ],
            _BalanceCard(account: account),
            const SizedBox(height: TungaSpacing.screen),
            ...rises([
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final period in AccountPeriod.values) ...[
                      ChoiceChip(
                        label: Text(period.label),
                        showCheckmark: false,
                        selected: period == _period,
                        selectedColor: TungaColors.raised,
                        backgroundColor: Colors.transparent,
                        side: BorderSide(
                          color: period == _period
                              ? TungaColors.primary
                              : TungaColors.border,
                        ),
                        shape: const StadiumBorder(),
                        labelStyle: TungaText.chip.copyWith(
                          color: period == _period
                              ? TungaColors.text
                              : TungaColors.softText,
                        ),
                        onSelected: (_) => setState(() => _period = period),
                      ),
                      const SizedBox(width: TungaSpacing.base),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: TungaSpacing.screen),
              Divider(color: TungaColors.border),
              const SizedBox(height: 14),
              IntrinsicHeight(
                child: Row(
                  children: [
                    Expanded(
                      child: _FlowCard(
                        title: 'In',
                        amount: formatMoney(flow.inMinor, account.currency),
                        color: TungaColors.positive,
                      ),
                    ),
                    VerticalDivider(width: 33, color: TungaColors.border),
                    Expanded(
                      child: _FlowCard(
                        title: 'Out',
                        amount: formatMoney(flow.outMinor, account.currency),
                        color: TungaColors.text,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Divider(color: TungaColors.border),
              const SizedBox(height: TungaSpacing.screen),
              _ActionTiles(
                tiles: [
                  if (!archived) ...[
                    _ActionTile(
                      icon: Icons.add_circle_outline,
                      label: 'Record',
                      semanticLabel: 'Record a transaction',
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
                      icon: Icons.swap_horiz,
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
                const SizedBox(height: TungaSpacing.base),
                OutlinedButton(
                  onPressed: _unarchive,
                  child: const Text('Unarchive account'),
                ),
              ],
              const SizedBox(height: TungaSpacing.screen),
              Row(
                children: [
                  Expanded(
                    child: Semantics(
                      header: true,
                      child: Text(
                        'Recent activity',
                        style: TungaText.sectionTitle,
                      ),
                    ),
                  ),
                  if (_activity.isNotEmpty)
                    TextButton.icon(
                      iconAlignment: IconAlignment.end,
                      style: TextButton.styleFrom(
                        foregroundColor: TungaColors.secondaryText,
                        textStyle: TungaText.bodySmall,
                      ),
                      icon: const Icon(Icons.chevron_right, size: 20),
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
              const SizedBox(height: TungaSpacing.fine),
              if (_activity.isEmpty)
                Text(
                  'Nothing has been recorded on this account yet.',
                  style: text.bodyMedium?.copyWith(
                    color: TungaColors.secondaryText,
                  ),
                )
              else
                Column(
                  children: [
                    for (final item in _activity.take(5)) ...[
                      Divider(color: TungaColors.border),
                      ActivityTile(
                        padding: const EdgeInsets.symmetric(vertical: 12),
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
                    Divider(color: TungaColors.border),
                  ],
                ),
              const SizedBox(height: TungaSpacing.screen),
              Text(_paymentNote, style: TungaText.caption),
            ]),
          ],
        ),
      ),
    );
  }
}

/// How big the provider's logo or the account's icon is above the balance.
const double _logoSize = 32;

/// The balance on the ground: the account's logo and details, then the
/// figure beside its accent currency.
class _BalanceCard extends StatelessWidget {
  const _BalanceCard({required this.account});

  final TrackedAccount account;

  @override
  Widget build(BuildContext context) {
    final balance = formatMoney(account.balanceMinor, account.currency);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (logoAssetFor(account.institution) != null)
              ProviderLogo(provider: account.institution!, size: _logoSize)
            else
              _IconTile(icon: account.type.icon),
            const SizedBox(width: 12),
            Expanded(
              // The badge drops below the details when they don't fit beside it.
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(accountSubtitle(account), style: TungaText.bodySmall),
                  _TypeBadge(type: account.type),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: TungaSpacing.base + 4),
        // A balance needs no label, but what's owed does.
        if (account.type.isLiability)
          Text(
            'AMOUNT OWED',
            semanticsLabel: 'Amount owed',
            style: TungaText.overline,
          ),
        Semantics(
          label: balance,
          excludeSemantics: true,
          // Where a balance shown before opening flies to.
          child: accountBalanceTarget(
            accountId: account.id,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 8, right: 6),
                    child: Text(
                      account.currency,
                      style: TungaText.currencyPrefix,
                    ),
                  ),
                  Text(
                    formatAmount(account.balanceMinor, account.currency),
                    style: TungaText.hero,
                  ),
                ],
              ),
            ),
          ),
        ),
        if (account.availableCreditMinor != null) ...[
          const SizedBox(height: TungaSpacing.base + 4),
          _CreditLimit(account: account),
        ],
      ],
    );
  }
}

/// The kind of account, such as Savings, beside its details.
class _TypeBadge extends StatelessWidget {
  const _TypeBadge({required this.type});

  final TrackedAccountType type;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Account type: ${type.label}',
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: TungaColors.raised,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: TungaColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(type.icon, size: 14, color: TungaColors.softText),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                type.shortLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TungaText.chip.copyWith(color: TungaColors.softText),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How much of a credit card's limit is used, and what's left to spend.
class _CreditLimit extends StatelessWidget {
  const _CreditLimit({required this.account});

  final TrackedAccount account;

  @override
  Widget build(BuildContext context) {
    final limit = account.creditLimitMinor!;
    final available = account.availableCreditMinor!;
    final over = available < 0;
    final used = (account.balanceMinor / limit).clamp(0.0, 1.0);
    final left = over
        ? 'Over limit by ${formatMoney(-available, account.currency)}'
        : '${formatMoney(available, account.currency)} available';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: used,
            minHeight: 6,
            backgroundColor: TungaColors.raised,
            color: over ? TungaColors.warningText : TungaColors.primary,
          ),
        ),
        const SizedBox(height: TungaSpacing.base),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: TungaSpacing.base,
          children: [
            Text(
              left,
              style: TungaText.body.copyWith(
                color: over ? TungaColors.warningText : TungaColors.text,
              ),
            ),
            Text(
              'of ${formatMoney(limit, account.currency)}',
              style: TungaText.bodySmall,
            ),
          ],
        ),
      ],
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: _logoSize,
      height: _logoSize,
      decoration: BoxDecoration(
        color: TungaColors.iconTint,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 18, color: TungaColors.primary),
    );
  }
}

/// Money in or out over the chosen period, as one labelled figure.
class _FlowCard extends StatelessWidget {
  const _FlowCard({
    required this.title,
    required this.amount,
    required this.color,
  });

  final String title;
  final String amount;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TungaText.caption),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(amount, style: TungaText.figure.copyWith(color: color)),
        ),
      ],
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
            if (index > 0) const SizedBox(height: TungaSpacing.base),
            tile,
          ],
        ],
      );
    }
    // Room for the tile and a line of label.
    return SizedBox(
      height: 60 + 26 * scale,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, tile) in tiles.indexed) ...[
            if (index > 0) const SizedBox(width: TungaSpacing.base),
            Expanded(child: tile),
          ],
        ],
      ),
    );
  }
}

/// One of the account's actions: an accent icon in a rounded tile, with its
/// label below.
class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.icon,
    required this.label,
    required this.onTap,
    this.semanticLabel,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final radius = BorderRadius.circular(TungaSpacing.cardRadius);
    final tile = Container(
      width: 52,
      height: 52,
      decoration: BoxDecoration(
        color: TungaColors.iconTint,
        border: Border.all(color: TungaColors.border),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 22, color: TungaColors.primary),
    );
    final labelText = Text(
      label,
      textAlign: TextAlign.center,
      maxLines: isStacked ? null : 1,
      style: TungaText.caption.copyWith(color: TungaColors.softText),
    );
    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: isStacked
            ? Row(
                children: [
                  tile,
                  const SizedBox(width: 12),
                  Expanded(child: labelText),
                ],
              )
            : Column(
                children: [
                  tile,
                  const SizedBox(height: TungaSpacing.base),
                  Flexible(
                    child: FittedBox(fit: BoxFit.scaleDown, child: labelText),
                  ),
                ],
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
