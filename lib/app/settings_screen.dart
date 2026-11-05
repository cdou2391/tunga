import 'package:flutter/material.dart';

import '../security/app_lock.dart';
import '../theme/ranga_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.appLock});

  final AppLock appLock;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  bool _isChanging = false;

  Future<void> _change(bool enabled) async {
    if (_isChanging) return;
    setState(() => _isChanging = true);
    final messenger = ScaffoldMessenger.of(context);
    final result = await widget.appLock.setEnabled(enabled);
    final message = switch (result) {
      AppLockChange.noFingerprint =>
        'Add a fingerprint in your phone\'s settings first.',
      AppLockChange.notSaved => 'Couldn\'t save that. Try again.',
      AppLockChange.changed || AppLockChange.refused => null,
    };
    if (message != null) {
      messenger.showSnackBar(SnackBar(content: Text(message)));
    }
    if (mounted) setState(() => _isChanging = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Settings',
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(RangaSpacing.screen),
          children: [
            Card(
              clipBehavior: Clip.antiAlias,
              child: ListenableBuilder(
                listenable: widget.appLock,
                builder: (context, _) => SwitchListTile(
                  secondary: const Icon(
                    Icons.fingerprint,
                    color: RangaColors.primary,
                  ),
                  title: const Text('Fingerprint'),
                  value: widget.appLock.isEnabled,
                  onChanged: _isChanging ? null : _change,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
