import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:ranga/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

const String testKey =
    '00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff';

/// A real encrypted database in a temporary folder, removed by [dispose].
class TestDatabase {
  TestDatabase() : directory = Directory.systemTemp.createTempSync('ranga_') {
    db = openAppDatabase(path: path, keyHex: testKey);
  }

  final Directory directory;
  late Database db;

  String get path => p.join(directory.path, 'test.db');

  /// Closes and reopens the file, as an app restart would.
  void reopen() {
    db.close();
    db = openAppDatabase(path: path, keyHex: testKey);
  }

  void dispose() {
    db.close();
    directory.deleteSync(recursive: true);
  }
}
