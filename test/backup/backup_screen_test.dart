import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:ranga/backup/backup.dart';
import 'package:ranga/backup/backup_files.dart';
import 'package:ranga/backup/backup_screen.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/updates/app_restart.dart';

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

  @override
  Future<void> restart() async => restarts++;
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late Directory work;
  late _Files files;
  late _Restarter restarter;
  late String stagedPath;
  late int discards;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 42000,
    );
    work = Directory.systemTemp.createTempSync('ranga_backup_ui_');
    files = _Files();
    restarter = _Restarter();
    stagedPath = p.join(work.path, 'staged.db');
    discards = 0;
  });

  tearDown(() {
    database.dispose();
    work.deleteSync(recursive: true);
  });

  Future<void> pump(
    WidgetTester tester, {
    bool canUndo = false,
    void Function()? onUndo,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        home: BackupScreen(
          ledger: ledger,
          files: files,
          restarter: restarter,
          workDirectory: () async => work,
          now: () => DateTime(2026, 11, 11, 14, 5),
          stage: (path, password) async => stageRestore(
            backupPath: path,
            password: password,
            stagedPath: stagedPath,
            keyHex: testKey,
          ),
          discard: () async {
            discards++;
            File(stagedPath).deleteSync();
          },
          canUndo: () async => canUndo,
          stageUndo: () async {
            onUndo?.call();
            return true;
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

    expect(files.savedName, 'ranga-backup-202611111405.ranga');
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

  Future<void> startRestore(WidgetTester tester, String password) async {
    files.toOpen = files.savedBytes;
    await tapReal(tester, 'Restore from backup');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      password,
    );
    await tapReal(tester, 'Continue');
  }

  testWidgets('restores after confirming, then restarts', (tester) async {
    await pump(tester);
    await makeBackup(tester);
    await startRestore(tester, _password);

    expect(find.text('Replace your data?'), findsOneWidget);
    expect(File(stagedPath).existsSync(), isTrue);
    await tapReal(tester, 'Replace');
    expect(restarter.restarts, 1);
    expect(discards, 0);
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
    expect(restarter.restarts, 0);
  });

  testWidgets('a wrong password changes nothing', (tester) async {
    await pump(tester);
    await makeBackup(tester);
    await startRestore(tester, 'not the password');

    expect(find.text('Wrong password, or not a ranga backup.'), findsOneWidget);
    expect(find.text('Replace your data?'), findsNothing);
    expect(File(stagedPath).existsSync(), isFalse);
    expect(restarter.restarts, 0);
  });
}
