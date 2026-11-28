import 'package:flutter/material.dart';

import '../beneficiaries/beneficiary_types.dart';
import '../theme/tunga_theme.dart';
import 'user_profile.dart';

/// Who's using the app: an initial in an accent ring, the name and number,
/// and a pencil to change them, over a hairline.
class ProfileCard extends StatelessWidget {
  const ProfileCard({super.key, required this.profile, required this.onEdit});

  final UserProfile? profile;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final saved = profile;
    return Column(
      children: [
        InkWell(
          onTap: onEdit,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: TungaColors.raised,
                    shape: BoxShape.circle,
                    border: Border.all(color: TungaColors.primary),
                  ),
                  child: saved == null
                      ? Icon(Icons.person_outline, color: TungaColors.primary)
                      : Text(
                          initialsOf(saved.name),
                          style: TungaText.initials.copyWith(
                            fontSize: 20,
                            color: TungaColors.text,
                          ),
                        ),
                ),
                const SizedBox(width: TungaSpacing.screen),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        saved?.name ?? 'Add your name',
                        style: TungaText.sectionTitle.copyWith(fontSize: 20),
                      ),
                      if (saved != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          formatDestination(saved.phone),
                          style: TungaText.bodySmall,
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  onPressed: onEdit,
                  tooltip: 'Edit profile',
                  color: TungaColors.secondaryText,
                  icon: const Icon(Icons.edit_outlined),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: TungaSpacing.base),
        Divider(color: TungaColors.border),
      ],
    );
  }
}

/// Changes the name and number, and returns what was saved.
class EditProfileScreen extends StatefulWidget {
  const EditProfileScreen({super.key, required this.store, this.profile});

  final ProfileStore store;
  final UserProfile? profile;

  @override
  State<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends State<EditProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile?.name);
  late final _phone = TextEditingController(
    // As it's normally typed, rather than as it's stored.
    text: widget.profile == null
        ? null
        : '0${widget.profile!.phone.substring(3)}',
  );
  bool _isSaving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_isSaving || !_formKey.currentState!.validate()) return;
    setState(() => _isSaving = true);
    final profile = UserProfile(
      name: _name.text.trim(),
      phone: normalizeRwandaPhone(_phone.text.trim())!,
    );
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.store.save(profile);
      navigator.pop(profile);
    } on Exception {
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn\'t save that. Try again.')),
      );
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.profile == null ? 'Add your details' : 'Edit profile',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(TungaSpacing.screen),
            children: [
              TextFormField(
                controller: _name,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(labelText: 'Your name'),
                validator: (value) =>
                    (value ?? '').trim().isEmpty ? 'Enter your name.' : null,
              ),
              const SizedBox(height: TungaSpacing.screen),
              TextFormField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Phone number'),
                validator: (value) =>
                    normalizeRwandaPhone((value ?? '').trim()) == null
                    ? 'Enter a Rwandan mobile number, such as 0788 123 456.'
                    : null,
              ),
              const SizedBox(height: TungaSpacing.screen),
              FilledButton(
                onPressed: _isSaving ? null : _save,
                child: const Text('Save'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
