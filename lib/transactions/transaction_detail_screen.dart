import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../beneficiaries/beneficiary_form_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_picker.dart';
import '../discovery/suggestions.dart';
import '../fx/exchange_rate.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../loans/loans_screen.dart' show LoanFormScreen, LoanSplitDialog;
import '../planned/planned_labels.dart';
import '../theme/tunga_theme.dart';
import '../widgets/form_helpers.dart';
import 'activities_screen.dart';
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

  /// Saving who it went to, or planning what it's part of, if that applies.
  Suggestion? _suggestion;

  /// Who it went to, when they can be saved as a beneficiary.
  ({DestinationKind kind, String identifier, String? name})? _toSave;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _item = widget.ledger.activityItem(widget.transactionId);
    _options = widget.ledger.correctionOptions(widget.transactionId);
    _corrections = widget.ledger.correctionsOf(widget.transactionId);
    _suggestion = suggestionFor(
      widget.ledger,
      _item,
      now: widget.now(),
      currency: _options.currency,
    );
    _toSave = widget.ledger.beneficiaries.toSave(widget.transactionId);
    // One way to save them is enough.
    if (_toSave != null && _suggestion?.kind == SuggestionKind.saveRecipient) {
      _suggestion = null;
    }
  }

  Future<void> _save() async {
    final toSave = _toSave;
    if (toSave == null) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BeneficiaryFormScreen.paid(
          ledger: widget.ledger,
          kind: toSave.kind,
          identifier: toSave.identifier,
          name: toSave.name,
        ),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  Future<void> _act(Suggestion suggestion) async {
    await openSuggestion(context, widget.ledger, suggestion, now: widget.now);
    if (mounted) _reload();
  }

  void _answer(void Function(String key) answer) {
    final suggestion = _suggestion;
    if (suggestion == null) return;
    answer(suggestion.key);
    setState(() => _suggestion = null);
  }

  void _reload() => setState(_load);

  /// Every payment with whoever this one was with: their beneficiary's, if
  /// they're saved, or else those to the same number or name.
  Future<void> _openPayee() async {
    final item = _item;
    final beneficiaryId = item.beneficiaryId;
    final payee = beneficiaryId == null ? Payee.of(item) : null;
    if (beneficiaryId == null && payee == null) return;
    final name =
        item.counterpartyName ??
        formatDestination(item.counterpartyIdentifier!);
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ActivitiesScreen(
          ledger: widget.ledger,
          beneficiaryId: beneficiaryId,
          payee: payee,
          title: 'Paid to $name',
        ),
      ),
    );
    if (mounted) _reload();
  }

  void _confirmMine() {
    widget.ledger.confirmFromMessage(_item.id);
    _reload();
  }

  Future<void> _rejectNotMine() async {
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Not yours?'),
        content: const Text('It will be reversed, so it no longer counts.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Reverse it'),
          ),
        ],
      ),
    );
    if (remove != true || !mounted) return;
    try {
      widget.ledger.rejectFromMessage(_item.id);
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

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
    final chosen = await showCategoryPicker(
      context,
      categories: categories,
      currentId: _item.categoryId,
    );
    if (chosen == null || !mounted) return;
    try {
      widget.ledger.changeCategory(transactionId: _item.id, categoryId: chosen);
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  /// The currency [_item] moved, without fees.
  String? get _currency => _item.lines
      .where((line) => !line.isFee)
      .map((line) => line.currency)
      .firstOrNull;

  /// Active loans to someone in [_item]'s currency.
  List<Loan> get _lentLoans => [
    for (final loan in widget.ledger.loans(direction: LoanDirection.lent))
      if (loan.currency == _currency) loan,
  ];

  /// Asks which loan to someone, or for a payment, a new one. Null when
  /// dismissed; an empty string for a new loan.
  Future<String?> _chooseLentLoan({
    required bool allowNew,
  }) => showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(allowNew ? 'Money lent to' : 'Repays'),
      children: [
        if (allowNew)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(''),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: const Text('A new loan to someone'),
          ),
        for (final loan in _lentLoans)
          SimpleDialogOption(
            onPressed: () => Navigator.of(context).pop(loan.id),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Text('${loan.name} · ${loan.lender}'),
          ),
      ],
    ),
  );

  Future<void> _markLent() async {
    final chosen = await _chooseLentLoan(allowNew: true);
    if (chosen == null || !mounted) return;
    if (chosen.isEmpty) {
      await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) => LoanFormScreen(
            ledger: widget.ledger,
            lentPayment: _item,
            now: widget.now,
          ),
        ),
      );
      if (mounted) _reload();
      return;
    }
    try {
      widget.ledger.lendFromPayment(loanId: chosen, transactionId: _item.id);
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  Future<void> _markCollected() async {
    final chosen = await _chooseLentLoan(allowNew: false);
    if (chosen == null || !mounted) return;
    try {
      widget.ledger.linkLoanRepayment(loanId: chosen, transactionId: _item.id);
      final repayment = widget.ledger
          .loanRepayments(chosen)
          .where((r) => r.transactionId == _item.id)
          .firstOrNull;
      if (repayment != null && repayment.needsSplit) {
        await showDialog<bool>(
          context: context,
          builder: (_) => LoanSplitDialog(
            ledger: widget.ledger,
            loan: widget.ledger.loan(chosen),
            transactionId: _item.id,
          ),
        );
      }
      if (mounted) _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  void _unlink(void Function(String transactionId) unlink) {
    try {
      unlink(_item.id);
      _reload();
    } on LedgerException catch (error) {
      _showError(error);
    }
  }

  /// What can be said about [_item] and loans to someone.
  List<(String, VoidCallback)> get _lentActions {
    final item = _item;
    if (item.reversedMinor != 0 || item.reversesTransactionId != null) {
      return const [];
    }
    final ledger = widget.ledger;
    final isPayment =
        item.type == TransactionType.payment ||
        item.type == TransactionType.expense;
    if (isPayment) {
      if (ledger.loanLentBy(item.id) != null) {
        return [('Not money lent', () => _unlink(ledger.unlinkLending))];
      }
      if (ledger.loanRepaidBy(item.id) != null) return const [];
      return [('This was money lent', _markLent)];
    }
    if (item.type != TransactionType.income) return const [];
    if (ledger.loanRepaidBy(item.id) case final loanId?) {
      return ledger.loan(loanId).isLent
          ? [('Not a repayment', () => _unlink(ledger.unlinkLoanRepayment))]
          : const [];
    }
    if (ledger.loanReceivedBy(item.id) != null || _lentLoans.isEmpty) {
      return const [];
    }
    return [('Repayment of money lent', _markCollected)];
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
      final from = item.lines.firstWhere(
        (line) => !line.isFee && line.amountMinor < 0,
      );
      final to = item.lines.firstWhere(
        (line) => !line.isFee && line.amountMinor > 0,
      );
      return [
        _ReceiptDetailRow(
          label: 'From account',
          value: _accountValue(from.accountId, from.accountName),
        ),
        _ReceiptDetailRow(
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
          label: label,
          value: _accountValue(line.accountId, line.accountName),
        ),
    ];
  }

  /// Whether the money itself leaves one account for another. A charge taken
  /// from the account money arrived in doesn't make it a move.
  bool _movesMoneyBetweenAccounts(ActivityItem item) =>
      item.lines.any((line) => !line.isFee && line.amountMinor < 0) &&
      item.lines.any((line) => !line.isFee && line.amountMinor > 0);

  @override
  Widget build(BuildContext context) {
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
      ..._lentActions,
      if (_options.canRefund)
        ('Record a refund', () => _correct(isRefund: true)),
      if (_options.canReverse)
        ('Reverse transaction', () => _correct(isRefund: false)),
    ];
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('${item.type.label} details', style: TungaText.screenTitle),
        actions: [
          if (menuActions.isNotEmpty)
            PopupMenuButton<VoidCallback>(
              tooltip: 'More actions',
              icon: const Icon(Icons.more_horiz),
              style: IconButton.styleFrom(
                fixedSize: const Size.square(TungaSpacing.tapTarget),
                foregroundColor: TungaColors.text,
                side: BorderSide(color: TungaColors.border),
              ),
              color: TungaColors.raised,
              surfaceTintColor: Colors.transparent,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(TungaSpacing.tileRadius),
              ),
              onSelected: (action) => action(),
              itemBuilder: (_) => [
                for (final (label, action) in menuActions)
                  PopupMenuItem(value: action, child: Text(label)),
              ],
            ),
          const SizedBox(width: TungaSpacing.gutter),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.base,
            TungaSpacing.gutter,
            TungaSpacing.base,
          ),
          child: OutlinedButton.icon(
            onPressed: _editDetails,
            style: OutlinedButton.styleFrom(
              foregroundColor: TungaColors.text,
              side: BorderSide(color: TungaColors.border),
              minimumSize: const Size.fromHeight(52),
              shape: const StadiumBorder(),
              textStyle: TungaText.body.copyWith(fontWeight: FontWeight.w600),
            ),
            icon: Icon(
              Icons.edit_outlined,
              size: 20,
              color: TungaColors.primary,
            ),
            label: const Text('Edit'),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.base,
            TungaSpacing.gutter,
            TungaSpacing.screen,
          ),
          children: [
            if (item.needsReview) ...[
              _ReviewPrompt(onMine: _confirmMine, onNotMine: _rejectNotMine),
              const SizedBox(height: TungaSpacing.screen),
            ],
            // Paper on the ground: a notched outline and dashed rules.
            CustomPaint(
              painter: _ReceiptPainter(
                surface: TungaColors.card,
                border: TungaColors.border,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  TungaSpacing.gutter,
                  TungaSpacing.screen + 12,
                  TungaSpacing.gutter,
                  TungaSpacing.screen + 12,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _ReceiptHeader(
                      item: item,
                      title: title,
                      subtitle: subtitle,
                    ),
                    const _ReceiptRule(),
                    _ReceiptDetailRow(
                      label: 'Date and time',
                      value: formatDateTime(item.occurredAt),
                    ),
                    ..._accountRows(item),
                    // What it was in each currency, and the rate it was at.
                    if (item.conversion case final conversion?) ...[
                      _ReceiptDetailRow(
                        label: 'Converted',
                        value:
                            '${conversion.original.format()} → '
                            '${conversion.settled.format()}',
                      ),
                      _ReceiptDetailRow(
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
                        label: 'Paid to',
                        value: item.counterpartyName!,
                        onTap: _openPayee,
                      ),
                    if (item.counterpartyIdentifier != null)
                      _ReceiptDetailRow(
                        label: item.isTax ? 'RRA Doc ID' : 'Destination',
                        value: item.isTax
                            ? item.counterpartyIdentifier!
                            : formatDestination(item.counterpartyIdentifier!),
                        // Without a name, the number stands for who it was.
                        onTap: item.counterpartyName == null
                            ? _openPayee
                            : null,
                      ),
                    if (description.isNotEmpty &&
                        description != title &&
                        description != item.conversion?.original.format())
                      _ReceiptDetailRow(
                        label: 'Description',
                        value: description,
                      ),
                    // The planned payments it was counted towards.
                    for (final settled in widget.ledger.plans.settlementsBy(
                      item.id,
                    ))
                      if (widget.ledger.plans.plan(settled.planId)
                          case final plan)
                        _ReceiptDetailRow(
                          label: plan.isIncome
                              ? 'Planned income'
                              : 'Planned payment',
                          value:
                              '${plan.title} · ${plan.isIncome ? 'expected' : 'due'} '
                              '${dayLabel(settled.dueOn)}',
                        ),
                    if (item.reversedMinor > 0)
                      _ReceiptDetailRow(
                        label: 'Corrected',
                        value: formatMoney(item.reversedMinor, currency),
                      ),
                    if (fee > 0) ...[
                      const _ReceiptRule(),
                      _AmountLine('Amount', formatMoney(principal, currency)),
                      _AmountLine('Fee', formatMoney(fee, currency)),
                      const SizedBox(height: TungaSpacing.base),
                      _AmountLine('Total', itemAmount(item), isTotal: true),
                    ],
                    const _ReceiptRule(),
                    // References last, like the foot of a till receipt.
                    _ReceiptDetailRow(
                      label: 'tunga reference',
                      value: item.reference,
                      isCode: true,
                    ),
                    if (item.providerReference != null)
                      _ReceiptDetailRow(
                        label: 'Provider reference',
                        value: item.providerReference!,
                        isCode: true,
                      ),
                  ],
                ),
              ),
            ),
            if (_toSave case final toSave?) ...[
              const SizedBox(height: TungaSpacing.screen),
              _SaveBeneficiaryCard(name: toSave.name, onTap: _save),
            ],
            if (_suggestion case final suggestion?) ...[
              const SizedBox(height: TungaSpacing.screen),
              SuggestionBanner(
                suggestion: suggestion,
                isHidden: false,
                onAct: () => _act(suggestion),
                onSnooze: () => _answer(widget.ledger.discovery.snooze),
                onDismiss: () => _answer(widget.ledger.discovery.dismiss),
              ),
            ],
            if (_corrections.isNotEmpty) ...[
              const SizedBox(height: TungaSpacing.screen + 4),
              Semantics(
                header: true,
                child: Text('Corrections', style: TungaText.sectionTitle),
              ),
              const SizedBox(height: TungaSpacing.base),
              for (final correction in _corrections) ...[
                Divider(color: TungaColors.border),
                ActivityTile(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  icon: correction.type.icon,
                  title: correction.type.label,
                  subtitle: formatDate(correction.occurredAt),
                  amount: itemAmount(correction),
                  isPositive: itemIsPositive(correction),
                  onTap: () => _open(correction),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Offers to save who a payment went to, for paying them again.
class _SaveBeneficiaryCard extends StatelessWidget {
  const _SaveBeneficiaryCard({required this.name, required this.onTap});

  final String? name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      key: const ValueKey('save-beneficiary'),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: TungaColors.iconTint,
          shape: BoxShape.circle,
        ),
        child: Icon(
          Icons.person_add_alt_outlined,
          color: TungaColors.primary,
          size: 20,
        ),
      ),
      title: Text(
        'Save as beneficiary',
        style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
      ),
      subtitle: Text(
        'Pay ${name ?? 'them'} in one tap next time',
        style: TungaText.bodySmall,
      ),
      trailing: Icon(Icons.chevron_right, color: TungaColors.softText),
      onTap: onTap,
    ),
  );
}

/// The top of the receipt, centred: what it was, the amount, and how sure
/// tunga is that it happened.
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
    final amount = itemAmount(item);
    return Column(
      children: [
        itemLeading(item, size: 52) ??
            Container(
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: TungaColors.iconTint,
                border: Border.all(color: TungaColors.border),
                shape: BoxShape.circle,
              ),
              child: Icon(itemIcon(item), size: 24, color: TungaColors.primary),
            ),
        const SizedBox(height: 14),
        Text(
          title,
          textAlign: TextAlign.center,
          style: TungaText.sectionTitle.copyWith(fontSize: 19),
        ),
        const SizedBox(height: 2),
        Text(subtitle, textAlign: TextAlign.center, style: TungaText.bodySmall),
        const SizedBox(height: TungaSpacing.screen),
        Semantics(
          label: amount,
          excludeSemantics: true,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              amount,
              maxLines: 1,
              style: TungaText.amount.copyWith(
                fontSize: 38,
                color: itemIsPositive(item)
                    ? TungaColors.positive
                    : TungaColors.text,
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(100),
            border: Border.all(color: TungaColors.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.check_circle_outline,
                size: 16,
                color: TungaColors.primary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  evidenceLabel(item),
                  style: TungaText.chip.copyWith(color: TungaColors.softText),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A dashed rule across the receipt, with room above and below.
class _ReceiptRule extends StatelessWidget {
  const _ReceiptRule();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: TungaSpacing.screen),
    child: SizedBox(
      height: 1,
      width: double.infinity,
      child: CustomPaint(painter: _ReceiptDividerPainter(TungaColors.border)),
    ),
  );
}

/// Receipt values get the room they need, with labels above them at large text.
class _ReceiptDetailRow extends StatelessWidget {
  const _ReceiptDetailRow({
    required this.label,
    required this.value,
    this.isCode = false,
    this.onTap,
  });

  final String label;
  final String value;

  /// Opens what the value is about, shown as a link.
  final VoidCallback? onTap;

  /// References read better in tabular figures, a little smaller.
  final bool isCode;

  @override
  Widget build(BuildContext context) {
    final labelText = Text(label, style: TungaText.bodySmall);
    final valueStyle = isCode
        ? TungaText.figure.copyWith(fontSize: 13, color: TungaColors.softText)
        : TungaText.body.copyWith(
            fontWeight: FontWeight.w500,
            color: onTap == null ? null : TungaColors.primary,
          );
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: LayoutBuilder(
        builder: (context, constraints) => stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  labelText,
                  const SizedBox(height: 2),
                  Text(value, style: valueStyle),
                ],
              )
            : Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: labelText),
                  const SizedBox(width: TungaSpacing.base),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * 0.6,
                    ),
                    child: Text(
                      value,
                      textAlign: TextAlign.end,
                      style: valueStyle,
                    ),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right,
                      size: 20,
                      color: TungaColors.primary,
                    ),
                ],
              ),
      ),
    );
    if (onTap == null) return row;
    return Semantics(
      button: true,
      hint: 'Shows every payment with them',
      child: InkWell(onTap: onTap, child: row),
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

  static const double _corner = TungaSpacing.cardRadius;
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
  const _AmountLine(this.label, this.value, {this.isTotal = false});

  final String label;
  final String value;
  final bool isTotal;

  @override
  Widget build(BuildContext context) {
    final style = isTotal
        ? TungaText.figure.copyWith(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: TungaColors.text,
          )
        : TungaText.figure.copyWith(color: TungaColors.secondaryText);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: isTotal
                  ? TungaText.body.copyWith(fontWeight: FontWeight.w600)
                  : TungaText.bodySmall,
            ),
          ),
          const SizedBox(width: TungaSpacing.base),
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
          const SizedBox(height: TungaSpacing.screen),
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

/// Asks whether a transaction recorded from a message that matched none of
/// the person's payments is really theirs, as a message can be faked.
class _ReviewPrompt extends StatelessWidget {
  const _ReviewPrompt({required this.onMine, required this.onNotMine});

  final VoidCallback onMine;
  final VoidCallback onNotMine;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(TungaSpacing.screen),
      decoration: BoxDecoration(
        color: TungaColors.card,
        borderRadius: BorderRadius.circular(TungaSpacing.tileRadius),
        border: Border.all(color: TungaColors.warningText),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('Is this yours?', style: TungaText.sectionTitle),
          ),
          const SizedBox(height: 4),
          Text(
            'From a message that matched none of your payments.',
            style: TungaText.bodySmall,
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: onNotMine,
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(TungaSpacing.tapTarget),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('Not mine'),
                ),
              ),
              const SizedBox(width: TungaSpacing.base),
              Expanded(
                child: FilledButton(
                  onPressed: onMine,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(TungaSpacing.tapTarget),
                    shape: const StadiumBorder(),
                  ),
                  child: const Text('It\'s mine'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Categories as pills side by side, wrapping at the edges, in a dialog the
/// width of the screen. The current one is filled. Closes with the id chosen.
