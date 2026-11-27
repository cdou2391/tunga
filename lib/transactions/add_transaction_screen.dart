import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_icons.dart';
import '../categories/category_keys.dart';
import '../fx/exchange_rate.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../planned/planned_types.dart';
import '../theme/tunga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/tunga_dropdown_field.dart';

enum _Kind {
  payment('Payment'),
  income('Income');

  const _Kind(this.label);

  final String label;

  LedgerAccountKind get categoryKind =>
      this == income ? LedgerAccountKind.income : LedgerAccountKind.expense;
}

/// Records a payment made outside the app, or income.
class AddTransactionScreen extends StatefulWidget {
  const AddTransactionScreen({
    super.key,
    required this.ledger,
    this.accountId,
    this.now = DateTime.now,
    this.start,
    this.onRecorded,
  });

  final Ledger ledger;

  /// A payment to start with, such as one from a planned payment.
  final RecordStart? start;

  /// Told what was recorded, before the screen closes.
  ///
  /// The amount is what was paid, in the currency it was paid in.
  final void Function(String transactionId, int amountMinor, String currency)?
  onRecorded;

  /// The account to start on.
  final String? accountId;

  /// The current time. Tests can provide a fixed one.
  final DateTime Function() now;

  @override
  State<AddTransactionScreen> createState() => _AddTransactionScreenState();
}

/// What a payment starts with.
class RecordStart {
  const RecordStart({
    this.amountMinor,
    this.currency,
    this.categoryId,
    this.beneficiary,
    this.description,
    this.isIncome = false,
  });

  /// Starts as income rather than a payment.
  final bool isIncome;

  final int? amountMinor;

  /// The currency [amountMinor] is in. One other than the account's starts
  /// as paid in another currency.
  final String? currency;
  final String? categoryId;
  final Beneficiary? beneficiary;
  final String? description;
}

