import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../ledger/wallet_funding.dart';
import '../theme/tunga_theme.dart';
import '../widgets/provider_logo.dart';
import '../widgets/tunga_dropdown_field.dart';
import 'account_labels.dart';

/// Adds a new account, or edits an existing account's details.
class AccountFormScreen extends StatefulWidget {
  const AccountFormScreen({super.key, required this.ledger, this.account});

  final Ledger ledger;

  /// The account being edited, or null when adding one.
  final TrackedAccount? account;

  @override
  State<AccountFormScreen> createState() => _AccountFormScreenState();
}

class _AccountFormScreenState extends State<AccountFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _institution;
  late final TextEditingController _identifier;
  final TextEditingController _opening = TextEditingController();
  late final TextEditingController _limit;

  late TrackedAccountType _type;
  late String _currency;
  String? _provider;
  bool _saving = false;

  final MenuController _typeMenu = MenuController();
  final MenuController _providerMenu = MenuController();
  final MenuController _currencyMenu = MenuController();

  /// Android's back button closes an open menu first, so it can't discard the
  /// form by accident.
  void _handleBack(bool didPop, Object? result) {
    if (didPop) return;
    for (final menu in [_typeMenu, _providerMenu, _currencyMenu]) {
      if (menu.isOpen) {
        menu.close();
        return;
      }
    }
    Navigator.of(context).pop();
  }

  bool get _isEditing => widget.account != null;
  bool get _hasLimit => _type == TrackedAccountType.creditCard;
  late bool _countsInNetWorth;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    _type = account?.type ?? TrackedAccountType.mobileWallet;
    _currency = account?.currency ?? 'RWF';
    _name = TextEditingController(text: account?.name);
    _identifier = TextEditingController(text: account?.maskedIdentifier);
    _institution = TextEditingController(text: account?.institution);
    _countsInNetWorth = account?.countsInNetWorth ?? true;
    final limit = account?.creditLimitMinor;
    _limit = TextEditingController(
      text: limit == null ? null : formatAmount(limit, account!.currency),
    );
    if (_type.providerChoices?.contains(account?.institution) ?? false) {
      _provider = account?.institution;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _institution.dispose();
    _identifier.dispose();
    _opening.dispose();
    _limit.dispose();
    super.dispose();
  }

  /// A saved account can only switch to a type that posts the same way, so
  /// a credit card stays one and an account holding money can't become one.
  Iterable<TrackedAccountType> get _typeChoices => _isEditing
      ? TrackedAccountType.values.where(
          (type) => type.kind == widget.account!.type.kind,
        )
      : TrackedAccountType.values;

  /// An account already saved with a typed name keeps it, so editing it doesn't
  /// ask for something that was never chosen.
  bool get _usesProviderList =>
      _type.providerChoices != null &&
      (!_isEditing || _provider != null || _institution.text.isEmpty);

  bool get _typesInstitution =>
      !_usesProviderList || _provider == otherProvider;

  String? _currentInstitution() {
    if (!_type.hasInstitution) return null;
    final value = _typesInstitution ? _institution.text : _provider;
    final clean = value?.trim();
    return clean == null || clean.isEmpty ? null : clean;
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final identifier = _type.hasIdentifier ? _identifier.text.trim() : '';
    final limitText = _limit.text.trim();
    final creditLimit = _hasLimit && limitText.isNotEmpty
        ? parseAmount(limitText, _currency)
        : null;
    try {
      final institution = _currentInstitution();
      final account = widget.account;
      if (account != null) {
        widget.ledger.updateAccount(
          accountId: account.id,
          name: _name.text,
          institution: institution,
          maskedIdentifier: identifier.isEmpty ? null : identifier,
          countsInNetWorth: _countsInNetWorth,
          type: _type,
        );
        if (_hasLimit) widget.ledger.setCreditLimit(account.id, creditLimit);
      } else {
        widget.ledger.createAccount(
          name: _name.text,
          type: _type,
          currency: _currency,
          institution: institution,
          maskedIdentifier: identifier.isEmpty ? null : identifier,
          countsInNetWorth: _countsInNetWorth,
          creditLimitMinor: creditLimit,
          openingBalanceMinor: parseAmount(
            _opening.text,
            _currency,
            allowNegative: true,
          )!,
          fundingProvider: _type == TrackedAccountType.mobileWallet
              ? walletFundingProvider(
                  currency: _currency,
                  institution: institution,
                )
              : null,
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
    const gap = SizedBox(height: TungaSpacing.screen);
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: _handleBack,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isEditing ? 'Edit account' : 'Add account'),
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                if (_isEditing && _type.isLiability)
                  InputDecorator(
                    decoration: InputDecoration(
                      labelText: 'Account type',
                      prefixIcon: Icon(_type.icon, color: TungaColors.primary),
                    ),
                    child: Text('${_type.label} · $_currency'),
                  )
                else
                  TungaDropdownField<TrackedAccountType>(
                    label: 'Account type',
                    menuController: _typeMenu,
                    value: _type,
                    entries: {
                      for (final type in _typeChoices) type: type.label,
                    },
                    icons: {for (final type in _typeChoices) type: type.icon},
                    onSelected: (value) {
                      if (value == null) return;
                      setState(() {
                        _type = value;
                        // A wallet's provider can't also be a bank's.
                        if (!(value.providerChoices?.contains(_provider) ??
                            false)) {
                          // A saved account then asks for its new provider.
                          if (_provider != null) _institution.clear();
                          _provider = null;
                        }
                      });
                    },
                  ),
                gap,
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Account name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a name for this account.'
                      : null,
                ),
                if (_type.hasInstitution) ...[
                  gap,
                  if (_usesProviderList)
                    TungaDropdownField<String>(
                      label: 'Provider',
                      menuController: _providerMenu,
                      value: _provider,
                      entries: {
                        for (final provider in _type.providerChoices!)
                          provider: provider,
                      },
                      logos: providerLogos(_type.providerChoices!),
                      onSelected: (value) => setState(() => _provider = value),
                      validator: (value) =>
                          value == null ? 'Choose a provider.' : null,
                    ),
                  if (_usesProviderList && _typesInstitution) gap,
                  if (_typesInstitution)
                    TextFormField(
                      controller: _institution,
                      textCapitalization: TextCapitalization.words,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: _type.requiresInstitution
                            ? 'Institution'
                            : 'Institution (optional)',
                      ),
                      validator: (value) =>
                          _type.requiresInstitution &&
                              (value == null || value.trim().isEmpty)
                          ? 'Enter where this account is held.'
                          : null,
                    ),
                ],
                if (_type.hasIdentifier) ...[
                  gap,
                  TextFormField(
                    controller: _identifier,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.next,
                    inputFormatters: [
                      FilteringTextInputFormatter.digitsOnly,
                      LengthLimitingTextInputFormatter(4),
                    ],
                    decoration: const InputDecoration(
                      labelText: 'Last 4 digits (optional)',
                    ),
                  ),
                ],
                if (_isEditing && !_type.isLiability) ...[
                  gap,
                  InputDecorator(
                    decoration: const InputDecoration(labelText: 'Currency'),
                    child: Text(_currency),
                  ),
                ],
                if (!_isEditing) ...[
                  gap,
                  TungaDropdownField<String>(
                    label: 'Currency',
                    menuController: _currencyMenu,
                    value: _currency,
                    entries: {
                      for (final currency in supportedCurrencies)
                        currency.code: '${currency.code} · ${currency.name}',
                    },
                    onSelected: (value) {
                      if (value != null) setState(() => _currency = value);
                    },
                  ),
                  gap,
                  TextFormField(
                    controller: _opening,
                    keyboardType: const TextInputType.numberWithOptions(
                      signed: true,
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: _type.isLiability
                          ? 'Amount owed'
                          : 'Opening balance',
                      prefixText: '$_currency ',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) {
                        return _type.isLiability
                            ? 'Enter what you owe today, or 0 if nothing.'
                            : 'Enter what this account holds today, or 0 if it\'s empty.';
                      }
                      return parseAmount(
                                text,
                                _currency,
                                allowNegative: true,
                              ) ==
                              null
                          ? 'Enter a valid amount in $_currency.'
                          : null;
                    },
                  ),
                ],
                if (_hasLimit) ...[
                  gap,
                  TextFormField(
                    controller: _limit,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: 'Credit limit (optional)',
                      prefixText: '$_currency ',
                    ),
                    validator: (value) {
                      final text = value?.trim() ?? '';
                      if (text.isEmpty) return null;
                      final amount = parseAmount(text, _currency);
                      return amount == null || amount <= 0
                          ? 'Enter a valid amount in $_currency.'
                          : null;
                    },
                  ),
                ],
                gap,
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Count in net worth'),
                  value: _countsInNetWorth,
                  onChanged: (value) =>
                      setState(() => _countsInNetWorth = value),
                ),
                const SizedBox(height: TungaSpacing.screen),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_isEditing ? 'Save changes' : 'Add account'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
