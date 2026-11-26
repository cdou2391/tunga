import 'package:flutter/material.dart';

import '../theme/tunga_theme.dart';
import 'app_update_scope.dart';
import 'app_updates.dart';
import 'restart_update_button.dart';

/// A passive Home notice, never a startup dialog or a navigation interruption.
class AppUpdateNotice extends StatefulWidget {
  const AppUpdateNotice({super.key});

  @override
  State<AppUpdateNotice> createState() => _AppUpdateNoticeState();
}

class _AppUpdateNoticeState extends State<AppUpdateNotice> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    final scope = AppUpdateScope.maybeOf(context);
    if (scope == null || _dismissed) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: scope.updates,
      builder: (context, _) {
        if (scope.updates.state != AppUpdateState.restartRequired) {
          return const SizedBox.shrink();
        }
        return Padding(
          padding: const EdgeInsets.only(bottom: TungaSpacing.screen),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Update ready',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: TungaSpacing.base),
                  const Text(
                    'Restart whenever you’re ready to use the latest improvements.',
                  ),
                  const SizedBox(height: TungaSpacing.base),
                  RestartUpdateButton(
                    updates: scope.updates,
                    restarter: scope.restarter,
                  ),
                  TextButton(
                    onPressed: () => setState(() => _dismissed = true),
                    child: const Text('Later'),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
