import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/account_labels.dart';
import 'package:tunga/beneficiaries/beneficiary_book.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late BeneficiaryBook book;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    book = ledger.beneficiaries;
  });

  tearDown(() => database.dispose());

  String add(
    String name, {
    String identifier = '0788123456',
    DestinationKind kind = DestinationKind.phone,
    String provider = 'MTN MoMo',
  }) => book.add(
    name: name,
    partyType: PartyType.person,
    kind: kind,
    provider: provider,
    identifier: identifier,
  );

  group('destinations', () {
    test('accepts the ways people write a Rwandan number', () {
      for (final input in [
        '0788123456',
        '0788 123 456',
        '788123456',
        '+250 788-123-456',
        '250788123456',
        '00250788123456',
      ]) {
        expect(normalizeRwandaPhone(input), '250788123456', reason: input);
      }
    });

    test('rejects anything else', () {
      for (final input in [
        '',
        'abc',
        '078812345',
        '07881234567',
        '0758123456',
        '+254788123456',
      ]) {
        expect(normalizeRwandaPhone(input), isNull, reason: input);
      }
    });

    test('knows the provider from the prefix', () {
      expect(providerForPhone('250788123456'), 'MTN MoMo');
      expect(providerForPhone('250798123456'), 'MTN MoMo');
      expect(providerForPhone('250728123456'), 'Airtel Money');
      expect(providerForPhone('250738123456'), 'Airtel Money');
      expect(providerForPhone('12345'), isNull);
    });

    test('names only providers the form offers', () {
      expect(mobileWalletProviders, contains('MTN MoMo'));
      expect(mobileWalletProviders, contains('Airtel Money'));
    });

    test('offers ten banks, none of them a wallet', () {
      expect(bankProviders, hasLength(10));
      expect(bankProviders.toSet(), hasLength(10));
      expect(bankProviders.first, 'Bank of Kigali');
      expect(
        bankProviders.toSet().intersection(mobileWalletProviders.toSet()),
        isEmpty,
      );
    });

    test('a bank account number is digits, without its spacing', () {
      String? account(String input) =>
          normalizeDestination(DestinationKind.bankAccount, input);

      expect(account('000 4012-345 67'), '000401234567');
      expect(account('12345'), '12345');
      expect(account('1234'), isNull);
      expect(account('123456789012345678901'), isNull);
      expect(account('12AB5678'), isNull);
      expect(account(''), isNull);
    });

    test('an account number never reads as a phone number', () {
      final account = Beneficiary(
        id: 'id',
        displayName: 'Annette',
        partyType: PartyType.person,
        kind: DestinationKind.bankAccount,
        provider: 'Bank of Kigali',
        identifier: '250788123456',
        createdAt: DateTime(2026),
      );

      expect(account.displayDestination, '250788123456');
      expect(account.destinationLabel, 'Bank of Kigali · 250788123456');
      expect(formatDestination('250401234567'), '250401234567');
    });

    test('formats a number for reading and leaves a code alone', () {
      expect(formatDestination('250788123456'), '+250 788 123 456');
      expect(formatDestination('12345'), '12345');
    });

    test('takes up to two initials from the name', () {
      Beneficiary named(String name) => Beneficiary(
        id: name,
        displayName: name,
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '250788123456',
        createdAt: DateTime(2026),
      );

      expect(named('Annette').initials, 'A');
      expect(named('annette   mukamana').initials, 'AM');
      expect(named('Annette Mukamana Uwase').initials, 'AM');
    });

    test('a merchant code can be any length', () {
      for (final code in ['1', '12345678901234567890']) {
        expect(normalizeDestination(DestinationKind.merchantCode, code), code);
      }
      expect(normalizeDestination(DestinationKind.merchantCode, ''), isNull);
    });

    test('a merchant code is digits', () {
      final id = add(
        'Shop',
        kind: DestinationKind.merchantCode,
        identifier: '012345',
      );
      expect(book.byId(id).identifier, '012345');
      expect(
        () => add(
          'Shop 2',
          kind: DestinationKind.merchantCode,
          identifier: '12a45',
        ),
        throwsA(
          isA<BeneficiaryException>().having(
            (error) => error.code,
            'code',
            BeneficiaryErrorCode.invalidDestination,
          ),
        ),
      );
    });
  });

  group('saving a bank account', () {
    String addAccount(String name, String bank, String number) => add(
      name,
      kind: DestinationKind.bankAccount,
      provider: bank,
      identifier: number,
    );

    test('keeps the bank and the account number', () {
      final saved = book.byId(
        addAccount('Annette', 'BPR Bank', '4012 345 678'),
      );

      expect(saved.kind, DestinationKind.bankAccount);
      expect(saved.provider, 'BPR Bank');
      expect(saved.identifier, '4012345678');
      expect(saved.destinationLabel, 'BPR Bank · 4012345678');
    });

    test('the same number can be at two banks, for two people', () {
      addAccount('Annette', 'BPR Bank', '4012345678');
      addAccount('Eric', 'Bank of Kigali', '4012345678');

      expect(book.active(), hasLength(2));
    });

    test('the same number at the same bank is refused', () {
      addAccount('Annette', 'BPR Bank', '4012345678');

      expect(
        () => addAccount('Eric', 'BPR Bank', '4012345678'),
        throwsA(
          isA<BeneficiaryException>().having(
            (error) => error.code,
            'code',
            BeneficiaryErrorCode.duplicateDestination,
          ),
        ),
      );
    });

    test('a phone number stays with one person, whichever provider', () {
      add('Annette');

      expect(
        () => add('Eric', provider: 'Airtel Money'),
        throwsA(isA<BeneficiaryException>()),
      );
    });

    test('can be found by its number', () {
      addAccount('Annette', 'BPR Bank', '4012345678');

      expect(book.active(search: '012345').single.displayName, 'Annette');
    });

    test('a person can move from a phone number to a bank account', () {
      final id = add('Annette');

      book.update(
        id: id,
        name: 'Annette',
        partyType: PartyType.person,
        kind: DestinationKind.bankAccount,
        provider: 'Equity Bank',
        identifier: '4012345678',
      );

      expect(book.byId(id).destinationLabel, 'Equity Bank · 4012345678');
    });
  });

  group('saving', () {
    test('saves and reads back a beneficiary', () {
      final id = book.add(
        name: '  Annette  ',
        partyType: PartyType.business,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788 123 456',
        nickname: ' Nettie ',
        note: '  ',
      );

      final saved = book.byId(id);
      expect(saved.displayName, 'Annette');
      expect(saved.partyType, PartyType.business);
      expect(saved.identifier, '250788123456');
      expect(saved.nickname, 'Nettie');
      expect(saved.note, isNull);
      expect(saved.destinationLabel, 'MTN MoMo · +250 788 123 456');
    });

    test('refuses an empty name and saves nothing', () {
      expect(
        () => add('  '),
        throwsA(
          isA<BeneficiaryException>().having(
            (error) => error.code,
            'code',
            BeneficiaryErrorCode.invalidName,
          ),
        ),
      );
      expect(book.active(), isEmpty);
    });

    test('a number can\'t be saved twice, under any provider', () {
      add('Annette');

      expect(
        () => add('Someone else', identifier: '+250788123456'),
        throwsA(
          isA<BeneficiaryException>()
              .having(
                (error) => error.code,
                'code',
                BeneficiaryErrorCode.duplicateDestination,
              )
              .having((error) => error.message, 'message', contains('Annette')),
        ),
      );
      expect(
        () => add('Other', provider: 'Airtel Money'),
        throwsA(isA<BeneficiaryException>()),
      );
      expect(book.active(), hasLength(1));
    });

    test('flags the same name, ignoring case and spacing', () {
      final id = add('Annette Mukamana');

      List<Beneficiary> check(String name, {String? exceptId}) =>
          book.likelyDuplicates(
            name: name,
            kind: DestinationKind.phone,
            identifier: '0788000000',
            exceptId: exceptId,
          );

      expect(check('annette   MUKAMANA'), hasLength(1));
      expect(check('Annette'), isEmpty);
      expect(check('Annette Mukamana', exceptId: id), isEmpty);
    });

    test('flags an archived beneficiary with the same number', () {
      book.archive(add('Annette'));

      final found = book.likelyDuplicates(
        name: 'New name',
        kind: DestinationKind.phone,
        identifier: '+250 788 123 456',
      );

      expect(found.single.displayName, 'Annette');
      expect(found.single.isArchived, isTrue);
    });
  });

  group('finding', () {
    test('searches by name, nickname, and number', () {
      add('Annette');
      book.add(
        name: 'Bosco',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788999888',
        nickname: 'Landlord',
      );

      List<String> names(String search) => [
        for (final found in book.active(search: search)) found.displayName,
      ];

      expect(names('anne'), ['Annette']);
      expect(names('landl'), ['Bosco']);
      expect(names('0788 999'), ['Bosco']);
      expect(names('+250788123'), ['Annette']);
      expect(names('788'), ['Annette', 'Bosco']);
      expect(names('nobody'), isEmpty);
      expect(names('%'), isEmpty);
    });

    test('lists the most recently paid first, without archived ones', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100000,
      );
      final first = add('First');
      final second = add('Second', identifier: '0788000001');
      final archived = add('Archived', identifier: '0788000002');
      add('Never paid', identifier: '0788000003');
      void pay(String id, int day) => ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 100,
        beneficiaryId: id,
        idempotencyKey: '$id-$day',
        occurredAt: DateTime.utc(2026, 11, day),
      );
      pay(first, 1);
      pay(second, 2);
      pay(archived, 3);
      pay(first, 4);
      book.archive(archived);

      expect(
        [for (final found in book.recent()) found.displayName],
        ['First', 'Second'],
      );
    });

    test('lists the most paid this past month, ties by the latest', () {
      ledger = Ledger(database.db, now: () => DateTime.utc(2026, 11, 29, 12));
      book = ledger.beneficiaries;
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100000,
      );
      String pay(String id, int month, int day) => ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 100,
        beneficiaryId: id,
        idempotencyKey: '$id-$month-$day',
        occurredAt: DateTime.utc(2026, month, day),
      );
      final old = add('Old', identifier: '0788000001');
      final regular = add('Regular', identifier: '0788000002');
      final tied = add('Tied', identifier: '0788000003');
      final latest = add('Latest', identifier: '0788000004');
      final refunded = add('Refunded', identifier: '0788000005');
      final archived = add('Archived', identifier: '0788000006');
      // Paid most, but more than 30 days ago.
      for (final day in [1, 2, 3]) {
        pay(old, 10, day);
      }
      pay(regular, 11, 10);
      pay(regular, 11, 12);
      pay(tied, 11, 20);
      pay(latest, 11, 28);
      pay(refunded, 11, 21);
      for (final day in [22, 23]) {
        ledger.reverse(
          transactionId: pay(refunded, 11, day),
          idempotencyKey: 'back-$day',
        );
      }
      for (final day in [24, 25, 26]) {
        pay(archived, 11, day);
      }
      book.archive(archived);

      expect(
        [for (final found in book.mostPaid()) found.displayName],
        ['Regular', 'Latest', 'Refunded', 'Tied'],
      );
    });
  });

  group('changing', () {
    test('an edit keeps an audit trail and the old destination', () {
      final id = add('Annette');

      book.update(
        id: id,
        name: 'Annette M',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788000000',
      );

      expect(book.byId(id).displayName, 'Annette M');
      expect(book.byId(id).identifier, '250788000000');
      final destinations = database.db.select(
        'SELECT identifier, archived_at FROM beneficiary_destinations '
        'WHERE beneficiary_id = ? ORDER BY rowid',
        [id],
      );
      expect(destinations, hasLength(2));
      expect(destinations.first['archived_at'], isNotNull);
      expect(destinations.last['archived_at'], isNull);
      final fields = database.db
          .select(
            'SELECT field FROM audit_log WHERE entity_type = ? '
            'AND entity_id = ?',
            ['beneficiary', id],
          )
          .map((row) => row['field'])
          .toSet();
      expect(fields, {'display_name', 'destination'});
    });

    test('saving unchanged details changes nothing', () {
      final id = add('Annette');

      book.update(
        id: id,
        name: 'Annette',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '+250 788 123 456',
      );

      expect(
        database.db.select(
          'SELECT 1 FROM beneficiary_destinations WHERE beneficiary_id = ?',
          [id],
        ),
        hasLength(1),
      );
      expect(database.db.select('SELECT 1 FROM audit_log'), isEmpty);
    });

    test('an edit can\'t take another beneficiary\'s number', () {
      add('Annette');
      final other = add('Bosco', identifier: '0788000000');

      expect(
        () => book.update(
          id: other,
          name: 'Bosco',
          partyType: PartyType.person,
          kind: DestinationKind.phone,
          provider: 'MTN MoMo',
          identifier: '0788123456',
        ),
        throwsA(isA<BeneficiaryException>()),
      );
      expect(book.byId(other).identifier, '250788000000');
    });

    test('editing or archiving leaves past payments as they were', () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.cash,
        openingBalanceMinor: 100000,
      );
      final id = add('Annette');
      final payment = ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 100,
        beneficiaryId: id,
        counterpartyName: 'Annette',
        counterpartyIdentifier: '250788123456',
        idempotencyKey: 'payment',
      );

      book.update(
        id: id,
        name: 'Renamed',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788000000',
      );
      book.archive(id);

      final item = ledger.transaction(payment);
      expect(item.counterpartyName, 'Annette');
      expect(item.counterpartyIdentifier, '250788123456');
      expect(item.beneficiaryId, id);
      expect(book.byId(id).displayName, 'Renamed');
    });

    test('archiving frees the number, and restoring checks it again', () {
      final id = add('Annette');
      book.archive(id);
      expect(book.active(), isEmpty);
      expect(book.archived().single.identifier, '250788123456');

      final taken = add('Bosco');
      expect(
        () => book.restore(id),
        throwsA(
          isA<BeneficiaryException>().having(
            (error) => error.code,
            'code',
            BeneficiaryErrorCode.duplicateDestination,
          ),
        ),
      );
      expect(book.byId(id).isArchived, isTrue);

      book.archive(taken);
      book.restore(id);
      expect(book.active().single.displayName, 'Annette');
      expect(book.active().single.identifier, '250788123456');
    });

    test('can\'t archive or restore twice', () {
      final id = add('Annette');
      expect(() => book.restore(id), throwsA(isA<BeneficiaryException>()));
      book.archive(id);
      expect(() => book.archive(id), throwsA(isA<BeneficiaryException>()));
    });
  });
}