class _AddTransactionScreenState extends State<AddTransactionScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _fee = TextEditingController();

  // A payment made in another currency, such as USD charged to an RWF account.
  final _original = TextEditingController();
  final _originalMenu = MenuController();
  bool _isForeign = false;
  String? _originalCurrency;
  final _recipient = TextEditingController();
  final _description = TextEditingController();
  final _accountMenu = MenuController();
  final _categoryMenu = MenuController();

  /// Created once for this form, so a double tap can't post twice.
  final String _idempotencyKey = const Uuid().v7();

  late final List<TrackedAccount> _accounts = widget.ledger.accounts();
  late String _accountId = widget.accountId ?? _defaultAccountId();
  late DateTime _date = widget.now();
  late _Kind _kind = widget.start?.isIncome == true
      ? _Kind.income
      : _Kind.payment;
  String? _categoryId;
  Beneficiary? _beneficiary;
  bool _saving = false;

  String _defaultAccountId() =>
      _accounts.where((account) => account.isFavorite).firstOrNull?.id ??
      _accounts.first.id;

  TrackedAccount get _account =>
      _accounts.firstWhere((account) => account.id == _accountId);

  @override
  void initState() {
    super.initState();
    final start = widget.start;
    if (start == null) return;
    final currency = start.currency ?? _account.currency;
    if (start.amountMinor case final amount?) {
      if (currency == _account.currency) {
        _amount.text = formatAmount(amount, currency);
      } else {
        _isForeign = true;
        _originalCurrency = currency;
        _original.text = formatAmount(amount, currency);
      }
    }
    _categoryId = start.categoryId;
    if (start.beneficiary case final beneficiary?) {
      _beneficiary = beneficiary;
      _recipient.text = beneficiary.displayName;
      _takeHabit();
    }
    _description.text = start.description ?? '';
  }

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
      _takeHabit();
    });
  }

  /// The category picked from habit for the beneficiary, if any.
  String? _habitCategoryId;

  /// Picks the category the beneficiary's latest transactions of this kind
  /// agree on, unless one was chosen.
  void _takeHabit() {
    final beneficiary = _beneficiary;
    final habit = beneficiary == null
        ? null
        : widget.ledger.categoryHabits.forBeneficiary(
            beneficiary.id,
            isIncome: _kind == _Kind.income,
          );
    if (_categoryId == null || _categoryId == _habitCategoryId) {
      _categoryId = habit;
    }
    _habitCategoryId = habit;
  }

  /// What a payment in another currency was, once it's been typed.
  Money? get _foreignAmount {
    final currency = _originalCurrency;
    if (!_isForeign || currency == null || currency == _account.currency) {
      return null;
    }
    final minor = parseAmount(_original.text, currency);
    return minor == null || minor == 0 ? null : Money(minor, currency);
  }

  /// The rate the two amounts make, once both are typed.
  String? get _foreignRate {
    final original = _foreignAmount;
    final charged = parseAmount(_amount.text, _account.currency);
    if (original == null || charged == null || charged == 0) return null;
    return ExchangeRate.fromAmounts(
      original,
      Money(charged, _account.currency),
    ).readable.describe();
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final currency = _account.currency;
    final amount = parseAmount(_amount.text, currency)!;
    final occurredAt = occurredAtOn(_date, widget.now());
    final description = _description.text.trim();
    try {
      // Whatever [AddTransactionScreen.onRecorded] saves goes with it.
      widget.ledger.atomically(() {
        final String recorded;
        switch (_kind) {
          case _Kind.income:
            recorded = widget.ledger.recordIncome(
              accountId: _accountId,
              amountMinor: amount,
              idempotencyKey: _idempotencyKey,
              categoryId: _categoryId,
              occurredAt: occurredAt,
              description: description.isEmpty ? null : description,
            );
          case _Kind.payment:
            final fee = _fee.text.trim();
            final original = _foreignAmount;
            recorded = widget.ledger.recordManualPayment(
              accountId: _accountId,
              amountMinor: amount,
              originalAmount: original,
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
        final original = _kind == _Kind.payment ? _foreignAmount : null;
        widget.onRecorded?.call(
          recorded,
          original?.minor ?? amount,
          original?.currency ?? currency,
        );
      });
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      _failed(error.message);
    } on PlannedException catch (error) {
      _failed(error.message);
    }
  }

  void _failed(String message) {
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: TungaSpacing.screen);
    final categories = widget.ledger.categories(_kind.categoryKind);
    if (_categoryId != null && !categories.any((c) => c.id == _categoryId)) {
      _categoryId = null;
    }
    return MenuBackGuard(
      menus: [_accountMenu, _categoryMenu, _originalMenu],
      child: Scaffold(
        appBar: AppBar(title: const Text('Add transaction')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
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
                    _habitCategoryId = null;
                    _takeHabit();
                  }),
                ),
                gap,
                if (_kind == _Kind.payment && _isForeign) ...[
                  TungaDropdownField<String>(
                    label: 'Paid in',
                    menuController: _originalMenu,
                    value: _originalCurrency,
                    entries: {
                      for (final currency in supportedCurrencies)
                        if (currency.code != _account.currency)
                          currency.code: '${currency.code} · ${currency.name}',
                    },
                    onSelected: (value) =>
                        setState(() => _originalCurrency = value),
                    validator: (value) =>
                        value == null ? 'Choose a currency.' : null,
                  ),
                  gap,
                  AmountField(
                    label: 'Amount in ${_originalCurrency ?? 'that currency'}',
                    controller: _original,
                    currency: _originalCurrency ?? '',
                    onChanged: (_) => setState(() {}),
                  ),
                  gap,
                ],
                AmountField(
                  label: _kind == _Kind.payment && _isForeign
                      ? 'Charged to the account'
                      : 'Amount',
                  controller: _amount,
                  currency: _account.currency,
                  onChanged: (_) => setState(() {}),
                  helperText: _kind == _Kind.payment && _isForeign
                      ? _foreignRate
                      : null,
                ),
                if (_kind == _Kind.payment)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Paid in another currency'),
                    value: _isForeign,
                    onChanged: (value) => setState(() => _isForeign = value),
                  ),
                gap,
                TungaDropdownField<String>(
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
                TungaDropdownField<String>(
                  key: ValueKey(_kind),
                  label: 'Category',
                  menuController: _categoryMenu,
                  value: categories.any((c) => c.id == _categoryId)
                      ? _categoryId
                      : uncategorizedCategoryId(_kind == _Kind.income),
                  entries: {
                    for (final category in categories)
                      category.id: category.name,
                  },
                  icons: {
                    for (final category in categories)
                      category.id: categoryIcon(
                        category.id,
                        iconKey: category.iconKey,
                      ),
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
                const SizedBox(height: TungaSpacing.screen * 1.5),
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
