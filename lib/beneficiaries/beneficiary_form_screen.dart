import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../accounts/account_labels.dart';
import '../contacts/contact_picker.dart';
import '../ledger/ledger.dart';
import '../theme/tunga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/provider_logo.dart';
import '../widgets/tunga_dropdown_field.dart';
import 'beneficiary_types.dart';

/// Adds a beneficiary, or edits or archives an existing one.
class BeneficiaryFormScreen extends StatefulWidget {
  const BeneficiaryFormScreen({
    super.key,
    required this.ledger,
    this.beneficiary,
    this.startName,
    this.startPhone,
    this.startMerchantCode,
    this.startBankAccount,
    this.contacts = const AndroidContactPicker(),
  });

  /// Adding someone paid at [identifier], of [kind], as [name].
  factory BeneficiaryFormScreen.paid({
    Key? key,
    required Ledger ledger,
    required DestinationKind kind,
    required String identifier,
    String? name,
  }) => BeneficiaryFormScreen(
    key: key,
    ledger: ledger,
    startName: name,
    startPhone: kind == DestinationKind.phone ? identifier : null,
    startMerchantCode: kind == DestinationKind.merchantCode ? identifier : null,
    startBankAccount: kind == DestinationKind.bankAccount ? identifier : null,
  );

  final Ledger ledger;

  /// The beneficiary being edited, or null when adding one.
  final Beneficiary? beneficiary;

  /// What a new one starts with, such as someone just paid. The phone is in
  /// its stored form.
  final String? startName;
  final String? startPhone;

  /// A merchant code to start with, for a business paid often.
  final String? startMerchantCode;

  /// A bank account number to start with. Its bank is chosen in the form,
  /// since texts and payments don't always say which.
  final String? startBankAccount;

  /// Where a name and number can be picked from.
  final ContactPicker contacts;

  @override
  State<BeneficiaryFormScreen> createState() => _BeneficiaryFormScreenState();
}

