import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_icons.dart';
import '../fx/exchange_rate.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../widgets/detail_rows.dart';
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
              child: Row(
                children: [
                  Icon(
                    categoryIcon(category.id, iconKey: category.iconKey),
                    color: RangaColors.primary,
                  ),
                  const SizedBox(width: 12),
                  Flexible(child: Text(category.name)),
                ],
              ),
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
        _ReceiptDetailRow(
          icon: Icons.north_east,
          label: 'From account',
          value: _accountValue(from.accountId, from.accountName),
        ),
        _ReceiptDetailRow(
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
        _ReceiptDetailRow(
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
            icon: Icon(Icons.edit_outlined, color: RangaColors.primary),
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
              painter: _ReceiptPainter(
                surface: RangaColors.surface,
                border: RangaColors.border,
              ),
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
                    _ReceiptHeader(
                      item: item,
                      title: title,
                      subtitle: subtitle,
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: RangaColors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(100),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.check_circle_outline,
                              size: 18,
                              color: RangaColors.primary,
                            ),
                            const SizedBox(width: RangaSpacing.base),
                            Flexible(
                              child: Text(
                                item.evidence.label,
                                style: text.bodyMedium?.copyWith(
                                  color: RangaColors.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: RangaSpacing.screen,
                      ),
                      child: SizedBox(
                        height: 1,
                        width: double.infinity,
                        child: CustomPaint(
                          painter: _ReceiptDividerPainter(RangaColors.border),
                        ),
                      ),
                    ),
                    _ReceiptDetailRow(
                      icon: Icons.calendar_today_outlined,
                      label: 'Date and time',
                      value: formatDateTime(item.occurredAt),
                    ),
                    ..._accountRows(item),
                    // What it was in each currency, and the rate it was at.
                    if (item.conversion case final conversion?) ...[
                      _ReceiptDetailRow(
                        icon: Icons.currency_exchange,
                        label: 'Converted',
                        value:
                            '${conversion.original.format()} → '
                            '${conversion.settled.format()}',
                      ),
                      _ReceiptDetailRow(
                        icon: Icons.percent,
                        label: switch (conversion.kind) {
                          RateKind.manual => 'Rate, as typed',
                          RateKind.reference => 'Reference rate',
                          RateKind.actual => 'Rate',
                        },
                        value: conversion.rate.describe(),
                      ),
                    ],
                    if (item.counterpartyName != null)
                      _ReceiptDetailRow(
                        icon: Icons.person_outline,
                        label: 'Paid to',
                        value: item.counterpartyName!,
                      ),
                    if (item.counterpartyIdentifier != null)
                      _ReceiptDetailRow(
                        icon: Icons.tag,
                        label: 'Destination',
                        value: formatDestination(item.counterpartyIdentifier!),
                      ),
                    if (description.isNotEmpty && description != title)
                      _ReceiptDetailRow(
                        icon: Icons.description_outlined,
                        label: 'Description',
                        value: description,
                      ),
                    _ReceiptDetailRow(
                      icon: Icons.confirmation_number_outlined,
                      label: 'ranga reference',
                      value: item.reference,
                    ),
                    if (item.providerReference != null)
                      _ReceiptDetailRow(
                        icon: Icons.verified_outlined,
                        label: 'Provider reference',
                        value: item.providerReference!,
                      ),
                    if (item.reversedMinor > 0)
                      _ReceiptDetailRow(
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
                            RangaSpacing.smallRadius,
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

/// Keeps the amount beside the recipient when both fit, and below them when
/// larger text or a longer amount needs the full width.
class _ReceiptHeader extends StatelessWidget {
  const _ReceiptHeader({
    required this.item,
    required this.title,
    required this.subtitle,
  });

  final ActivityItem item;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final amount = itemAmount(item);
    final amountStyle = text.titleLarge?.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w700,
      color: itemIsPositive(item) ? RangaColors.positive : RangaColors.text,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final measure = TextPainter(
          text: TextSpan(text: amount, style: amountStyle),
          textDirection: Directionality.of(context),
          textScaler: scaler,
        )..layout();
        final inline =
            scaler.scale(1) <= 1.4 &&
            44 + 40 + scaler.scale(76) + measure.width <= constraints.maxWidth;
        measure.dispose();
        final amountText = Text(
          amount,
          style: amountStyle,
          textAlign: TextAlign.end,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            IntrinsicHeight(
              child: Row(
                children: [
                  RowIcon(icon: itemIcon(item), size: 44),
                  const VerticalDivider(width: 20),
                  Expanded(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: text.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: RangaSpacing.fine),
                        Text(
                          subtitle,
                          style: text.bodyMedium?.copyWith(
                            color: RangaColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (inline) ...[const VerticalDivider(width: 20), amountText],
                ],
              ),
            ),
            if (!inline) ...[const SizedBox(height: 12), amountText],
          ],
        );
      },
    );
  }
}

/// Receipt values get the room they need, with labels above them at large text.
class _ReceiptDetailRow extends StatelessWidget {
  const _ReceiptDetailRow({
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
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: RangaSpacing.fine),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final leading = RowIcon(icon: icon, size: 32);
          return stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        leading,
                        const SizedBox(width: 12),
                        Expanded(child: labelText),
                      ],
                    ),
                    const SizedBox(height: RangaSpacing.fine),
                    Text(value, style: valueStyle),
                  ],
                )
              : Row(
                  children: [
                    leading,
                    const SizedBox(width: 12),
                    Expanded(child: labelText),
                    const SizedBox(width: RangaSpacing.base),
                    ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: constraints.maxWidth * 0.53,
                      ),
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        style: valueStyle,
                      ),
                    ),
                  ],
                );
        },
      ),
    );
  }
}

class _ReceiptDividerPainter extends CustomPainter {
  const _ReceiptDividerPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 8) {
      final end = x + 4 < size.width ? x + 4 : size.width;
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(end, size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_ReceiptDividerPainter oldDelegate) =>
      color != oldDelegate.color;
}

/// A receipt's outline: rounded corners, with small notches along the top and
/// bottom edges.
class _ReceiptPainter extends CustomPainter {
  const _ReceiptPainter({required this.surface, required this.border});

  final Color surface;
  final Color border;

  static const double _corner = RangaSpacing.cardRadius;
  static const double _notchRadius = 4;
  static const double _notchSpacing = 18;
  static const double _centerNotchRadius = 12;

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
      if ((center - size.width / 2).abs() < _centerNotchRadius + _notchRadius) {
        continue;
      }
      path
        ..lineTo(center + _notchRadius, size.height)
        ..arcToPoint(
          Offset(center - _notchRadius, size.height),
          radius: const Radius.circular(_notchRadius),
          clockwise: false,
        );
    }
    path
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
    return Path.combine(
      PathOperation.difference,
      path,
      Path()..addOval(
        Rect.fromCircle(
          center: Offset(size.width / 2, size.height),
          radius: _centerNotchRadius,
        ),
      ),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final path = _outline(size);
    canvas
      ..drawPath(path, Paint()..color = surface)
      ..drawPath(
        path,
        Paint()
          ..color = border
          ..style = PaintingStyle.stroke,
      );
  }

  @override
  bool shouldRepaint(_ReceiptPainter oldDelegate) =>
      surface != oldDelegate.surface || border != oldDelegate.border;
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
    if (_formKey.currentState?.validate() == false) return;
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
      content: options.allowsPartial
          ? Form(
              key: _formKey,
              child: TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: 'Amount',
                  prefixText: '${options.currency} ',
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
              ),
            )
          : null,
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
