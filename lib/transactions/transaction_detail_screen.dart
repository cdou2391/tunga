import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiary_types.dart';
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

  /// A row's value for an account, with its last digits when it has them.
  String _accountValue(String accountId, String accountName) {
    final digits = widget.ledger.account(accountId).maskedIdentifier;
    return digits == null ? accountName : '$accountName •• $digits';
  }

  /// The rows that say which accounts this touched.
  List<Widget> _accountRows(ActivityItem item) {
    final seen = <String>{};
    final lines = [
      for (final line in item.lines)
        if (seen.add(line.accountId)) line,
    ];
    if (_movesMoneyBetweenAccounts(item)) {
      final from = lines.firstWhere((line) => line.amountMinor < 0);
      final to = lines.firstWhere((line) => line.amountMinor > 0);
      return [
        _DetailRow(
          icon: Icons.north_east,
          label: 'From account',
          value: _accountValue(from.accountId, from.accountName),
        ),
        _DetailRow(
          icon: Icons.south_west,
          label: 'To account',
          value: _accountValue(to.accountId, to.accountName),
        ),
      ];
    }
    final label = switch (item.type) {
      TransactionType.expense ||
      TransactionType.payment ||
      TransactionType.fee => 'Paid from account',
      TransactionType.income => 'Received in account',
      _ => 'Account',
    };
    return [
      for (final line in lines)
        _DetailRow(
          icon: Icons.account_balance_wallet_outlined,
          label: label,
          value: _accountValue(line.accountId, line.accountName),
        ),
    ];
  }

  bool _movesMoneyBetweenAccounts(ActivityItem item) =>
      item.lines.any((line) => line.amountMinor < 0) &&
      item.lines.any((line) => line.amountMinor > 0);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final item = _item;
    final currency = _options.currency;
    final fee = item.lines
        .where((line) => line.isFee)
        .fold(0, (total, line) => total + line.amountMinor.abs());
    final principal = item.lines
        .where((line) => !line.isFee)
        .fold(0, (total, line) => total + line.amountMinor.abs());
    final description = item.description?.trim() ?? '';
    final title = itemTitle(item);
    final subtitle = _hasCategory && item.categoryName != null
        ? item.categoryName!
        : item.type.label;
    final menuActions = <(String, VoidCallback)>[
      if (_hasCategory) ('Change category', _changeCategory),
      if (_options.canRefund)
        ('Record a refund', () => _correct(isRefund: true)),
      if (_options.canReverse)
        ('Reverse transaction', () => _correct(isRefund: false)),
    ];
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
          '${item.type.label} details',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
        actions: [
          if (menuActions.isNotEmpty)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More actions',
              color: RangaColors.surface,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
              ),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                for (final (label, action) in menuActions)
                  PopupMenuItem(value: action, child: Text(label)),
              ],
            ),
          const SizedBox(width: RangaSpacing.fine),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            RangaSpacing.screen,
            RangaSpacing.base,
            RangaSpacing.screen,
            RangaSpacing.base,
          ),
          child: OutlinedButton.icon(
            onPressed: _editDetails,
            icon: const Icon(Icons.edit_outlined, color: RangaColors.primary),
            label: const Text('Edit'),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            CustomPaint(
              painter: const _ReceiptPainter(),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.screen,
                  RangaSpacing.screen * 1.5,
                  RangaSpacing.screen,
                  RangaSpacing.screen * 1.5,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    IntrinsicHeight(
                      child: Row(
                        children: [
                          _RowIcon(icon: item.type.icon, size: 56),
                          const VerticalDivider(
                            width: RangaSpacing.screen * 1.5,
                          ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  title,
                                  style: text.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(
                                  subtitle,
                                  style: text.bodyMedium?.copyWith(
                                    color: RangaColors.secondaryText,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: RangaSpacing.screen),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: RangaSpacing.base,
                      runSpacing: RangaSpacing.base,
                      children: [
                        Text(
                          itemAmount(item),
                          style: text.headlineSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: itemIsPositive(item)
                                ? RangaColors.positive
                                : null,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        _SourceChip(label: item.evidence.label),
                      ],
                    ),
                    const SizedBox(height: RangaSpacing.base),
                    const Divider(),
                    const SizedBox(height: RangaSpacing.fine),
                    _DetailRow(
                      icon: Icons.calendar_today_outlined,
                      label: 'Date and time',
                      value: formatDateTime(item.occurredAt),
                    ),
                    ..._accountRows(item),
                    if (item.counterpartyName != null)
                      _DetailRow(
                        icon: Icons.person_outline,
                        label: 'Paid to',
                        value: item.counterpartyName!,
                      ),
                    if (item.counterpartyIdentifier != null)
                      _DetailRow(
                        icon: Icons.tag,
                        label: 'Destination',
                        value: formatDestination(item.counterpartyIdentifier!),
                      ),
                    if (description.isNotEmpty && description != title)
                      _DetailRow(
                        icon: Icons.description_outlined,
                        label: 'Description',
                        value: description,
                      ),
                    if (item.reversedMinor > 0)
                      _DetailRow(
                        icon: Icons.undo,
                        label: 'Corrected',
                        value: formatMoney(item.reversedMinor, currency),
                      ),
                    if (fee > 0) ...[
                      const SizedBox(height: RangaSpacing.base),
                      _AmountLine('Amount', formatMoney(principal, currency)),
                      _AmountLine('Fee', formatMoney(fee, currency)),
                      const SizedBox(height: RangaSpacing.fine),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: RangaSpacing.base,
                        ),
                        decoration: BoxDecoration(
                          color: RangaColors.iconTint,
                          borderRadius: BorderRadius.circular(
                            RangaSpacing.base + 2,
                          ),
                        ),
                        child: _AmountLine(
                          'Total',
                          itemAmount(item),
                          isTotal: true,
                          padding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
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

/// A receipt's outline: rounded corners, with small notches along the top and
/// bottom edges.
class _ReceiptPainter extends CustomPainter {
  const _ReceiptPainter();

  static const double _corner = RangaSpacing.cardRadius;
  static const double _notchRadius = 4;
  static const double _notchSpacing = 18;

  Path _outline(Size size) {
    final path = Path()..moveTo(_corner, 0);
    final usable = size.width - _corner * 2;
    final count = (usable / _notchSpacing).floor();
    final step = count > 0 ? usable / count : usable;

    for (var i = 0; i < count; i++) {
      final center = _corner + step * (i + 0.5);
      path
        ..lineTo(center - _notchRadius, 0)
        ..arcToPoint(
          Offset(center + _notchRadius, 0),
          radius: const Radius.circular(_notchRadius),
          clockwise: false,
        );
    }
    path
      ..lineTo(size.width - _corner, 0)
      ..arcToPoint(
        Offset(size.width, _corner),
        radius: const Radius.circular(_corner),
      )
      ..lineTo(size.width, size.height - _corner)
      ..arcToPoint(
        Offset(size.width - _corner, size.height),
        radius: const Radius.circular(_corner),
      );
    for (var i = count - 1; i >= 0; i--) {
      final center = _corner + step * (i + 0.5);
      path
        ..lineTo(center + _notchRadius, size.height)
        ..arcToPoint(
          Offset(center - _notchRadius, size.height),
          radius: const Radius.circular(_notchRadius),
          clockwise: false,
        );
    }
    return path
      ..lineTo(_corner, size.height)
      ..arcToPoint(
        Offset(0, size.height - _corner),
        radius: const Radius.circular(_corner),
      )
      ..lineTo(0, _corner)
      ..arcToPoint(
        const Offset(_corner, 0),
        radius: const Radius.circular(_corner),
      )
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _outline(size);
    canvas
      ..drawPath(path, Paint()..color = RangaColors.surface)
      ..drawPath(
        path,
        Paint()
          ..color = RangaColors.border
          ..style = PaintingStyle.stroke,
      );
  }

  @override
  bool shouldRepaint(_ReceiptPainter oldDelegate) => false;
}

class _RowIcon extends StatelessWidget {
  const _RowIcon({required this.icon, this.size = 36});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: RangaColors.iconTint,
        borderRadius: BorderRadius.circular(RangaSpacing.base + 2),
      ),
      child: Icon(icon, color: RangaColors.primary, size: size * 0.55),
    );
  }
}

class _SourceChip extends StatelessWidget {
  const _SourceChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: RangaSpacing.fine,
      ),
      decoration: BoxDecoration(
        color: RangaColors.iconTint,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.check_circle_outline,
            size: 16,
            color: RangaColors.primary,
          ),
          const SizedBox(width: RangaSpacing.fine),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: RangaColors.primary),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final labelText = Text(
      label,
      style: text.bodyMedium?.copyWith(color: RangaColors.secondaryText),
    );
    final valueStyle = text.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    // Two columns can't hold a whole word at large text, so stack them.
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: RangaSpacing.fine + 2),
      child: isStacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _RowIcon(icon: icon),
                const SizedBox(height: RangaSpacing.fine),
                labelText,
                Text(value, style: valueStyle),
              ],
            )
          : Row(
              children: [
                _RowIcon(icon: icon),
                const SizedBox(width: 12),
                Expanded(child: labelText),
                const SizedBox(width: RangaSpacing.base),
                Expanded(
                  child: Text(
                    value,
                    textAlign: TextAlign.end,
                    style: valueStyle,
                  ),
                ),
              ],
            ),
    );
  }
}

class _AmountLine extends StatelessWidget {
  const _AmountLine(
    this.label,
    this.value, {
    this.isTotal = false,
    this.padding = const EdgeInsets.symmetric(
      horizontal: 12,
      vertical: RangaSpacing.fine,
    ),
  });

  final String label;
  final String value;
  final bool isTotal;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodyMedium?.copyWith(
      color: isTotal ? RangaColors.primary : RangaColors.secondaryText,
      fontWeight: isTotal ? FontWeight.w700 : null,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(child: Text(label, style: style)),
          const SizedBox(width: RangaSpacing.base),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, style: style),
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
