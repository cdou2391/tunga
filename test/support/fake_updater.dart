import 'dart:async';

import 'package:shorebird_code_push/shorebird_code_push.dart';

class FakeUpdater implements ShorebirdUpdater {
  @override
  bool isAvailable = true;
  Patch? current = const Patch(number: 1);
  Patch? next = const Patch(number: 1);
  UpdateStatus status = UpdateStatus.upToDate;
  Exception? checkError;
  Exception? updateError;
  Exception? readError;
  Completer<void>? checkGate;
  Completer<void>? updateGate;
  bool finishesDownload = true;
  bool rollsBackOnCheck = false;
  int checks = 0;
  int downloads = 0;
  final tracks = <String>[];

  @override
  Future<Patch?> readCurrentPatch() async {
    if (readError case final error?) throw error;
    return current;
  }

  @override
  Future<Patch?> readNextPatch() async {
    if (readError case final error?) throw error;
    return next;
  }

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    checks++;
    tracks.add(track?.name ?? 'stable');
    await checkGate?.future;
    if (checkError case final error?) throw error;
    if (rollsBackOnCheck) next = null;
    return status;
  }

  @override
  Future<void> update({UpdateTrack? track}) async {
    downloads++;
    tracks.add(track?.name ?? 'stable');
    await updateGate?.future;
    if (updateError case final error?) throw error;
    if (status == UpdateStatus.outdated && finishesDownload) {
      next = const Patch(number: 2);
    }
  }
}
