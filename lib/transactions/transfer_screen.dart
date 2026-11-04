import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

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
                      'A transfer needs at least two active accounts. Add '
                      'another account first.',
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
                      ),
                      if (crossCurrency) ...[
                        gap,
                        AmountField(
                          label: 'Amount received',
                          controller: _received,
                          currency: to.currency,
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
