import 'package:flutter/foundation.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

enum AppUpdateState {
  checking,
  downloading,
  upToDate,
  restartRequired,
  retry,
  unavailable,
  failed,
}

/// Checks only when requested. Automatic startup updates remain enabled.
class AppUpdates extends ChangeNotifier {
  AppUpdates(this._updater);

  final ShorebirdUpdater _updater;
  AppUpdateState _state = AppUpdateState.checking;
  bool _busy = false;
  bool _disposed = false;
  int? currentPatch;
  String? error;

  AppUpdateState get state => _state;
  bool get busy => _busy;

  Future<bool> _readPending() async {
    final current = await _updater.readCurrentPatch();
    final next = await _updater.readNextPatch();
    currentPatch = current?.number;
    // Includes returning to the base release after a patch rollback.
    return current?.number != next?.number;
  }

  Future<void> check() async {
    if (_busy || _disposed) return;
    _busy = true;
    error = null;
    _set(AppUpdateState.checking);
    try {
      if (!_updater.isAvailable) {
        _set(AppUpdateState.unavailable);
        return;
      }
      if (await _readPending()) {
        _set(AppUpdateState.restartRequired);
        return;
      }
      if (_disposed) return;
      final status = await _updater.checkForUpdate(track: UpdateTrack.stable);
      if (_disposed) return;
      if (status == UpdateStatus.unavailable) {
        _set(AppUpdateState.unavailable);
        return;
      }
      if (status == UpdateStatus.restartRequired) {
        _set(
          await _readPending()
              ? AppUpdateState.restartRequired
              : AppUpdateState.retry,
        );
        return;
      }
      if (status == UpdateStatus.outdated) _set(AppUpdateState.downloading);
      // checkForUpdate() can return upToDate when offline. update() reports
      // network errors, so also use it to validate an apparently empty check.
      await _updater.update(track: UpdateTrack.stable);
      if (_disposed) return;
      if (await _readPending()) {
        _set(AppUpdateState.restartRequired);
        return;
      }
      // update() may return while an automatic download is still running.
      // Never promise a restart will apply an update until it exists on disk.
      final latest = await _updater.checkForUpdate(track: UpdateTrack.stable);
      if (latest == UpdateStatus.restartRequired) {
        _set(
          await _readPending()
              ? AppUpdateState.restartRequired
              : AppUpdateState.retry,
        );
      } else {
        _set(switch (latest) {
          UpdateStatus.outdated => AppUpdateState.retry,
          UpdateStatus.unavailable => AppUpdateState.unavailable,
          _ => AppUpdateState.upToDate,
        });
      }
    } on UpdateException catch (failure) {
      if (failure.reason == UpdateFailureReason.noUpdate) {
        try {
          _set(
            await _readPending()
                ? AppUpdateState.restartRequired
                : AppUpdateState.upToDate,
          );
        } on Exception {
          _fail('Couldn’t read the update status. Please try again.');
        }
      } else {
        _fail(
          failure.reason == UpdateFailureReason.installFailed
              ? 'Couldn’t prepare the update. Please try again.'
              : 'Couldn’t download the update. Check your connection and try again.',
        );
      }
    } on Exception {
      _fail('Couldn’t check for updates. Check your connection and try again.');
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _fail(String message) {
    error = message;
    _set(AppUpdateState.failed);
  }

  void _set(AppUpdateState value) {
    _state = value;
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
