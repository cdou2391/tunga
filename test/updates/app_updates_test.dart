import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/updates/app_updates.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../support/fake_updater.dart';

void main() {
  late FakeUpdater updater;
  late AppUpdates updates;

  setUp(() {
    updater = FakeUpdater();
    updates = AppUpdates(updater);
  });
  tearDown(() => updates.dispose());

  test('checks only stable and reads the installed patch', () async {
    await updates.check();
    expect(updates.state, AppUpdateState.upToDate);
    expect(updates.currentPatch, 1);
    expect(updater.tracks, everyElement('stable'));
    expect(updates.busy, isFalse);
  });

  test(
    'a pending background download needs only a restart, even offline',
    () async {
      updater.next = const Patch(number: 2);
      updater.checkError = Exception('offline');
      await updates.check();
      expect(updates.state, AppUpdateState.restartRequired);
      expect(updater.checks, 0);
      expect(updater.downloads, 0);
      expect(updates.currentPatch, 1);
    },
  );

  test('a rollback to the base release also requires a restart', () async {
    updater.next = null;
    await updates.check();
    expect(updates.state, AppUpdateState.restartRequired);
    expect(updater.downloads, 0);
  });

  test('a newly detected rollback is read before asking for restart', () async {
    updater.status = UpdateStatus.restartRequired;
    updater.rollsBackOnCheck = true;
    await updates.check();
    expect(updates.state, AppUpdateState.restartRequired);
    expect(updater.downloads, 0);
  });

  test(
    'downloads an available patch and verifies it is ready on disk',
    () async {
      updater.status = UpdateStatus.outdated;
      final states = <AppUpdateState>[];
      updates.addListener(() => states.add(updates.state));
      await updates.check();
      expect(
        states,
        containsAllInOrder([
          AppUpdateState.checking,
          AppUpdateState.downloading,
          AppUpdateState.restartRequired,
        ]),
      );
      expect(updater.downloads, 1);
      expect(updates.currentPatch, 1);
    },
  );

  test('does not call an unfinished automatic download ready', () async {
    updater.status = UpdateStatus.outdated;
    updater.finishesDownload = false;
    await updates.check();
    expect(updates.state, AppUpdateState.retry);
    expect(updater.downloads, 1);
    updater.next = const Patch(number: 2);
    await updates.check();
    expect(updates.state, AppUpdateState.restartRequired);
    expect(updater.downloads, 1);
  });

  test('an offline check is not reported as up to date', () async {
    // The native check API reports upToDate on a network failure.
    updater.status = UpdateStatus.upToDate;
    updater.updateError = const UpdateException(
      message: 'private diagnostic',
      reason: UpdateFailureReason.unknown,
    );
    await updates.check();
    expect(updates.state, AppUpdateState.failed);
    expect(updates.error, contains('connection'));
    expect(updates.error, isNot(contains('private diagnostic')));
    updater.updateError = null;
    await updates.check();
    expect(updates.state, AppUpdateState.upToDate);
    expect(updates.error, isNull);
  });

  test('install failure is explained without asking for a restart', () async {
    updater.status = UpdateStatus.outdated;
    updater.updateError = const UpdateException(
      message: 'bad patch',
      reason: UpdateFailureReason.installFailed,
    );
    await updates.check();
    expect(updates.state, AppUpdateState.failed);
    expect(updates.error, contains('prepare'));
  });

  test('unavailable builds make no network requests', () async {
    updater.isAvailable = false;
    await updates.check();
    expect(updates.state, AppUpdateState.unavailable);
    expect(updater.checks, 0);
    expect(updater.downloads, 0);
  });

  test('failed metadata read clears the busy state for retry', () async {
    updater.readError = const ReadPatchException(message: 'unreadable');
    await updates.check();
    expect(updates.state, AppUpdateState.failed);
    expect(updates.busy, isFalse);
    updater.readError = null;
    await updates.check();
    expect(updates.state, AppUpdateState.upToDate);
  });

  test('double taps do not start parallel checks or downloads', () async {
    updater.status = UpdateStatus.outdated;
    updater.updateGate = Completer<void>();
    final operation = updates.check();
    while (updater.downloads == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    await updates.check();
    expect(updater.checks, 1);
    expect(updater.downloads, 1);
    expect(updates.busy, isTrue);
    updater.updateGate!.complete();
    await operation;
    expect(updates.state, AppUpdateState.restartRequired);
  });

  test('finishing a check after leaving cannot start a new download', () async {
    final other = AppUpdates(updater);
    updater.status = UpdateStatus.outdated;
    updater.checkGate = Completer<void>();
    final operation = other.check();
    while (updater.checks == 0) {
      await Future<void>.delayed(Duration.zero);
    }
    other.dispose();
    updater.checkGate!.complete();
    await operation;
    expect(updater.downloads, 0);
  });
}
