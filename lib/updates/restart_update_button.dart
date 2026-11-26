import 'package:flutter/material.dart';

import 'app_restart.dart';
import 'app_updates.dart';

class RestartUpdateButton extends StatefulWidget {
  const RestartUpdateButton({
    super.key,
    required this.updates,
    required this.restarter,
  });
  final AppUpdates updates;
  final AppRestarter restarter;

  @override
  State<RestartUpdateButton> createState() => _RestartUpdateButtonState();
}

class _RestartUpdateButtonState extends State<RestartUpdateButton> {
  bool _restarting = false;

  Future<void> _restart() async {
    if (_restarting) return;
    setState(() => _restarting = true);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('Restart to apply update?'),
        content: const Text(
          'tunga will close and reopen. Your saved accounts, '
          'transactions and settings will stay in place. Finish any unsaved entries first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restart now'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (confirmed != true ||
        widget.updates.state != AppUpdateState.restartRequired) {
      setState(() => _restarting = false);
      return;
    }
    try {
      await widget.restarter.restart();
    } on Exception {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Couldn’t restart tunga. Please close and reopen it.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _restarting = false);
    }
  }

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    onPressed: _restarting ? null : _restart,
    icon: const Icon(Icons.restart_alt),
    label: Text(_restarting ? 'Restarting…' : 'Restart to apply'),
  );
}
