import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../widgets/form_helpers.dart';
import 'activity_labels.dart';
import 'activity_tile.dart';

/// One posted transaction: what it was, and how to correct it.
///
/// Amounts can't be edited. A correction is a new, linked transaction, so the
/// original always stays in the history.
class TransactionDetailScreen extends StatefulWidget {
  const TransactionDetailScreen({
    super.key,
    required this.ledger,
    required this.transactionId,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final String transactionId;

  /// The current time. Tests can provide a fixed one.
  final DateTime Function() now;

  @override
  State<TransactionDetailScreen> createState() =>
      _TransactionDetailScreenState();
}

class _TransactionDetailScreenState extends State<TransactionDetailScreen> {
  late ActivityItem _item;
  late CorrectionOptions _options;
  List<ActivityItem> _corrections = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _item = widget.ledger.activityItem(widget.transactionId);
    _options = widget.ledger.correctionOptions(widget.transactionId);
    _corrections = widget.ledger.correctionsOf(widget.transactionId);
  }

  void _reload() => setState(_load);

  void _showError(LedgerException error) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(error.message)));
  }

  bool get _hasCategory =>
      _item.type == TransactionType.income ||
      _item.type == TransactionType.expense ||
      _item.type == TransactionType.payment;

  Future<void> _editDetails() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditDetailsDialog(
        ledger: widget.ledger,
        item: _item,
        now: widget.now(),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  Future<void> _changeCategory() async {
    final kind = _item.type == TransactionType.income
        ? LedgerAccountKind.income
        : LedgerAccountKind.expense;
    final categories = widget.ledger.categories(kind);
    final chosen = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Change category'),
        children: [
          for (final category in categories)
            SimpleDialogOption(
              onPressed: () => Navigator.of(context).pop(category.id),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
              child: Text(category.name),
            ),
        ],
      ),
    );
    if (chosen == null || !mounted) return;
    try {
      widget.ledger.changeCategory(transactionId: _item.id, categoryId: chosen);
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  Future<void> _correct({required bool isRefund}) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _CorrectionDialog(
        ledger: widget.ledger,
        transactionId: _item.id,
        options: _options,
        isRefund: isRefund,
      ),
    );
    if (saved == true && mounted) _reload();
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
    final item = _item;
    final accounts = item.lines
        .map((line) => line.accountName)
        .toSet()
        .join(' to ');
    final fee = item.lines
        .where((line) => line.isFee)
        .fold(0, (total, line) => total + line.amountMinor.abs());
    final currency = _options.currency;
    return Scaffold(
      appBar: AppBar(title: Text(item.type.label)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            Text(
              itemTitle(item),
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: RangaSpacing.fine),
            Text(
              itemAmount(item),
              style: text.headlineMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: itemIsPositive(item) ? RangaColors.positive : null,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: RangaSpacing.screen),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: RangaSpacing.screen,
                  vertical: RangaSpacing.base,
                ),
                child: Column(
                  children: [
                    _DetailRow('Date', formatDate(item.occurredAt)),
                    _DetailRow(
                      item.type == TransactionType.transfer
                          ? 'Accounts'
                          : 'Account',
                      accounts,
                    ),
                    if (_hasCategory && item.categoryName != null)
                      _DetailRow('Category', item.categoryName!),
                    if (item.counterpartyName != null)
                      _DetailRow('Paid to', item.counterpartyName!),
                    if (fee > 0) _DetailRow('Fee', formatMoney(fee, currency)),
                    if (item.description?.trim().isNotEmpty ?? false)
                      _DetailRow('Description', item.description!),
                    _DetailRow('Source', item.evidence.label),
                    if (item.reversedMinor > 0)
                      _DetailRow(
                        'Corrected',
                        formatMoney(item.reversedMinor, currency),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: RangaSpacing.screen),
            OutlinedButton(
              onPressed: _editDetails,
              child: const Text('Edit details'),
            ),
            if (_hasCategory) ...[
              const SizedBox(height: RangaSpacing.base),
              OutlinedButton(
                onPressed: _changeCategory,
                child: const Text('Change category'),
              ),
            ],
            if (_options.canRefund) ...[
              const SizedBox(height: RangaSpacing.base),
              OutlinedButton(
                onPressed: () => _correct(isRefund: true),
                child: const Text('Record a refund'),
              ),
            ],
            if (_options.canReverse) ...[
              const SizedBox(height: RangaSpacing.base),
              OutlinedButton(
                onPressed: () => _correct(isRefund: false),
                child: const Text('Reverse transaction'),
              ),
            ],
            if (_corrections.isNotEmpty) ...[
              const SizedBox(height: RangaSpacing.screen),
              Text(
                'Corrections',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: RangaSpacing.base),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (final (index, correction) in _corrections.indexed) ...[
                      if (index > 0) const Divider(),
                      ActivityTile(
                        icon: correction.type.icon,
                        title: correction.type.label,
                        subtitle: formatDate(correction.occurredAt),
                        amount: itemAmount(correction),
                        isPositive: itemIsPositive(correction),
                        onTap: () => _open(correction),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: RangaSpacing.base),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: text.bodyMedium?.copyWith(
                color: RangaColors.secondaryText,
              ),
            ),
          ),
          const SizedBox(width: RangaSpacing.base),
          Expanded(
            flex: 3,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: text.bodyMedium,
            ),
          ),
        ],
      ),
    );
  }
}

