import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/ranga_dropdown_field.dart';

enum _Kind {
  expense('Expense'),
  income('Income'),
  payment('Payment');

  const _Kind(this.label);

  final String label;

  LedgerAccountKind get categoryKind =>
      this == income ? LedgerAccountKind.income : LedgerAccountKind.expense;
}

/// Records income, an expense, or a payment made outside the app.
class AddTransactionScreen extends StatefulWidget {
  const AddTransactionScreen({
    super.key,
    required this.ledger,
    this.accountId,
    this.now = DateTime.now,
  });

  final Ledger ledger;

  /// The account to start on.
  final String? accountId;

  /// The current time. Tests can provide a fixed one.
  final DateTime Function() now;

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _fee = TextEditingController();
  final _recipient = TextEditingController();
  final _description = TextEditingController();
  final _accountMenu = MenuController();
  final _categoryMenu = MenuController();

  /// Created once for this form, so a double tap can't post twice.
  final String _idempotencyKey = const Uuid().v7();

  late final List<TrackedAccount> _accounts = widget.ledger.accounts();
  late String _accountId = widget.accountId ?? _defaultAccountId();
  late DateTime _date = widget.now();
  _Kind _kind = _Kind.expense;
  String? _categoryId;
  Beneficiary? _beneficiary;
  bool _saving = false;

  String _defaultAccountId() =>
      _accounts.where((account) => account.isFavorite).firstOrNull?.id ??
      _accounts.first.id;

  TrackedAccount get _account =>
      _accounts.firstWhere((account) => account.id == _accountId);

  @override
  void dispose() {
    _amount.dispose();
    _fee.dispose();
    _recipient.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _chooseBeneficiary() async {
    // Otherwise the keyboard comes back over the form on return.
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await Navigator.of(context).push<Beneficiary>(
      MaterialPageRoute(
        builder: (_) =>
            BeneficiariesScreen(ledger: widget.ledger, isPicking: true),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() {
      _beneficiary = chosen;
      _recipient.text = chosen.displayName;
    });
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final currency = _account.currency;
    final amount = parseAmount(_amount.text, currency)!;
    final occurredAt = occurredAtOn(_date, widget.now());
    final description = _description.text.trim();
    try {
      switch (_kind) {
        case _Kind.income:
          widget.ledger.recordIncome(
            accountId: _accountId,
            amountMinor: amount,
            idempotencyKey: _idempotencyKey,
            categoryId: _categoryId,
            occurredAt: occurredAt,
            description: description.isEmpty ? null : description,
          );
        case _Kind.expense:
          widget.ledger.recordExpense(
            accountId: _accountId,
            amountMinor: amount,
            idempotencyKey: _idempotencyKey,
            categoryId: _categoryId,
            occurredAt: occurredAt,
            description: description.isEmpty ? null : description,
          );
        case _Kind.payment:
          final fee = _fee.text.trim();
          widget.ledger.recordManualPayment(
            accountId: _accountId,
            amountMinor: amount,
            feeMinor: fee.isEmpty ? 0 : parseAmount(fee, currency)!,
            idempotencyKey: _idempotencyKey,
            categoryId: _categoryId,
            beneficiaryId: _beneficiary?.id,
            counterpartyName: _recipient.text.trim(),
            counterpartyIdentifier: _beneficiary?.identifier,
            occurredAt: occurredAt,
            description: description.isEmpty ? null : description,
          );
      }
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: RangaSpacing.screen);
    final categories = widget.ledger.categories(_kind.categoryKind);
    return MenuBackGuard(
      menus: [_accountMenu, _categoryMenu],
      child: Scaffold(
        appBar: AppBar(title: const Text('Add transaction')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(RangaSpacing.screen),
              children: [
                SegmentedButton<_Kind>(
                  showSelectedIcon: false,
                  segments: [
                    for (final kind in _Kind.values)
                      ButtonSegment(value: kind, label: Text(kind.label)),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (selection) => setState(() {
                    _kind = selection.single;
                    _categoryId = null;
                  }),
                ),
                gap,
                AmountField(
                  label: 'Amount',
                  controller: _amount,
                  currency: _account.currency,
                ),
                gap,
                RangaDropdownField<String>(
                  label: 'Account',
                  menuController: _accountMenu,
                  value: _accountId,
                  entries: {
                    for (final account in _accounts) account.id: account.name,
                  },
                  icons: {
                    for (final account in _accounts)
                      account.id: account.type.icon,
                  },
                  onSelected: (value) {
                    if (value != null) setState(() => _accountId = value);
                  },
                ),
                gap,
                // The list changes with the kind, so the field starts afresh.
                RangaDropdownField<String>(
                  key: ValueKey(_kind),
                  label: 'Category',
                  menuController: _categoryMenu,
                  value: _categoryId ?? categories.last.id,
                  entries: {
                    for (final category in categories)
                      category.id: category.name,
                  },
                  onSelected: (value) => setState(() => _categoryId = value),
                ),
                if (_kind == _Kind.payment) ...[
                  gap,
                  TextFormField(
                    controller: _recipient,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: 'Paid to',
                      helperText: _beneficiary?.destinationLabel,
                      suffixIcon: IconButton(
                        tooltip: 'Choose a saved beneficiary',
                        icon: const Icon(Icons.people_outline),
                        onPressed: _chooseBeneficiary,
                      ),
                    ),
                    // A typed name is no longer the chosen beneficiary.
                    onChanged: (value) {
                      if (_beneficiary != null &&
                          value.trim() != _beneficiary!.displayName) {
                        setState(() => _beneficiary = null);
                      }
                    },
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter who you paid.'
                        : null,
                  ),
                  gap,
                  AmountField(
                    label: 'Fee (optional)',
                    controller: _fee,
                    currency: _account.currency,
                    required: false,
                  ),
                ],
                gap,
                DateField(
                  label: 'Date',
                  value: _date,
                  now: widget.now(),
                  onChanged: (value) => setState(() => _date = value),
                ),
                gap,
                TextFormField(
                  controller: _description,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Description (optional)',
                  ),
                ),
                const SizedBox(height: RangaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text('Save transaction'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
