import 'package:flutter/material.dart';

import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../theme/ranga_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.appLock,
    required this.appTheme,
  });

  final AppLock appLock;
  final AppTheme appTheme;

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
                listenable: Listenable.merge([widget.appLock, widget.appTheme]),
                builder: (context, _) => Column(
                  children: [
                    SwitchListTile(
                      secondary: Icon(
                        Icons.fingerprint,
                        color: RangaColors.primary,
                      ),
                      title: const Text('Fingerprint'),
                      value: widget.appLock.isEnabled,
                      onChanged: _isChanging ? null : _change,
                    ),
                    const Divider(),
                    SwitchListTile(
                      secondary: Icon(
                        Icons.dark_mode_outlined,
                        color: RangaColors.primary,
                      ),
                      title: const Text('Dark mode'),
                      value: widget.appTheme.isDark,
                      onChanged: widget.appTheme.setDark,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