class _BeneficiaryFormScreenState extends State<BeneficiaryFormScreen>
    with _DestinationEditing<BeneficiaryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _typeMenu = MenuController();
  late final _name = TextEditingController(
    text: widget.beneficiary?.displayName ?? widget.startName,
  );
  late final _nickname = TextEditingController(
    text: widget.beneficiary?.nickname,
  );
  late final _note = TextEditingController(text: widget.beneficiary?.note);
  late PartyType _partyType =
      widget.beneficiary?.partyType ??
      (widget.startMerchantCode == null
          ? PartyType.person
          : PartyType.business);
  bool _saving = false;

  bool get _isEditing => widget.beneficiary != null;

  /// With several destinations, each is changed from the details screen.
  bool get _showsDestination =>
      (widget.beneficiary?.destinations.length ?? 0) < 2;

  @override
  DestinationKind? get _startKind =>
      widget.beneficiary?.kind ??
      (widget.startMerchantCode != null
          ? DestinationKind.merchantCode
          : widget.startBankAccount != null
          ? DestinationKind.bankAccount
          : widget.startPhone == null
          ? null
          : DestinationKind.phone);

  @override
  String? get _startProvider =>
      widget.beneficiary?.provider ??
      (widget.startBankAccount != null
          ? bankProviders.first
          : widget.startPhone == null
          ? null
          : providerForPhone(widget.startPhone!));

  @override
  String? get _startText =>
      widget.beneficiary?.displayDestination ??
      widget.startMerchantCode ??
      widget.startBankAccount ??
      (widget.startPhone == null
          ? null
          : formatDestination(widget.startPhone!));

  /// Fills in the name and number from one of the phone's contacts.
  Future<void> _pickContact() async {
    final messenger = ScaffoldMessenger.of(context);
    void tell(String message) =>
        messenger.showSnackBar(SnackBar(content: Text(message)));
    final PickedContact? picked;
    try {
      picked = await widget.contacts.pick();
    } on PlatformException {
      tell("Couldn't open contacts.");
      return;
    }
    if (picked == null || !mounted) return;
    final phone = normalizeRwandaPhone(picked.number);
    if (phone == null) {
      tell('Choose a Rwandan mobile number.');
      return;
    }
    setState(() {
      if (picked!.name case final name?) _name.text = name;
      _kind = DestinationKind.phone;
      _provider = providerForPhone(phone) ?? supportedPaymentProvider;
      _identifier.text = formatDestination(phone);
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _identifier.dispose();
    _nickname.dispose();
    _note.dispose();
    super.dispose();
  }

  /// Things worth a second look that don't stop the person saving.
  List<String> _warnings() {
    final book = widget.ledger.beneficiaries;
    return [
      ?_providerMismatch(),
      for (final other in book.likelyDuplicates(
        name: _name.text,
        kind: _kind,
        identifier: _identifier.text,
        exceptId: widget.beneficiary?.id,
      ))
        'You already have ${other.displayName}, '
            '${other.destinationLabel}${other.isArchived ? ' (archived)' : ''}.',
    ];
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final warnings = _warnings();
    if (warnings.isNotEmpty && !await _confirmWarnings(warnings)) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    if (!mounted) return;
    final book = widget.ledger.beneficiaries;
    try {
      final beneficiary = widget.beneficiary;
      final String id;
      if (beneficiary == null) {
        id = book.add(
          name: _name.text,
          partyType: _partyType,
          kind: _kind,
          provider: _provider,
          identifier: _identifier.text,
          nickname: _nickname.text,
          note: _note.text,
        );
      } else {
        id = beneficiary.id;
        book.update(
          id: beneficiary.id,
          name: _name.text,
          partyType: _partyType,
          kind: _kind,
          provider: _provider,
          identifier: _identifier.text,
          nickname: _nickname.text,
          note: _note.text,
        );
      }
      _tellLinked(context, book.linkTransactions(id));
      Navigator.of(context).pop(true);
    } on BeneficiaryException catch (error) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  Future<bool> _confirmWarnings(List<String> warnings) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Save anyway?'),
        content: Text(warnings.join('\n\n')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Go back'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Save anyway'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _archive() async {
    final beneficiary = widget.beneficiary!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Archive ${beneficiary.displayName}?'),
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
    widget.ledger.beneficiaries.archive(beneficiary.id);
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: TungaSpacing.screen);
    return MenuBackGuard(
      menus: [_typeMenu, _providerMenu, _kindMenu],
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isEditing ? 'Edit beneficiary' : 'Add beneficiary'),
          actions: [
            if (_isEditing)
              IconButton(
                tooltip: 'Archive beneficiary',
                icon: const Icon(Icons.archive_outlined),
                onPressed: _archive,
              ),
          ],
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                if (!_isEditing) ...[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _pickContact,
                      icon: const Icon(Icons.contacts_outlined),
                      label: const Text('From contacts'),
                    ),
                  ),
                  const SizedBox(height: TungaSpacing.base),
                ],
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a name.'
                      : null,
                ),
                gap,
                TungaDropdownField<PartyType>(
                  label: 'Type',
                  menuController: _typeMenu,
                  value: _partyType,
                  entries: {
                    for (final type in PartyType.values) type: type.label,
                  },
                  onSelected: (value) {
                    if (value != null) setState(() => _partyType = value);
                  },
                ),
                gap,
                if (_showsDestination) ...[..._destinationFields(), gap],
                TextFormField(
                  controller: _nickname,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Nickname (optional)',
                  ),
                ),
                gap,
                TextFormField(
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                ),
                const SizedBox(height: TungaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_isEditing ? 'Save changes' : 'Add beneficiary'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Choosing where to pay someone: a provider, what to pay them by, and the
/// number. A bank is paid into an account, and a wallet by phone or merchant
/// code, so choosing one of these keeps the other possible.
mixin _DestinationEditing<T extends StatefulWidget> on State<T> {
  DestinationKind? get _startKind;
  String? get _startProvider;
  String? get _startText;

  final _providerMenu = MenuController();
  final _kindMenu = MenuController();
  late final _identifier = TextEditingController(text: _startText);
  late DestinationKind _kind = _startKind ?? DestinationKind.phone;
  late String _provider = _startProvider ?? supportedPaymentProvider;

  void _chooseProvider(String provider) {
    final isBank = bankProviders.contains(provider);
    setState(() {
      _provider = provider;
      if (isBank != (_kind == DestinationKind.bankAccount)) {
        _changeKind(
          isBank ? DestinationKind.bankAccount : DestinationKind.phone,
        );
      }
    });
  }

  void _chooseKind(DestinationKind kind) {
    if (kind == _kind) return;
    setState(() {
      _changeKind(kind);
      final isBankAccount = kind == DestinationKind.bankAccount;
      if (isBankAccount != bankProviders.contains(_provider)) {
        _provider = isBankAccount
            ? bankProviders.first
            : supportedPaymentProvider;
      }
    });
  }

  /// What was typed was for the other kind, so it doesn't carry over.
  void _changeKind(DestinationKind kind) {
    _kind = kind;
    _identifier.clear();
  }

  /// A warning if the number looks like it's with another provider.
  String? _providerMismatch() {
    final destination = normalizeDestination(_kind, _identifier.text);
    final expected = _kind == DestinationKind.phone && destination != null
        ? providerForPhone(destination)
        : null;
    return expected != null && expected != _provider
        ? 'This number looks like $expected, not $_provider.'
        : null;
  }

  List<Widget> _destinationFields() {
    const gap = SizedBox(height: TungaSpacing.screen);
    return [
      TungaDropdownField<String>(
        label: 'Provider',
        menuController: _providerMenu,
        value: _provider,
        entries: {
          for (final provider in {
            ...mobileWalletProviders,
            ...bankProviders,
            _provider,
          })
            provider: provider,
        },
        logos: providerLogos([...mobileWalletProviders, ...bankProviders]),
        onSelected: (value) {
          if (value != null) _chooseProvider(value);
        },
      ),
      gap,
      TungaDropdownField<DestinationKind>(
        label: 'Pay to',
        menuController: _kindMenu,
        value: _kind,
        entries: {
          for (final kind in DestinationKind.forBeneficiaries) kind: kind.label,
        },
        onSelected: (value) {
          if (value != null) _chooseKind(value);
        },
      ),
      gap,
      TextFormField(
        // The keyboard and rules change with the kind.
        key: ValueKey(_kind),
        controller: _identifier,
        keyboardType: _kind == DestinationKind.phone
            ? TextInputType.phone
            : TextInputType.number,
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          labelText: _kind == DestinationKind.bankAccount
              ? 'Account number'
              : _kind.label,
        ),
        validator: (value) => normalizeDestination(_kind, value ?? '') == null
            ? switch (_kind) {
                DestinationKind.phone =>
                  'Enter a Rwandan mobile number, such as 0788 123 456.',
                DestinationKind.bankAccount =>
                  'Enter the account number, using digits only.',
                DestinationKind.merchantCode =>
                  'Enter the code, using digits only.',
                DestinationKind.airtime || DestinationKind.tax => null,
              }
            : null,
      ),
    ];
  }
}

