import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../theme/ranga_theme.dart';
import 'app_updates.dart';

Future<String> _installedVersion() async {
  final info = await PackageInfo.fromPlatform();
  return '${info.version}+${info.buildNumber}';
}

class AppUpdatesScreen extends StatefulWidget {
  const AppUpdatesScreen({
    super.key,
    this.updater,
    this.readVersion = _installedVersion,
  });

  final ShorebirdUpdater? updater;
  final Future<String> Function() readVersion;

  @override
  State<AppUpdatesScreen> createState() => _AppUpdatesScreenState();
}

class _AppUpdatesScreenState extends State<AppUpdatesScreen> {
  late final _updates = AppUpdates(widget.updater ?? ShorebirdUpdater());
  String? _version;

  @override
  void initState() {
    super.initState();
    _loadVersion();
    _updates.check();
  }

  Future<void> _loadVersion() async {
    try {
      final version = await widget.readVersion();
      if (mounted) setState(() => _version = version);
    } on Exception {
      // Checking for patches does not depend on reading the package version.
    }
  }

  @override
  void dispose() {
    _updates.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('App updates')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: _updates,
        builder: (context, _) {
          final state = _updates.state;
          final ready = state == AppUpdateState.restartRequired;
          final title = switch (state) {
            AppUpdateState.checking => 'Checking for updates',
            AppUpdateState.downloading => 'Downloading update',
            AppUpdateState.upToDate => 'No new update found',
            AppUpdateState.restartRequired => 'Ready to restart',
            AppUpdateState.retry => 'Update in progress',
            AppUpdateState.unavailable => 'Updates unavailable',
            AppUpdateState.failed => 'Couldn’t update Ranga',
          };
          final message = switch (state) {
            AppUpdateState.checking =>
              'Looking for the latest improvements for this version of Ranga.',
            AppUpdateState.downloading => 'Keep Ranga open while the update downloads. This may take a moment.',
            AppUpdateState.upToDate =>
              'No new update was found for your installed version.',
            AppUpdateState.restartRequired =>
              'An update is ready. Restart Ranga to apply it.',
            AppUpdateState.retry =>
              'An update is still being prepared. Check again shortly.',
            AppUpdateState.unavailable => 'This installation does not support in-app updates. Use an official Ranga release.',
            AppUpdateState.failed => _updates.error!,
          };
          final icon = switch (state) {
            AppUpdateState.restartRequired => Icons.restart_alt,
            AppUpdateState.upToDate => Icons.check_circle_outline,
            AppUpdateState.failed => Icons.error_outline,
            AppUpdateState.unavailable => Icons.info_outline,
            _ => Icons.system_update_alt,
          };
          return ListView(
            padding: const EdgeInsets.all(RangaSpacing.screen),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(RangaSpacing.screen),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Icon(
                        icon,
                        size: 48,
                        color: state == AppUpdateState.failed
                            ? RangaColors.error
                            : RangaColors.primary,
                      ),
                      const SizedBox(height: RangaSpacing.screen),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          title,
                          style: Theme.of(context).textTheme.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: RangaSpacing.base),
                      Text(message, textAlign: TextAlign.center),
                      if (_updates.busy) ...[
                        const SizedBox(height: RangaSpacing.screen),
                        const LinearProgressIndicator(),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: RangaSpacing.screen),
              if (_version != null)
                Text(
                  'Installed version $_version',
                  textAlign: TextAlign.center,
                ),
              if (_updates.currentPatch case final patch?)
                Text('Patch $patch installed', textAlign: TextAlign.center),
              if (ready) ...[
                const SizedBox(height: RangaSpacing.screen),
                const Text(
                  'How to restart',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: RangaSpacing.base),
                const Text(
                  '1. Open Android Settings, then Apps and Ranga.\n'
                  '2. Tap Force stop.\n'
                  '3. Open Ranga again.\n\n'
                  'Your accounts and transactions will stay in place.',
                ),
              ],
              const SizedBox(height: RangaSpacing.screen),
              FilledButton.icon(
                onPressed: _updates.busy ? null : _updates.check,
                icon: const Icon(Icons.refresh),
                label: Text(_updates.busy ? 'Please wait' : 'Check again'),
              ),
            ],
          );
        },
      ),
    ),
  );
}
