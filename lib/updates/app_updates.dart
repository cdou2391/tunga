import 'dart:async';
import 'dart:isolate';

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

/// Shared by the launch check and the manual checker. Neither blocks startup.
class AppUpdates extends ChangeNotifier {
  AppUpdates(this._providedUpdater);
  AppUpdates.platform() : _providedUpdater = null;

  final ShorebirdUpdater? _providedUpdater;
  // Even the SDK's availability probe calls native code. Construct it off the
  // UI isolate so an updater lock cannot hold up the first frame.
  late final Future<ShorebirdUpdater> _updater = _providedUpdater != null
      ? Future.value(_providedUpdater)
      : kIsWeb
      ? Future.value(ShorebirdUpdater())
      : Isolate.run(ShorebirdUpdater.new);
  AppUpdateState _state = AppUpdateState.checking;
  bool _busy = false;
  bool _disposed = false;
  bool _launchChecked = false;
  Timer? _pendingTimer;
  Completer<void>? _pendingTick;
  int? currentPatch;
  String? error;

  AppUpdateState get state => _state;
  bool get busy => _busy;

  /// Once for this app instance; never called on resume or by a timer.
  Future<void> checkOnLaunch() async {
    if (_launchChecked || _disposed) return;
    _launchChecked = true;
    await check();
    if (_disposed || _state != AppUpdateState.retry) return;
    // The engine may already be downloading this launch's patch. Observe only
    // local metadata for up to a minute; never poll the network or on resume.
    for (var attempt = 0; attempt < 60 && !_disposed; attempt++) {
      final tick = _pendingTick = Completer<void>();
      _pendingTimer = Timer(const Duration(seconds: 1), () {
        _pendingTimer = null;
        _pendingTick = null;
        tick.complete();
      });
      await tick.future;
      if (_disposed || _state == AppUpdateState.restartRequired) return;
      try {
        if (await _readPending()) {
          _set(AppUpdateState.restartRequired);
          return;
        }
      } on Exception {
        return;
      }
    }
  }

  Future<bool> _readPending() async {
    final updater = await _updater;
    final current = await updater.readCurrentPatch();
    final next = await updater.readNextPatch();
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
      final updater = await _updater;
      if (_disposed) return;
      if (!updater.isAvailable) {
        _set(AppUpdateState.unavailable);
        return;
      }
      if (await _readPending()) {
        _set(AppUpdateState.restartRequired);
        return;
      }
      if (_disposed) return;
      final status = await updater.checkForUpdate(track: UpdateTrack.stable);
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
      await updater.update(track: UpdateTrack.stable);
      if (_disposed) return;
      if (await _readPending()) {
        _set(AppUpdateState.restartRequired);
        return;
      }
      // update() may return while an automatic download is still running.
      // Never promise a restart will apply an update until it exists on disk.
      final latest = await updater.checkForUpdate(track: UpdateTrack.stable);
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
    } on ParallelWaitError {
      // The SDK reads both patch numbers with the record .wait extension.
      // It wraps metadata failures in an Error rather than an Exception.
      _fail('Couldn’t read the update status. Please try again.');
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
    _pendingTimer?.cancel();
    _pendingTick?.complete();
    super.dispose();
  }
}