/// Adds, changes, or removes one place to pay a beneficiary.
class BeneficiaryDestinationScreen extends StatefulWidget {
  const BeneficiaryDestinationScreen({
    super.key,
    required this.ledger,
    required this.beneficiary,
    this.destination,
    this.contacts = const AndroidContactPicker(),
  });

  final Ledger ledger;
  final Beneficiary beneficiary;

  /// Where a number can be picked from.
  final ContactPicker contacts;

  /// The one being changed, or null when adding one.
  final BeneficiaryDestination? destination;

  @override
  State<BeneficiaryDestinationScreen> createState() =>
      _BeneficiaryDestinationScreenState();
}

class _BeneficiaryDestinationScreenState
    extends State<BeneficiaryDestinationScreen>
    with _DestinationEditing<BeneficiaryDestinationScreen> {
  final _formKey = GlobalKey<FormState>();

  @override
  DestinationKind? get _startKind => widget.destination?.kind;

  @override
  String? get _startProvider => widget.destination?.provider;

  @override
  String? get _startText => widget.destination?.displayDestination;

  @override
  void dispose() {
    _identifier.dispose();
    super.dispose();
  }

  void _showError(BeneficiaryException error) => _tell(error.message);

  void _tell(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  /// Fills in a number from the phone's contacts, as long as it isn't one
  /// already saved, for this beneficiary or anyone else.
  Future<void> _pickContact() async {
    final PickedContact? picked;
    try {
      picked = await widget.contacts.pick();
    } on PlatformException {
      if (mounted) _tell("Couldn't open contacts.");
      return;
    }
    if (picked == null || !mounted) return;
    final phone = normalizeRwandaPhone(picked.number);
    if (phone == null) {
      _tell('Choose a Rwandan mobile number.');
      return;
    }
    final owner = widget.ledger.beneficiaries.withPhone(phone);
    if (owner != null) {
      _tell(
        owner.id == widget.beneficiary.id
            ? '${owner.displayName} already has this number.'
            : 'This number is already saved for ${owner.displayName}.',
      );
      return;
    }
    setState(() {
      _kind = DestinationKind.phone;
      _provider = providerForPhone(phone) ?? supportedPaymentProvider;
      _identifier.text = formatDestination(phone);
    });
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final warning = _providerMismatch();
    if (warning != null) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Save anyway?'),
          content: Text(warning),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Go back'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Save anyway'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    final book = widget.ledger.beneficiaries;
    final destination = widget.destination;
    try {
      if (destination == null) {
        book.addDestination(
          beneficiaryId: widget.beneficiary.id,
          kind: _kind,
          provider: _provider,
          identifier: _identifier.text,
        );
      } else {
        book.updateDestination(
          destinationId: destination.id,
          kind: _kind,
          provider: _provider,
          identifier: _identifier.text,
        );
      }
      _tellLinked(context, book.linkTransactions(widget.beneficiary.id));
      Navigator.of(context).pop();
    } on BeneficiaryException catch (error) {
      _showError(error);
    }
  }

  Future<void> _remove() async {
    final destination = widget.destination!;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${destination.displayDestination}?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      widget.ledger.beneficiaries.removeDestination(destination.id);
      Navigator.of(context).pop();
    } on BeneficiaryException catch (error) {
      _showError(error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.destination != null;
    return MenuBackGuard(
      menus: [_providerMenu, _kindMenu],
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            isEditing ? 'Edit' : 'Add to ${widget.beneficiary.displayName}',
          ),
          actions: [
            if (isEditing && widget.beneficiary.destinations.length > 1)
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline),
                onPressed: _remove,
              ),
          ],
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                if (!isEditing) ...[
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton.icon(
                      onPressed: _pickContact,
                      icon: const Icon(Icons.contacts_outlined),
                      label: const Text('From contacts'),
                    ),
                  ),
                  const SizedBox(height: TungaSpacing.base),
                ],
                ..._destinationFields(),
                const SizedBox(height: TungaSpacing.screen * 1.5),
                FilledButton(onPressed: _save, child: const Text('Save')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Says how many past transactions saving linked, if any.
void _tellLinked(BuildContext context, int linked) {
  if (linked == 0) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        linked == 1 ? '1 transaction linked' : '$linked transactions linked',
      ),
    ),
  );
}
