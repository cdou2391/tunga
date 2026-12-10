import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late Directory directory;
  late String path;
  late Database db;
  late Ledger ledger;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('tunga_airtel_upgrade_');
    path = p.join(directory.path, 'old.db');
    db = openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: appMigrations.take(37).toList(),
    );
    ledger = Ledger(db);
  });
  tearDown(() {
    db.close();
    directory.deleteSync(recursive: true);
  });

  /// A wallet as version 37 saved it: Airtel Money never had a funding source.
  String wallet(String name, {String institution = 'Airtel Money'}) {
    final id = ledger.createAccount(
      name: name,
      type: TrackedAccountType.mobileWallet,
      institution: institution,
      openingBalanceMinor: 1000,
    );
    db.execute('DELETE FROM funding_sources WHERE ledger_account_id = ?', [id]);
    return id;
  }

  test('version 38 lets Airtel Money wallets in francs pay', () {
    final airtel = wallet('Airtel');
    final archived = wallet('Old Airtel');
    ledger.archiveAccount(archived);
    final other = wallet('Other', institution: 'Other Wallet');

    db.close();
    db = openAppDatabase(path: path, keyHex: testKey);
    ledger = Ledger(db);

    expect(db.userVersion, appMigrations.length);
    expect(ledger.account(airtel).fundingProvider, 'Airtel Money');
    expect(ledger.account(airtel).balanceMinor, 1000);
    for (final id in [archived, other]) {
      expect(ledger.account(id).fundingProvider, isNull, reason: id);
    }
  });
}