class _EditDetailsDialog extends StatefulWidget {
  const _EditDetailsDialog({
    required this.ledger,
    required this.item,
    required this.now,
  });

  final Ledger ledger;
  final ActivityItem item;
  final DateTime now;

  @override
  State<_EditDetailsDialog> createState() => _EditDetailsDialogState();
}

class _EditDetailsDialogState extends State<_EditDetailsDialog> {
  late final TextEditingController _description = TextEditingController(
    text: widget.item.description,
  );
  late DateTime _date = widget.item.occurredAt.toLocal();

  @override
  void dispose() {
    _description.dispose();
    super.dispose();
  }

  void _save() {
    final original = widget.item.occurredAt.toLocal();
    final dateChanged =
        _date.year != original.year ||
        _date.month != original.month ||
        _date.day != original.day;
    try {
      widget.ledger.updateDetails(
        transactionId: widget.item.id,
        description: _description.text.trim(),
        occurredAt: dateChanged ? occurredAtOn(_date, original) : null,
      );
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Edit details'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _description,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Description'),
          ),
          const SizedBox(height: RangaSpacing.screen),
          DateField(
            label: 'Date',
            value: _date,
            now: widget.now,
            onChanged: (value) => setState(() => _date = value),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({
    required this.ledger,
    required this.transactionId,
    required this.options,
    required this.isRefund,
  });

  final Ledger ledger;
  final String transactionId;
  final CorrectionOptions options;
  final bool isRefund;

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  final _formKey = GlobalKey<FormState>();

  /// Created once for this dialog, so a double tap can't correct twice.
  final String _idempotencyKey = const Uuid().v7();

  late final TextEditingController _amount = TextEditingController(
    text: formatAmount(widget.options.remainingMinor, widget.options.currency),
  );

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final options = widget.options;
    final amount = options.allowsPartial
        ? parseAmount(_amount.text, options.currency)
        : null;
    try {
      if (widget.isRefund) {
        widget.ledger.refund(
          transactionId: widget.transactionId,
          amountMinor: amount,
          idempotencyKey: _idempotencyKey,
        );
      } else {
        widget.ledger.reverse(
          transactionId: widget.transactionId,
          amountMinor: amount,
          idempotencyKey: _idempotencyKey,
        );
      }
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final options = widget.options;
    final remaining = formatMoney(options.remainingMinor, options.currency);
    return AlertDialog(
      title: Text(widget.isRefund ? 'Record a refund' : 'Reverse transaction'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.isRefund
                  ? 'Record money you got back. The original transaction stays '
                        'in your history.'
                  : 'This adds a new transaction that cancels the amount. The '
                        'original stays in your history.',
            ),
            const SizedBox(height: RangaSpacing.screen),
            if (options.allowsPartial)
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount',
                  prefixText: '${options.currency} ',
                  helperText: 'Up to $remaining',
                ),
                validator: (value) {
                  final amount = parseAmount(value ?? '', options.currency);
                  if (amount == null || amount == 0) {
                    return 'Enter an amount above zero.';
                  }
                  return amount > options.remainingMinor
                      ? 'Enter no more than $remaining.'
                      : null;
                },
              )
            else
              const Text('The whole transaction will be reversed.'),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(
          onPressed: _save,
          child: Text(widget.isRefund ? 'Save refund' : 'Reverse'),
        ),
      ],
    );
  }
}
