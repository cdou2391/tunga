import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tunga/backup/backup.dart';
import 'package:tunga/backup/backup_files.dart';
import 'package:tunga/backup/backup_screen.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/updates/app_restart.dart';

import '../support/test_database.dart';

const String _password = 'a long password';

class _Files implements BackupFiles {
  String? savedName;
  Uint8List? savedBytes;
  Uint8List? toOpen;

  @override
  Future<bool> save(String filename, Uint8List bytes) async {
    savedName = filename;
    savedBytes = bytes;
    return true;
  }

  @override
  Future<Uint8List?> open() async => toOpen;
}

class _Restarter implements AppRestarter {
  int restarts = 0;
  bool fails = false;
  void Function()? onRestart;

  @override
  Future<void> restart() async {
    restarts++;
    onRestart?.call();
    if (fails) throw Exception('restart unavailable');
  }
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late Directory work;
  late _Files files;
  late _Restarter restarter;
  late String stagedPath;
  late String livePath;
  late int discards;
  late int commits;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 42000,
    );
    work = Directory.systemTemp.createTempSync('tunga_backup_ui_');
    files = _Files();
    restarter = _Restarter();
    livePath = p.join(work.path, 'tunga.db');
    final live = openAppDatabase(path: livePath, keyHex: testKey);
    Ledger(live).createAccount(
      name: 'Original',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 7,
    );
    live.close();
    File(livePath).copySync(beforeRestorePath(livePath));
    stagedPath = stagedRestorePath(livePath);
    discards = 0;
    commits = 0;
  });

  tearDown(() {
    database.dispose();
    work.deleteSync(recursive: true);
  });

  Future<void> pump(
    WidgetTester tester, {
    bool canUndo = false,
    void Function()? onUndo,
    StageRestore? stage,
    CommitRestore? commit,
    DiscardRestore? discard,
    bool isRestoreOnly = false,
    Future<void> Function()? onRestoring,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: BackupScreen(
          ledger: ledger,
          isRestoreOnly: isRestoreOnly,
          onRestoring: onRestoring,
          files: files,
          restarter: restarter,
          workDirectory: () async => work,
          now: () => DateTime(2026, 11, 11, 14, 5),
          stage:
              stage ??
              (path, password) async => stageRestore(
                backupPath: path,
                password: password,
                stagedPath: stagedPath,
                keyHex: testKey,
              ),
          commit:
              commit ??
              () async {
                commits++;
                commitStagedRestore(livePath);
              },
          discard:
              discard ??
              ({bool committed = false}) async {
                discards++;
                discardStagedRestore(livePath, committed: committed);
              },
          canUndo: () async => canUndo,
          stageUndo: () async {
            onUndo?.call();
            return stageUndoRestore(livePath: livePath, keyHex: testKey);
          },
        ),
      ),
    );
  }

  /// Taps with real time running, as the backup reads and writes files.
  Future<void> tapReal(WidgetTester tester, String text) async {
    await tester.runAsync(() async {
      await tester.tap(find.text(text));
      // Until the work is done, or it stops to ask something.
      for (var i = 0; i < 200; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (i > 4 &&
            (find.byType(LinearProgressIndicator).evaluate().isEmpty ||
                find.byType(AlertDialog).evaluate().isNotEmpty)) {
          break;
        }
      }
    });
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> pumpUntil(WidgetTester tester, bool Function() done) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && !done(); i++) {
        await tester.pump(const Duration(milliseconds: 20));
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
    });
    expect(
      done(),
      isTrue,
      reason: 'The asynchronous restore step did not finish',
    );
  }

  Future<void> makeBackup(WidgetTester tester) async {
    await tester.tap(find.text('Save backup'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      _password,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm password'),
      _password,
    );
    await tapReal(tester, 'Save');
  }

  testWidgets('the last restore can be undone, then it restarts', (
    tester,
  ) async {
    var undos = 0;
    await pump(tester, canUndo: true, onUndo: () => undos++);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Undo last restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(undos, 1);
    expect(commits, 1);
    expect(restarter.restarts, 1);
  });

  testWidgets('with nothing to undo, it isn\'t offered', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();

    expect(find.text('Undo last restore'), findsNothing);
  });

  testWidgets('saves an encrypted backup', (tester) async {
    await pump(tester);
    await makeBackup(tester);

    expect(files.savedName, 'tunga-backup-202611111405.tunga');
    expect(files.savedBytes, isNotEmpty);
    expect(find.text('Backup saved'), findsOneWidget);
    // Nothing is left behind in the work folder.
    expect(Directory(p.join(work.path, 'backups')).listSync(), isEmpty);
  });

  testWidgets('a new password must be long enough and match', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Save backup'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      'short',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('At least 8 characters.'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      _password,
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirm password'),
      'something else',
    );
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Passwords don’t match.'), findsOneWidget);
    expect(files.savedBytes, isNull);
  });

  Future<void> enterRestorePassword(
    WidgetTester tester,
    String password,
  ) async {
    files.toOpen = files.savedBytes;
    await tapReal(tester, 'Restore from backup');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      password,
    );
  }

  Future<void> startRestore(WidgetTester tester, String password) async {
    await enterRestorePassword(tester, password);
    await tapReal(tester, 'Continue');
  }

  void expectOriginalData() {
    final db = openAppDatabase(path: livePath, keyHex: testKey);
    try {
      final accounts = Ledger(db).accounts();
      expect(accounts.single.name, 'Original');
      expect(Ledger(db).balanceOf(accounts.single.id), 7);
    } finally {
      db.close();
    }
  }

  testWidgets('restores after confirming, then restarts', (tester) async {
    await pump(tester);
    await makeBackup(tester);
    await startRestore(tester, _password);

    expect(find.text('Replace your data?'), findsOneWidget);
    expect(File(stagedPath).existsSync(), isTrue);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expect(applyStagedRestore(livePath, keyHex: testKey), isFalse);
    expect(commits, 0);
    restarter.onRestart = () {
      expect(commits, 1);
      expect(File(confirmedRestorePath(livePath)).existsSync(), isTrue);
    };
    await tapReal(tester, 'Replace');
    expect(commits, 1);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isTrue);
    expect(File(stagedPath).existsSync(), isFalse);
    expect(restarter.restarts, 1);
    expect(discards, 0);
  });

  testWidgets('during setup it only restores, and says so before restarting', (
    tester,
  ) async {
    await pump(tester);
    await makeBackup(tester);
    var marked = false;
    await pump(
      tester,
      isRestoreOnly: true,
      onRestoring: () async => marked = true,
    );

    expect(find.text('Save backup'), findsNothing);
    expect(find.text('Restore'), findsWidgets);
    files.toOpen = files.savedBytes;
    await tapReal(tester, 'Choose backup file');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      _password,
    );
    await tapReal(tester, 'Continue');
    expect(marked, isFalse);
    restarter.onRestart = () => expect(marked, isTrue);
    await tapReal(tester, 'Replace');

    expect(restarter.restarts, 1);
  });

  testWidgets('cancelling the restore throws the staged copy away', (
    tester,
  ) async {
    await pump(tester);
    await makeBackup(tester);
    await startRestore(tester, _password);

    await tapReal(tester, 'Cancel');
    expect(discards, 1);
    expect(File(stagedPath).existsSync(), isFalse);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expect(commits, 0);
    expect(applyStagedRestore(livePath, keyHex: testKey), isFalse);
    expectOriginalData();
    expect(restarter.restarts, 0);
  });

  testWidgets('a wrong password changes nothing', (tester) async {
    await pump(tester);
    await makeBackup(tester);
    await startRestore(tester, 'not the password');

    expect(find.text('Wrong password, or not a tunga backup.'), findsOneWidget);
    expect(find.text('Replace your data?'), findsNothing);
    expect(File(stagedPath).existsSync(), isFalse);
    expect(restarter.restarts, 0);
  });

  testWidgets('disposing the confirmation screen cannot arm a restore', (
    tester,
  ) async {
    await pump(tester);
    await makeBackup(tester);
    await startRestore(tester, _password);
    expect(find.text('Replace your data?'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    expect(commits, 0);
    expect(restarter.restarts, 0);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expect(applyStagedRestore(livePath, keyHex: testKey), isFalse);
    expectOriginalData();
  });

  testWidgets(
    'validation completing after disposal cleans up without committing',
    (tester) async {
      final prepared = Completer<void>();
      final finish = Completer<void>();
      final discarded = Completer<void>();
      await pump(
        tester,
        stage: (path, password) async {
          final version = stageRestore(
            backupPath: path,
            password: password,
            stagedPath: stagedPath,
            keyHex: testKey,
          );
          prepared.complete();
          await finish.future;
          return version;
        },
        discard: ({bool committed = false}) async {
          discardStagedRestore(livePath, committed: committed);
          discarded.complete();
        },
      );
      await makeBackup(tester);
      await enterRestorePassword(tester, _password);

      await tester.tap(find.text('Continue'));
      await pumpUntil(tester, () => prepared.isCompleted);
      await tester.pumpWidget(const SizedBox());
      finish.complete();
      await pumpUntil(tester, () => discarded.isCompleted);
      await tester.pump();

      expect(commits, 0);
      expect(restarter.restarts, 0);
      expect(File(stagedPath).existsSync(), isFalse);
      expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
      expect(applyStagedRestore(livePath, keyHex: testKey), isFalse);
      expectOriginalData();
    },
  );

  testWidgets(
    'validation failing after writing a candidate still discards it',
    (tester) async {
      await pump(
        tester,
        stage: (path, password) async {
          stageRestore(
            backupPath: path,
            password: password,
            stagedPath: stagedPath,
            keyHex: testKey,
          );
          throw const FileSystemException('validation interrupted');
        },
      );
      await makeBackup(tester);
      await startRestore(tester, _password);

      expect(discards, 1);
      expect(commits, 0);
      expect(restarter.restarts, 0);
      expect(File(stagedPath).existsSync(), isFalse);
      expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
      expectOriginalData();
    },
  );

  testWidgets('a restart failure disarms the confirmed restore', (
    tester,
  ) async {
    restarter.fails = true;
    await pump(tester);
    await makeBackup(tester);
    await startRestore(tester, _password);
    await tapReal(tester, 'Replace');

    expect(commits, 1);
    expect(discards, 1);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expect(applyStagedRestore(livePath, keyHex: testKey), isFalse);
    expectOriginalData();
    expect(
      find.text('Couldn’t restore the backup. Your data hasn’t changed.'),
      findsOneWidget,
    );
  });

  testWidgets('a commit that throws after renaming is also disarmed', (
    tester,
  ) async {
    await pump(
      tester,
      commit: () async {
        commits++;
        commitStagedRestore(livePath);
        throw const FileSystemException('commit result unavailable');
      },
    );
    await makeBackup(tester);
    await startRestore(tester, _password);
    await tapReal(tester, 'Replace');

    expect(commits, 1);
    expect(restarter.restarts, 0);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expect(applyStagedRestore(livePath, keyHex: testKey), isFalse);
    expectOriginalData();
  });

  testWidgets(
    'a failed cancellation reports a pending restore instead of unchanged data',
    (tester) async {
      restarter.fails = true;
      await pump(
        tester,
        discard: ({bool committed = false}) async {
          throw const FileSystemException('cannot cancel');
        },
      );
      await makeBackup(tester);
      await startRestore(tester, _password);
      await tapReal(tester, 'Replace');

      expect(File(confirmedRestorePath(livePath)).existsSync(), isTrue);
      expect(
        find.text(
          'The restore may still be pending. Close and reopen tunga before trying again.',
        ),
        findsOneWidget,
      );
      expect(
        find.text('Couldn’t restore the backup. Your data hasn’t changed.'),
        findsNothing,
      );
      expectOriginalData();
      // Consent was given; if cancellation fails, startup may apply this copy.
      expect(applyStagedRestore(livePath, keyHex: testKey), isTrue);
    },
  );

  testWidgets('a failed Undo restart cancels its committed replacement', (
    tester,
  ) async {
    restarter.fails = true;
    await pump(tester, canUndo: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo last restore'));
    await tester.pumpAndSettle();
    await tapReal(tester, 'Undo');

    expect(commits, 1);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expect(applyStagedRestore(livePath, keyHex: testKey), isFalse);
    expectOriginalData();
    expect(
      find.text('Couldn’t undo it. Your data hasn’t changed.'),
      findsOneWidget,
    );
  });

  testWidgets('cancelling Undo does not prepare or commit a replacement', (
    tester,
  ) async {
    var undos = 0;
    await pump(tester, canUndo: true, onUndo: () => undos++);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo last restore'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(undos, 0);
    expect(commits, 0);
    expect(restarter.restarts, 0);
    expect(File(confirmedRestorePath(livePath)).existsSync(), isFalse);
    expectOriginalData();
  });
}
