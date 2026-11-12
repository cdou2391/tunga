import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';
import 'app_lock.dart';
import 'screen_privacy.dart';

/// Covers the whole app while it's locked. The app stays alive underneath, so
/// unlocking returns to exactly where the person was. While the lock is on,
/// the screen is also kept out of the app switcher and screenshots.
class AppLockGate extends StatefulWidget {
  const AppLockGate({
    super.key,
    required this.lock,
    this.screen = const AndroidScreenPrivacy(),
    required this.child,
  });

  final AppLock lock;
  final ScreenPrivacy screen;
  final Widget child;

  @override
  State<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends State<AppLockGate> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.lock.addListener(_followLock);
    widget.lock.load();
  }

  @override
  void dispose() {
    widget.lock.removeListener(_followLock);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  bool? _isHidden;

  /// Hides the screen whenever the lock is on, and shows it when it's off.
  Future<void> _followLock() async {
    final lock = widget.lock;
    if (!lock.isLoaded || lock.isEnabled == _isHidden) return;
    _isHidden = lock.isEnabled;
    try {
      await widget.screen.setHidden(lock.isEnabled);
    } on Exception {
      // The lock still covers the app; only the preview would show.
      _isHidden = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        widget.lock.didLeave();
      case AppLifecycleState.resumed:
        widget.lock.didReturn();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.lock,
      child: widget.child,
      builder: (context, child) {
        final lock = widget.lock;
        final isCovered = !lock.isLoaded || lock.isLocked;
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(offstage: isCovered, child: child),
            if (!lock.isLoaded)
              ColoredBox(color: RangaColors.background)
            else if (lock.isLocked)
              _LockScreen(onUnlock: lock.unlock),
          ],
        );
      },
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(RangaSpacing.screen),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.fingerprint, size: 64, color: RangaColors.primary),
                const SizedBox(height: RangaSpacing.screen),
                Text(
                  'ranga is locked',
                  style: Theme.of(context).textTheme.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: RangaSpacing.screen),
                FilledButton(onPressed: onUnlock, child: const Text('Unlock')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
