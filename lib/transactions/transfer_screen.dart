import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../fx/exchange_rate.dart';
import '../accounts/account_labels.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/ranga_dropdown_field.dart';

/// Moves money between two of the person's own accounts.
class TransferScreen extends StatefulWidget {
  const TransferScreen({
    super.key,
    required this.ledger,
    this.fromAccountId,
    this.now = DateTime.now,
  });

  final Ledger ledger;

  /// The account to start from.
  final String? fromAccountId;

  /// The current time. Tests can provide a fixed one.
  final DateTime Function() now;

  @override
  State<TransferScreen> createState() => _TransferScreenState();
}

class _TransferScreenState extends State<TransferScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _received = TextEditingController();
  final _rate = TextEditingController();
  final _fee = TextEditingController();

  /// Whether the amount received was worked out from a typed rate, rather than
  /// typed itself.
  bool _receivedFromRate = false;
  final _description = TextEditingController();
  final _fromMenu = MenuController();
  final _toMenu = MenuController();

  /// Created once for this form, so a double tap can't post twice.
  final String _idempotencyKey = const Uuid().v7();

  late final List<TrackedAccount> _accounts = widget.ledger.accounts();
  late String? _fromId =
      widget.fromAccountId ?? (_accounts.isEmpty ? null : _accounts.first.id);
  String? _toId;
  late DateTime _date = widget.now();
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _received.dispose();
    _rate.dispose();
    _fee.dispose();
    _description.dispose();
    super.dispose();
  }

  TrackedAccount? _find(String? id) =>
      _accounts.where((account) => account.id == id).firstOrNull;

  Map<String, String> get _names => {
    for (final account in _accounts) account.id: account.name,
  };

  Map<String, IconData> get _icons => {
    for (final account in _accounts) account.id: account.type.icon,
  };

  /// The amount sent, or null until it's a valid one.
  Money? _sent(TrackedAccount from) {
    final minor = parseAmount(_amount.text, from.currency);
    return minor == null || minor == 0 ? null : Money(minor, from.currency);
  }

  /// The currency a typed rate is "per one" of: the way round people quote it,
  /// such as RWF per USD, whichever way the money goes.
  String _rateBase(TrackedAccount from, TrackedAccount to) {
    final cached = widget.ledger.rates.latest(from.currency, to.currency);
    final fromIsSmaller = cached == null
        ? currencyFor(from.currency).decimals == 0
        : cached.rate.isBelowOne;
    return fromIsSmaller ? to.currency : from.currency;
  }

  /// The typed rate, read the way round the field asks for it.
  ExchangeRate? _typedRate(TrackedAccount from, TrackedAccount to) {
    final base = _rateBase(from, to);
    final quote = base == from.currency ? to.currency : from.currency;
    return ExchangeRate.tryParse(base, quote, _rate.text);
  }

  /// With a rate typed, works out the amount received from it.
  void _applyRate(TrackedAccount from, TrackedAccount to) {
    final sent = _sent(from);
    final typed = _typedRate(from, to);
    setState(() {
      if (sent == null || typed == null) {
        if (_receivedFromRate) _received.clear();
        return;
      }
      final rate = typed.base == from.currency ? typed : typed.inverse;
      _received.text = formatAmount(
        rate.convert(sent).minor,
        to.currency,
      ).replaceAll(',', '');
      _receivedFromRate = true;
    });
  }

  /// The rate the two amounts make, once both are typed.
  String? _actualRate(TrackedAccount from, TrackedAccount to) {
    final sent = _sent(from);
    final received = parseAmount(_received.text, to.currency);
    if (sent == null || received == null || received == 0) return null;
    return ExchangeRate.fromAmounts(
      sent,
      Money(received, to.currency),
    ).readable.describe();
  }

  /// The newest published rate, as a guide, with its date.
  String? _referenceRate(TrackedAccount from, TrackedAccount to) {
    final cached = widget.ledger.rates.latest(from.currency, to.currency);
    if (cached == null) return null;
    return 'Reference ${cached.rate.readable.describe()}, '
        '${formatDate(cached.effectiveAt.toLocal())}';
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    final from = _find(_fromId)!;
    final to = _find(_toId)!;
    setState(() => _saving = true);
    final description = _description.text.trim();
    try {
      widget.ledger.recordTransfer(
        fromAccountId: from.id,
        toAccountId: to.id,
        amountMinor: parseAmount(_amount.text, from.currency)!,
        receivedMinor: from.currency == to.currency
            ? null
            : parseAmount(_received.text, to.currency),
        feeMinor: parseAmount(_fee.text, from.currency) ?? 0,
        // A rate typed by the person is kept as theirs; otherwise the rate is
        // the one the two amounts make.
        manualRate: from.currency != to.currency && _receivedFromRate
            ? _rate.text.trim()
            : null,
        manualRateBase: from.currency != to.currency
            ? _rateBase(from, to)
            : null,
        idempotencyKey: _idempotencyKey,
        occurredAt: occurredAtOn(_date, widget.now()),
        description: description.isEmpty ? null : description,
      );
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
    final from = _find(_fromId);
    final to = _find(_toId);
    final crossCurrency =
        from != null && to != null && from.currency != to.currency;
    return MenuBackGuard(
      menus: [_fromMenu, _toMenu],
      child: Scaffold(
        appBar: AppBar(title: const Text('Transfer')),
        body: SafeArea(
          child: _accounts.length < 2
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(RangaSpacing.screen),
                    child: Text(
                      'Add another account first.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : Form(
                  key: _formKey,
                  child: ListView(
                    padding: const EdgeInsets.all(RangaSpacing.screen),
                    children: [
                      RangaDropdownField<String>(
                        label: 'From',
                        menuController: _fromMenu,
                        value: _fromId,
                        entries: _names,
                        icons: _icons,
                        onSelected: (value) => setState(() => _fromId = value),
                        validator: (value) =>
                            value == null ? 'Choose an account.' : null,
                      ),
                      gap,
                      RangaDropdownField<String>(
                        label: 'To',
                        menuController: _toMenu,
                        entries: _names,
                        icons: _icons,
                        onSelected: (value) => setState(() => _toId = value),
                        validator: (value) {
                          if (value == null) return 'Choose an account.';
                          return value == _fromId
                              ? 'Choose a different account.'
                              : null;
                        },
                      ),
                      gap,
                      AmountField(
                        label: crossCurrency ? 'Amount sent' : 'Amount',
                        controller: _amount,
                        currency: from?.currency ?? 'RWF',
                        onChanged: (_) => crossCurrency && _receivedFromRate
                            ? _applyRate(from, to)
                            : setState(() {}),
                      ),
                      if (crossCurrency) ...[
                        gap,
                        TextFormField(
                          controller: _rate,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          onChanged: (_) => _applyRate(from, to),
                          decoration: InputDecoration(
                            labelText: _rateBase(from, to) == from.currency
                                ? 'Rate, ${to.currency} per ${from.currency} '
                                      '(optional)'
                                : 'Rate, ${from.currency} per ${to.currency} '
                                      '(optional)',
                            helperText: _referenceRate(from, to),
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return null;
                            return _typedRate(from, to) == null
                                ? 'Enter the rate as a number above zero.'
                                : null;
                          },
                        ),
                        gap,
                        AmountField(
                          label: 'Amount received',
                          controller: _received,
                          currency: to.currency,
                          onChanged: (_) =>
                              setState(() => _receivedFromRate = false),
                          helperText: _receivedFromRate
                              ? null
                              : _actualRate(from, to),
                        ),
                      ],
                      gap,
                      AmountField(
                        label: 'Fee (optional)',
                        controller: _fee,
                        currency: from?.currency ?? 'RWF',
                        required: false,
                      ),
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
                        child: const Text('Save transfer'),
                      ),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}
