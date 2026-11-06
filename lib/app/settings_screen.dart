import 'package:flutter/material.dart';

import '../payments/provider_messages.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../theme/ranga_theme.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.appLock,
    required this.appTheme,
    this.messages = const AndroidProviderMessages(),
  });

  final AppLock appLock;
  final AppTheme appTheme;
  final ProviderMessages messages;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  bool _isChanging = false;
  bool _readsMessages = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadMessageAccess();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// The choice is made in the phone's settings, so it's read on coming back.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _loadMessageAccess();
  }

  Future<void> _loadMessageAccess() async {
    bool isEnabled;
    try {
      isEnabled = await widget.messages.isEnabled();
    } on Exception {
      isEnabled = false;
    }
    if (mounted) setState(() => _readsMessages = isEnabled);
  }

  /// Android only lets the person change this in its own settings. Turning it
  /// on says first what it gives Ranga.
  Future<void> _changeMessageAccess(bool enable) async {
    if (enable) {
      final agreed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Read MTN and BK messages?'),
          content: const Text(
            'Ranga will read MTN\'s and BK\'s messages about money from your '
            'notifications, to confirm payments and update your balances. It '
            'ignores everything else, and nothing leaves your phone.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Not now'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Continue'),
            ),
          ],
        ),
      );
      if (agreed != true) return;
    }
    try {
      await widget.messages.openSettings();
    } on Exception {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Couldn\'t open your phone\'s settings.')),
      );
    }
  }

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
                    const Divider(),
                    SwitchListTile(
                      secondary: Icon(
                        Icons.sms_outlined,
                        color: RangaColors.primary,
                      ),
                      title: const Text('Read MTN and BK messages'),
                      value: _readsMessages,
                      onChanged: _changeMessageAccess,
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
