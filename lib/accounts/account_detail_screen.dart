import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import 'account_form_screen.dart';
import 'account_labels.dart';
import 'amount_row.dart';

/// One account: its balance, history, and management actions.
class AccountDetailScreen extends StatefulWidget {
  const AccountDetailScreen({
    super.key,
    required this.ledger,
    required this.accountId,
  });

  final Ledger ledger;
  final String accountId;

  @override
  State<AccountDetailScreen> createState() => _AccountDetailScreenState();
}

class _AccountDetailScreenState extends State<AccountDetailScreen> {
  /// Less side padding, so labels fit on one line at half the screen's width.
  static final ButtonStyle _sideBySideButton = OutlinedButton.styleFrom(
    padding: const EdgeInsets.symmetric(
      horizontal: RangaSpacing.base,
      vertical: RangaSpacing.base,
    ),
  );

  late TrackedAccount _account;
  List<AccountActivity> _activity = const [];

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

  Future<void> _adjust() async {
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
        content: Text(
          balance == 0
              ? 'It will move out of your active accounts. Its history stays, '
                    'and you can unarchive it at any time.'
              : _account.type.isLiability
              ? '${formatMoney(balance, _account.currency)} will no longer '
                    'show as money you owe, even though nothing has been '
                    'paid. Its history stays, and you can unarchive it at any '
                    'time.'
              : '${formatMoney(balance, _account.currency)} will leave your '
                    'total balance, even though no money has moved. Its history '
                    'stays, and you can unarchive it at any time.',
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
      return 'Payments through ${_account.fundingProvider} aren\'t available '
          'yet. For now, Ranga only tracks this account.';
    }
    return 'Tracking only. Ranga can\'t make payments from this account.';
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final account = _account;
    final archived = account.isArchived;
    return Scaffold(
      appBar: AppBar(
        title: Text(account.name),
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
          IconButton(
            tooltip: 'Edit account',
            icon: const Icon(Icons.edit_outlined),
            onPressed: _edit,
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            if (archived) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: RangaColors.warningSurface,
                  borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
                ),
                child: Text(
                  account.type.isLiability
                      ? 'Archived. This debt doesn\'t show under your '
                            'liabilities and can\'t take new transactions.'
                      : 'Archived. This account isn\'t counted in your total '
                            'balance and can\'t take new transactions.',
                  style: text.bodyMedium?.copyWith(
                    color: RangaColors.warningText,
                  ),
                ),
              ),
              const SizedBox(height: RangaSpacing.screen),
            ],
            Text(
              accountSubtitle(account),
              style: text.bodyMedium?.copyWith(
                color: RangaColors.secondaryText,
              ),
            ),
            const SizedBox(height: RangaSpacing.base),
            Text(
              formatMoney(account.balanceMinor, account.currency),
              style: text.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              account.type.isLiability
                  ? 'Tracked amount owed'
                  : 'Tracked balance',
              style: text.bodySmall?.copyWith(color: RangaColors.secondaryText),
            ),
            const SizedBox(height: RangaSpacing.screen),
            Text(_paymentNote, style: text.bodySmall),
            const SizedBox(height: RangaSpacing.screen),
            if (archived)
              OutlinedButton(
                onPressed: _unarchive,
                child: const Text('Unarchive account'),
              )
            else
              // Equal height, so they still match if large text wraps one.
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: _sideBySideButton,
                        onPressed: _adjust,
                        child: const Text(
                          'Adjust balance',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                    const SizedBox(width: RangaSpacing.base),
                    Expanded(
                      child: OutlinedButton(
                        style: _sideBySideButton,
                        onPressed: _archive,
                        child: const Text(
                          'Archive account',
                          textAlign: TextAlign.center,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: RangaSpacing.screen * 1.5),
            Text('History', style: text.titleMedium),
            const SizedBox(height: RangaSpacing.base),
            if (_activity.isEmpty)
              Text(
                'Nothing has been recorded on this account yet.',
                style: text.bodyMedium?.copyWith(
                  color: RangaColors.secondaryText,
                ),
              ),
            for (final item in _activity) ...[
              _ActivityRow(item: item, currency: account.currency),
              const Divider(),
            ],
          ],
        ),
      ),
    );
  }
}

class _ActivityRow extends StatelessWidget {
  const _ActivityRow({required this.item, required this.currency});

  final AccountActivity item;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final amount = item.amountMinor;
    final shown = '${amount > 0 ? '+' : ''}${formatMoney(amount, currency)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: AmountRow(
        details: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(item.description ?? item.type.label),
            Text(
              formatDate(item.occurredAt),
              style: text.bodySmall?.copyWith(color: RangaColors.secondaryText),
            ),
          ],
        ),
        amount: Text(
          shown,
          textAlign: TextAlign.end,
          style: TextStyle(
            color: amount > 0 ? RangaColors.positive : RangaColors.text,
            fontFeatures: const [FontFeature.tabularFigures()],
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
      title: const Text('Adjust balance'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${isLiability ? 'Enter what you actually owe.' : 'Enter what this account actually holds.'} '
              'Ranga records the difference as an adjustment, which doesn\'t '
              'count as income or spending.',
            ),
            const SizedBox(height: RangaSpacing.screen),
            TextFormField(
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
                  parseAmount(value ?? '', currency, allowNegative: true) ==
                      null
                  ? 'Enter a valid amount in $currency.'
                  : null,
            ),
          ],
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
