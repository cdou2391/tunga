import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  final codes = <String>[];
  bool opens = true;

  @override
  Future<bool> open(String code) async {
    codes.add(code);
    return opens;
  }
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late _Dialer dialer;
  late String wallet;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
    );
    dialer = _Dialer();
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(dialer)]),
    );
  });
  tearDown(() => database.dispose());

  PaymentRequest request([String? source]) => PaymentRequest(
    sourceAccountId: source ?? wallet,
    destinationKind: DestinationKind.phone,
    destinationIdentifier: '250788123456',
    amountMinor: 5000,
  );

  Matcher getIneligible() => throwsA(
    isA<PaymentException>().having(
      (error) => error.code,
      'code',
      PaymentErrorCode.sourceNotEligible,
    ),
  );

  void edit(String? provider, {String? id}) => ledger.updateAccount(
    accountId: id ?? wallet,
    name: 'Wallet',
    institution: provider,
  );

  test('MTN to another wallet removes payment eligibility without changing '
      'money', () {
    edit('Other Wallet');

    final account = ledger.account(wallet);
    expect(account.institution, 'Other Wallet');
    expect(account.fundingProvider, isNull);
    expect(account.balanceMinor, 100000);
    expect(() => payments.preview(request()), getIneligible());
    expect(
      () => payments.create(request(), clientKey: 'not-mtn'),
      getIneligible(),
    );
    expect(database.db.select('SELECT * FROM payment_intents'), isEmpty);
    expect(dialer.codes, isEmpty);
  });

  test('Airtel to MTN adds eligibility and a fake payment can start', () async {
    final airtel = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      institution: 'Airtel Money',
      openingBalanceMinor: 100000,
    );
    edit('MTN MoMo', id: airtel);

    expect(ledger.account(airtel).fundingProvider, 'MTN MoMo');
    expect(payments.preview(request(airtel)).provider, 'MTN MoMo');
    final intent = payments.create(request(airtel), clientKey: 'now-mtn');
    expect((await payments.send(intent.id)).status, PaymentStatus.submitted);
    expect(dialer.codes, hasLength(1));
    expect(ledger.balanceOf(airtel), 100000);
  });

  test(
    'a saved payment cannot send after its wallet changes provider',
    () async {
      final intent = payments.create(request(), clientKey: 'before-edit');
      edit('Airtel Money');

      await expectLater(payments.send(intent.id), getIneligible());
      expect(dialer.codes, isEmpty);
      expect(database.db.select('SELECT * FROM payment_attempts'), isEmpty);
      expect(payments.get(intent.id).status, PaymentStatus.initiationRequested);
      expect(database.db.select('PRAGMA foreign_key_check'), isEmpty);
      expect(ledger.balanceOf(wallet), 100000);
    },
  );

  test(
    'retry validates the source before changing the failed payment',
    () async {
      dialer.opens = false;
      final intent = payments.create(request(), clientKey: 'failed');
      expect((await payments.send(intent.id)).status, PaymentStatus.failed);
      edit('Airtel Money');

      await expectLater(
        payments.retry(intent.id, personChecked: true),
        getIneligible(),
      );
      expect(payments.get(intent.id).status, PaymentStatus.failed);
      expect(dialer.codes, hasLength(1));
      expect(
        database.db.select('SELECT * FROM payment_attempts'),
        hasLength(1),
      );
    },
  );

  for (final changed in ['institution', 'provider', 'currency', 'type']) {
    test('an existing inconsistent $changed is hidden and cannot pay', () async {
      final intent = payments.create(request(), clientKey: 'legacy-$changed');
      switch (changed) {
        case 'institution':
          database.db.execute(
            "UPDATE tracked_accounts SET institution = 'Airtel Money' "
            'WHERE ledger_account_id = ?',
            [wallet],
          );
        case 'provider':
          database.db.execute(
            "UPDATE funding_sources SET provider = 'Airtel Money' "
            'WHERE ledger_account_id = ?',
            [wallet],
          );
        case 'currency':
          // Use an empty account so the fixture has no cross-currency entries.
          wallet = ledger.createAccount(
            name: 'USD wallet',
            type: TrackedAccountType.mobileWallet,
            currency: 'USD',
            institution: 'MTN MoMo',
            fundingProvider: 'MTN MoMo',
            openingBalanceMinor: 0,
          );
        case 'type':
          database.db.execute(
            "UPDATE tracked_accounts SET account_type = 'BANK' "
            'WHERE ledger_account_id = ?',
            [wallet],
          );
      }

      expect(ledger.account(wallet).fundingProvider, isNull);
      expect(() => payments.preview(request()), getIneligible());
      expect(
        () => payments.create(request(), clientKey: 'legacy-create-$changed'),
        getIneligible(),
      );
      if (changed != 'currency') {
        await expectLater(payments.send(intent.id), getIneligible());
      }
      expect(dialer.codes, isEmpty);
    });
  }

  test(
    'a saved intent cannot use a different current funding provider',
    () async {
      final intent = payments.create(request(), clientKey: 'provider-snapshot');
      database.db.execute(
        "UPDATE tracked_accounts SET institution = 'Other' "
        'WHERE ledger_account_id = ?',
        [wallet],
      );
      database.db.execute(
        "UPDATE funding_sources SET provider = 'Other' "
        'WHERE ledger_account_id = ?',
        [wallet],
      );

      await expectLater(payments.send(intent.id), getIneligible());
      expect(dialer.codes, isEmpty);
      expect(database.db.select('SELECT * FROM payment_attempts'), isEmpty);
    },
  );

  test('failed funding update rolls back metadata and its audit trail', () {
    database.db.execute('''
      CREATE TEMP TRIGGER fail_funding BEFORE UPDATE ON funding_sources
      BEGIN SELECT RAISE(ABORT, 'disk full'); END
    ''');

    expect(() => edit('Airtel Money'), throwsA(isA<SqliteException>()));
    expect(ledger.account(wallet).institution, 'MTN MoMo');
    expect(ledger.account(wallet).fundingProvider, 'MTN MoMo');
    expect(database.db.select('SELECT * FROM audit_log'), isEmpty);
    expect(payments.preview(request()).provider, 'MTN MoMo');
  });

  test(
    'failed funding insert rolls back the edit to a tracking-only wallet',
    () {
      final airtel = ledger.createAccount(
        name: 'Airtel',
        type: TrackedAccountType.mobileWallet,
        institution: 'Airtel Money',
        openingBalanceMinor: 7000,
      );
      database.db.execute('''
      CREATE TEMP TRIGGER fail_new_funding BEFORE INSERT ON funding_sources
      BEGIN SELECT RAISE(ABORT, 'disk full'); END
    ''');

      expect(
        () => edit('MTN MoMo', id: airtel),
        throwsA(isA<SqliteException>()),
      );
      expect(ledger.account(airtel).name, 'Airtel');
      expect(ledger.account(airtel).institution, 'Airtel Money');
      expect(ledger.account(airtel).fundingProvider, isNull);
      expect(ledger.balanceOf(airtel), 7000);
      expect(database.db.select('SELECT * FROM audit_log'), isEmpty);
    },
  );

  test(
    'switching back reuses the funding row and preserves payment history',
    () {
      final intent = payments.create(request(), clientKey: 'history');
      edit('Other Wallet');
      expect(
        database.db
            .select('SELECT enabled FROM funding_sources')
            .single['enabled'],
        0,
      );
      edit('MTN MoMo');
      edit('MTN MoMo');

      expect(ledger.account(wallet).fundingProvider, 'MTN MoMo');
      expect(database.db.select('SELECT * FROM funding_sources'), hasLength(1));
      expect(payments.get(intent.id).provider, 'MTN MoMo');
      expect(database.db.select('PRAGMA foreign_key_check'), isEmpty);
      expect(ledger.balanceOf(wallet), 100000);
      final audits = database.db.select(
        "SELECT old_value, new_value FROM audit_log WHERE field = 'funding_provider' "
        'ORDER BY rowid',
      );
      expect(audits.map((row) => (row['old_value'], row['new_value'])), [
        ('MTN MoMo', null),
        (null, 'MTN MoMo'),
      ]);
    },
  );

  test('clearing a wallet provider disables funding', () {
    edit(null);
    expect(ledger.account(wallet).fundingProvider, isNull);
    expect(() => payments.preview(request()), getIneligible());
  });

  test('editing a foreign-currency wallet to MTN keeps it tracking-only', () {
    final dollars = ledger.createAccount(
      name: 'USD wallet',
      type: TrackedAccountType.mobileWallet,
      currency: 'USD',
      institution: 'Airtel Money',
      openingBalanceMinor: 700,
    );
    edit('MTN MoMo', id: dollars);
    expect(ledger.account(dollars).fundingProvider, isNull);
    expect(ledger.balanceOf(dollars), 700);
    expect(() => payments.preview(request(dollars)), getIneligible());
  });

  test('a bank named MTN is not enabled by a metadata edit', () {
    final bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 7000,
    );
    edit('MTN MoMo', id: bank);
    expect(ledger.account(bank).fundingProvider, isNull);
    expect(() => payments.preview(request(bank)), getIneligible());
  });

  for (final change in ['archive', 'disable']) {
    test('a saved payment cannot send after $change', () async {
      final intent = payments.create(request(), clientKey: change);
      if (change == 'archive') {
        ledger.archiveAccount(wallet);
      } else {
        database.db.execute('UPDATE funding_sources SET enabled = 0');
      }
      await expectLater(payments.send(intent.id), getIneligible());
      expect(dialer.codes, isEmpty);
      expect(database.db.select('SELECT * FROM payment_attempts'), isEmpty);
    });
  }
}
