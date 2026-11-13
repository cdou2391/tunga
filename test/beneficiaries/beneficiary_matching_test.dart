import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/beneficiaries/beneficiary_types.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';

import '../support/test_database.dart';

// All made up, in MTN's formats.
String sent({String to = '250788999999', String name = 'Test PERSON'}) =>
    '*165*S*500 RWF transferred to $name ($to) at 2026-11-06 15:19:27 .Fee: '
    '20RWF.Balance: 42230RWF.Dial *182*1*3#';

String received({String from = 'TEST PERSON', String id = '30000000002'}) =>
    'You have received 5000 RWF from $from (*********111) at 2026-11-06 '
    '16:00:00. Message from sender: Thanks. Balance:47230 RWF. FT Id: $id.';

String paidShop() =>
    'TxId:31750000003*S*Your payment of 1,000 RWF to TEST SHOP Limited '
    '1234567 was completed at 2026-11-06 17:00:00.  Balance: 46,230 RWF. Fee '
    '0 RWF.*EN#.';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  final now = DateTime.parse('2026-11-06T09:00:00+02:00');

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      const RailRegistry([]),
      now: () => now,
    );
    ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      maskedIdentifier: '3783',
      openingBalanceMinor: 42750,
    );
  });

  tearDown(() => database.dispose());

  String addPerson(
    String name, {
    String number = '0788999999',
    String? nickname,
  }) => ledger.beneficiaries.add(
    name: name,
    partyType: PartyType.person,
    kind: DestinationKind.phone,
    provider: 'MTN MoMo',
    identifier: number,
    nickname: nickname,
  );

  List<ActivityItem> withThem(String id) =>
      ledger.activities(beneficiaryId: id);

  group('saving a beneficiary links their past transactions', () {
    test('money sent to their number, and received under that name', () {
      payments.receiveMessage(sent());
      payments.receiveMessage(received());

      final id = addPerson('Aunt');
      expect(ledger.beneficiaries.linkTransactions(id), 2);
      expect(withThem(id), hasLength(2));
    });

    test('a business by its merchant code', () {
      payments.receiveMessage(paidShop());

      final id = ledger.beneficiaries.add(
        name: 'Corner shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '1234567',
      );
      expect(ledger.beneficiaries.linkTransactions(id), 1);
    });

    test('money received, by their saved name when there\'s no number', () {
      payments.receiveMessage(received(from: 'JANE TEST'));

      final id = addPerson('Jane Test', number: '0788123456');
      expect(ledger.beneficiaries.linkTransactions(id), 1);
    });

    test('someone else\'s number isn\'t linked, even with the same name', () {
      payments.receiveMessage(sent(to: '250788555111'));

      final id = addPerson('Test Person');
      expect(ledger.beneficiaries.linkTransactions(id), 0);
    });

    test('a name two beneficiaries share isn\'t linked', () {
      payments.receiveMessage(received(from: 'JANE TEST'));

      final first = addPerson('Jane Test', number: '0788123456');
      addPerson('Jane Test', number: '0788654321');
      expect(ledger.beneficiaries.linkTransactions(first), 0);
    });

    test('a transaction already linked to someone stays with them', () {
      payments.receiveMessage(sent());
      final first = addPerson('Aunt');
      ledger.beneficiaries.linkTransactions(first);
      ledger.beneficiaries.archive(first);

      final second = addPerson('Aunt again');
      expect(ledger.beneficiaries.linkTransactions(second), 0);
      expect(withThem(first), hasLength(1));
    });
  });

  test('a new text is linked as it\'s recorded', () {
    final id = addPerson('Aunt');

    payments.receiveMessage(sent());
    payments.receiveMessage(received(id: '30000000003'));

    expect(withThem(id), hasLength(2));
  });
}
