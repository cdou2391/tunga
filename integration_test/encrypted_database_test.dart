import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/database_key.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

/// Runs on a real Android device, where SQLCipher and the Keystore are the real
/// ones. It only touches its own test files and key, and removes them.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const storage = FlutterSecureStorage();
  late Directory directory;
  late String path;

  Future<void> clearKey() => storage.deleteAll();

  setUp(() async {
    await clearKey();
    final support = await getApplicationSupportDirectory();
    directory = Directory(p.join(support.path, 'encryption_test'));
    if (directory.existsSync()) directory.deleteSync(recursive: true);
    directory.createSync(recursive: true);
    path = p.join(directory.path, 'device_test.db');
  });

  tearDown(() async {
    await clearKey();
    directory.deleteSync(recursive: true);
  });

  testWidgets('the database is encrypted with a key from secure storage', (
    tester,
  ) async {
    final key = await loadDatabaseKey(databaseExists: false);
    expect(key, matches(RegExp(r'^[0-9a-f]{64}$')));

    final db = openAppDatabase(path: path, keyHex: key);
    expect(db.select('PRAGMA cipher_version').first.values.first, isNotEmpty);

    final ledger = Ledger(db);
    final wallet = ledger.createAccount(
      name: 'DEVICE-PRIVATE-NAME',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 200000,
    );
    ledger.recordExpense(
      accountId: wallet,
      amountMinor: 50000,
      idempotencyKey: 'device-test',
    );
    db.execute('PRAGMA wal_checkpoint(TRUNCATE)');
    db.close();

    final bytes = File(path).readAsBytesSync();
    expect(
      String.fromCharCodes(bytes.sublist(0, 15)),
      isNot('SQLite format 3'),
    );
    expect(
      String.fromCharCodes(bytes).contains('DEVICE-PRIVATE-NAME'),
      isFalse,
    );

    // The same key comes back from storage and opens the data.
    final storedKey = await loadDatabaseKey(databaseExists: true);
    expect(storedKey, key);

    final reopened = openAppDatabase(path: path, keyHex: storedKey);
    expect(Ledger(reopened).balanceOf(wallet), 150000);
    expect(Ledger(reopened).integrityProblems(), isEmpty);
    reopened.close();

    expect(
      () => openAppDatabase(path: path, keyHex: generateDatabaseKey()),
      throwsA(isA<DatabaseKeyException>()),
    );
  });

  testWidgets('a missing key is an error, never a new key', (tester) async {
    await expectLater(
      loadDatabaseKey(databaseExists: true),
      throwsA(isA<DatabaseKeyException>()),
    );
    expect(await storage.read(key: 'tunga_database_key_v1'), isNull);
  });
}
