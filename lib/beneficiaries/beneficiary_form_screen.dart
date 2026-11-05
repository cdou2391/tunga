import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../ledger/ledger.dart';
import '../theme/ranga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/ranga_dropdown_field.dart';
import 'beneficiary_types.dart';

/// Adds a beneficiary, or edits or archives an existing one.
class BeneficiaryFormScreen extends StatefulWidget {
  const BeneficiaryFormScreen({
    super.key,
    required this.ledger,
    this.beneficiary,
  });

  final Ledger ledger;

  /// The beneficiary being edited, or null when adding one.
  final Beneficiary? beneficiary;

  @override
  State<BeneficiaryFormScreen> createState() => _BeneficiaryFormScreenState();
}

class _BeneficiaryFormScreenState extends State<BeneficiaryFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _typeMenu = MenuController();
  final _providerMenu = MenuController();
  final _kindMenu = MenuController();
  late final _name = TextEditingController(
    text: widget.beneficiary?.displayName,
  );
  late final _identifier = TextEditingController(
    text: widget.beneficiary == null
        ? null
        : formatDestination(widget.beneficiary!.identifier),
  );
  late final _nickname = TextEditingController(
    text: widget.beneficiary?.nickname,
  );
  late final _note = TextEditingController(text: widget.beneficiary?.note);
  late PartyType _partyType = widget.beneficiary?.partyType ?? PartyType.person;
  late DestinationKind _kind =
      widget.beneficiary?.kind ?? DestinationKind.phone;
  late String _provider =
      widget.beneficiary?.provider ?? supportedPaymentProvider;
  bool _saving = false;

  bool get _isEditing => widget.beneficiary != null;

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
    final destination = normalizeDestination(_kind, _identifier.text);
    final expected = _kind == DestinationKind.phone && destination != null
        ? providerForPhone(destination)
        : null;
    return [
      if (expected != null && expected != _provider)
        'This number looks like $expected, not $_provider.',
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
      if (beneficiary == null) {
        book.add(
          name: _name.text,
          partyType: _partyType,
          kind: _kind,
          provider: _provider,
          identifier: _identifier.text,
          nickname: _nickname.text,
          note: _note.text,
        );
      } else {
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
        content: const Text(
          'They leave your list. Past payments still show who they went to, '
          'and you can restore them later.',
        ),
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
    const gap = SizedBox(height: RangaSpacing.screen);
    final isPhone = _kind == DestinationKind.phone;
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
              padding: const EdgeInsets.all(RangaSpacing.screen),
              children: [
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
                RangaDropdownField<PartyType>(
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
                RangaDropdownField<String>(
                  label: 'Provider',
                  menuController: _providerMenu,
                  value: _provider,
                  entries: {
                    for (final provider in mobileWalletProviders)
                      provider: provider,
                  },
                  onSelected: (value) {
                    if (value != null) setState(() => _provider = value);
                  },
                ),
                gap,
                RangaDropdownField<DestinationKind>(
                  label: 'Pay to',
                  menuController: _kindMenu,
                  value: _kind,
                  entries: {
                    for (final kind in DestinationKind.values) kind: kind.label,
                  },
                  onSelected: (value) {
                    if (value != null) setState(() => _kind = value);
                  },
                ),
                gap,
                TextFormField(
                  // The keyboard and rules change with the kind.
                  key: ValueKey(_kind),
                  controller: _identifier,
                  keyboardType: isPhone
                      ? TextInputType.phone
                      : TextInputType.number,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: _kind.label),
                  validator: (value) =>
                      normalizeDestination(_kind, value ?? '') == null
                      ? isPhone
                            ? 'Enter a Rwandan mobile number, such as 0788 123 456.'
                            : 'Enter the code, using digits only.'
                      : null,
                ),
                gap,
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
                const SizedBox(height: RangaSpacing.screen * 1.5),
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
