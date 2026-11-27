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
    directory = Directory.systemTemp.createTempSync('tunga_bk_upgrade_');
    path = p.join(directory.path, 'old.db');
    db = openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: appMigrations.take(33).toList(),
    );
    ledger = Ledger(db);
  });
  tearDown(() {
    db.close();
    directory.deleteSync(recursive: true);
  });

  /// An account as version 33 saved it: a bank never had a funding source.
  String account(
    String name, {
    String institution = 'Bank of Kigali',
    String currency = 'RWF',
    TrackedAccountType type = TrackedAccountType.bank,
  }) {
    final id = ledger.createAccount(
      name: name,
      type: type,
      currency: currency,
      institution: institution,
      openingBalanceMinor: 100000,
      creditLimitMinor: type == TrackedAccountType.creditCard ? 1000 : null,
    );
    db.execute('DELETE FROM funding_sources WHERE ledger_account_id = ?', [id]);
    return id;
  }

  test('version 34 lets Bank of Kigali accounts in francs pay', () {
    final bk = account('BK current');
    final dollars = account('BK dollars', currency: 'USD');
    final card = account('BK card', type: TrackedAccountType.creditCard);
    final savings = account('BK savings', type: TrackedAccountType.savings);
    final other = account('Equity', institution: 'Equity Bank');
    final archived = account('Old BK');
    ledger.archiveAccount(archived);
    // Turned off on purpose stays off.
    final off = account('BK off');
    db.execute(
      'INSERT INTO funding_sources (ledger_account_id, provider, enabled, '
      "updated_at) VALUES (?, 'Bank of Kigali', 0, '2026-11-01T00:00:00Z')",
      [off],
    );
    final balances = {
      for (final id in [bk, dollars, card, savings, other, archived, off])
        id: ledger.balanceOf(id),
    };

    db.close();
    db = openAppDatabase(path: path, keyHex: testKey);
    ledger = Ledger(db);

    expect(db.userVersion, appMigrations.length);
    expect(ledger.account(bk).fundingProvider, 'Bank of Kigali');
    for (final id in [dollars, card, savings, other, archived, off]) {
      expect(ledger.account(id).fundingProvider, isNull, reason: id);
    }
    for (final entry in balances.entries) {
      expect(ledger.balanceOf(entry.key), entry.value);
    }
  });
}
