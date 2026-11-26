import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiaries_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_detail_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

class _Dialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

void main() {
  late TestDatabase database;
  late Ledger ledger;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });

  tearDown(() => database.dispose());

  String addPerson() => ledger.beneficiaries.add(
    name: 'Test Person',
    partyType: PartyType.person,
    kind: DestinationKind.phone,
    provider: 'MTN MoMo',
    identifier: '0788123456',
  );

  void addAirtel(String id) => ledger.beneficiaries.addDestination(
    beneficiaryId: id,
    kind: DestinationKind.phone,
    provider: 'Airtel Money',
    identifier: '0728123456',
  );

  void addBank(String id) => ledger.beneficiaries.addDestination(
    beneficiaryId: id,
    kind: DestinationKind.bankAccount,
    provider: 'Bank of Kigali',
    identifier: '00012345678',
  );

  group('the book', () {
    test('keeps several, with the first one as the main one', () {
      final id = addPerson();
      addAirtel(id);
      addBank(id);

      final person = ledger.beneficiaries.byId(id);

      expect(person.identifier, '250788123456');
      expect(person.allDestinations.map((d) => d.provider), [
        'MTN MoMo',
        'Airtel Money',
        'Bank of Kigali',
      ]);
      expect(ledger.beneficiaries.active(), hasLength(1));
    });

    test('a person can be chosen with another destination', () {
      final id = addPerson();
      addBank(id);

      final person = ledger.beneficiaries.byId(id);
      final bank = person.withDestination(person.allDestinations.last);

      expect(bank.id, id);
      expect(bank.kind, DestinationKind.bankAccount);
      expect(bank.provider, 'Bank of Kigali');
      expect(bank.identifier, '00012345678');
      expect(bank.allDestinations, hasLength(2));
    });

    test('searching finds any of them', () {
      final id = addPerson();
      addBank(id);

      expect(ledger.beneficiaries.active(search: '00012345'), hasLength(1));
      expect(ledger.beneficiaries.active(search: '0788'), hasLength(1));
      expect(ledger.beneficiaries.active(search: '999999'), isEmpty);
    });

    test('the same number can\'t be saved twice, for anyone', () {
      final id = addPerson();
      final other = ledger.beneficiaries.add(
        name: 'Other',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788999999',
      );

      for (final owner in [id, other]) {
        expect(
          () => ledger.beneficiaries.addDestination(
            beneficiaryId: owner,
            kind: DestinationKind.phone,
            provider: 'MTN MoMo',
            identifier: '0788123456',
          ),
          throwsA(isA<BeneficiaryException>()),
        );
      }
    });

    test('a bad number isn\'t saved', () {
      final id = addPerson();

      expect(
        () => ledger.beneficiaries.addDestination(
          beneficiaryId: id,
          kind: DestinationKind.phone,
          provider: 'MTN MoMo',
          identifier: '123',
        ),
        throwsA(isA<BeneficiaryException>()),
      );
    });

    test('changing one leaves the others', () {
      final id = addPerson();
      addAirtel(id);
      final airtel = ledger.beneficiaries.byId(id).allDestinations.last;

      ledger.beneficiaries.updateDestination(
        destinationId: airtel.id,
        kind: DestinationKind.bankAccount,
        provider: 'BPR Bank',
        identifier: '00011112222',
      );

      final person = ledger.beneficiaries.byId(id);
      expect(person.allDestinations.map((d) => d.provider), [
        'MTN MoMo',
        'BPR Bank',
      ]);
    });

    test('editing the person changes only the main one', () {
      final id = addPerson();
      addBank(id);

      ledger.beneficiaries.update(
        id: id,
        name: 'New Name',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788999999',
      );

      final person = ledger.beneficiaries.byId(id);
      expect(person.displayName, 'New Name');
      expect(person.allDestinations.map((d) => d.identifier).toSet(), {
        '250788999999',
        '00012345678',
      });
    });

    test('one can be removed, but not the last', () {
      final id = addPerson();
      addBank(id);
      final bank = ledger.beneficiaries.byId(id).allDestinations.last;

      ledger.beneficiaries.removeDestination(bank.id);

      final person = ledger.beneficiaries.byId(id);
      expect(person.allDestinations, hasLength(1));
      expect(
        () => ledger.beneficiaries.removeDestination(
          person.allDestinations.single.id,
        ),
        throwsA(isA<BeneficiaryException>()),
      );
    });

    test('a removed number can be saved again', () {
      final id = addPerson();
      addBank(id);
      final bank = ledger.beneficiaries.byId(id).allDestinations.last;

      ledger.beneficiaries.removeDestination(bank.id);
      addBank(id);

      expect(ledger.beneficiaries.byId(id).allDestinations, hasLength(2));
    });

    test('archiving and restoring keeps them all', () {
      final id = addPerson();
      addAirtel(id);
      addBank(id);

      ledger.beneficiaries.archive(id);
      expect(ledger.beneficiaries.active(), isEmpty);

      ledger.beneficiaries.restore(id);

      expect(ledger.beneficiaries.byId(id).allDestinations, hasLength(3));
    });

    test('restoring doesn\'t bring back one removed before', () {
      final id = addPerson();
      addBank(id);
      ledger.beneficiaries.removeDestination(
        ledger.beneficiaries.byId(id).allDestinations.last.id,
      );

      ledger.beneficiaries.archive(id);
      ledger.beneficiaries.restore(id);

      expect(ledger.beneficiaries.byId(id).allDestinations, hasLength(1));
    });

    test('restoring is refused if one was taken since', () {
      final id = addPerson();
      addBank(id);
      ledger.beneficiaries.archive(id);
      ledger.beneficiaries.add(
        name: 'Other',
        partyType: PartyType.person,
        kind: DestinationKind.bankAccount,
        provider: 'Bank of Kigali',
        identifier: '00012345678',
      );

      expect(
        () => ledger.beneficiaries.restore(id),
        throwsA(isA<BeneficiaryException>()),
      );
    });
  });

  group('the screens', () {
    late PaymentOrchestrator payments;

    setUp(() {
      ledger.createAccount(
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 100000,
      );
      payments = PaymentOrchestrator(
        database.db,
        ledger,
        RailRegistry([UssdRail(_Dialer())]),
      );
    });

    Future<void> pump(WidgetTester tester, Widget screen) async {
      tester.view.physicalSize = const Size(360, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(theme: buildTungaTheme(), home: screen),
      );
      await tester.pumpAndSettle();
    }

    Future<void> tap(WidgetTester tester, String label) async {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.widgetWithText(TextFormField, label);

    testWidgets('details list them, and one can be added', (tester) async {
      final id = addPerson();
      await pump(
        tester,
        BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: id),
      );
      expect(find.text('+250 788 123 456'), findsOneWidget);

      await tap(tester, 'Add');
      await tester.enterText(field('Phone number'), '0788999999');
      await tap(tester, 'Save');

      expect(find.text('+250 788 123 456'), findsOneWidget);
      expect(ledger.beneficiaries.byId(id).allDestinations, hasLength(2));
    });

    testWidgets('choosing a bank asks for an account number', (tester) async {
      final id = addPerson();
      await pump(
        tester,
        BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: id),
      );
      await tap(tester, 'Add');

      expect(field('Phone number'), findsOneWidget);
      await tester.tap(find.text('MTN MoMo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bank of Kigali').last);
      await tester.pumpAndSettle();

      expect(field('Account number'), findsOneWidget);
      await tester.enterText(field('Account number'), '00012345678');
      await tap(tester, 'Save');

      final saved = ledger.beneficiaries.byId(id).allDestinations.last;
      expect(saved.kind, DestinationKind.bankAccount);
      expect(saved.provider, 'Bank of Kigali');
    });

    testWidgets('a destination can be opened and removed', (tester) async {
      final id = addPerson();
      addBank(id);
      await pump(
        tester,
        BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: id),
      );

      await tap(tester, '00012345678');
      await tester.tap(find.byTooltip('Remove'));
      await tester.pumpAndSettle();
      await tap(tester, 'Remove');

      expect(find.text('00012345678'), findsNothing);
      expect(ledger.beneficiaries.byId(id).allDestinations, hasLength(1));
    });

    testWidgets('the only one can\'t be removed', (tester) async {
      final id = addPerson();
      await pump(
        tester,
        BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: id),
      );

      await tap(tester, '+250 788 123 456');

      expect(find.byTooltip('Remove'), findsNothing);
    });

    testWidgets('an archived person\'s can\'t be changed', (tester) async {
      final id = addPerson();
      ledger.beneficiaries.archive(id);
      await pump(
        tester,
        BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: id),
      );

      expect(find.text('Add'), findsNothing);
      await tester.tap(find.text('+250 788 123 456'));
      await tester.pumpAndSettle();
      expect(find.text('Save'), findsNothing);
    });

    testWidgets('picking someone with several asks which', (tester) async {
      final id = addPerson();
      addBank(id);
      Beneficiary? picked;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await Navigator.of(context).push<Beneficiary>(
                MaterialPageRoute(
                  builder: (_) =>
                      BeneficiariesScreen(ledger: ledger, isPicking: true),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      );
      await tap(tester, 'Open');

      await tap(tester, 'Test Person');
      expect(find.text('Pay Test Person'), findsOneWidget);

      await tap(tester, '00012345678');

      expect(picked!.id, id);
      expect(picked!.kind, DestinationKind.bankAccount);
    });

    testWidgets('picking someone with one doesn\'t ask', (tester) async {
      addPerson();
      Beneficiary? picked;
      await pump(
        tester,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              picked = await Navigator.of(context).push<Beneficiary>(
                MaterialPageRoute(
                  builder: (_) =>
                      BeneficiariesScreen(ledger: ledger, isPicking: true),
                ),
              );
            },
            child: const Text('Open'),
          ),
        ),
      );
      await tap(tester, 'Open');

      await tap(tester, 'Test Person');

      expect(find.textContaining('Pay Test'), findsNothing);
      expect(picked!.identifier, '250788123456');
    });

    testWidgets('Send money from details asks which', (tester) async {
      final id = addPerson();
      addBank(id);
      await pump(
        tester,
        BeneficiaryDetailScreen(
          ledger: ledger,
          beneficiaryId: id,
          payments: payments,
        ),
      );

      await tap(tester, 'Send money');
      expect(find.text('Pay Test Person'), findsOneWidget);

      await tester.tap(find.text('00012345678').last);
      await tester.pumpAndSettle();

      expect(find.text('Test Person'), findsOneWidget);
      expect(find.textContaining('00012345678'), findsOneWidget);
      expect(find.byKey(const ValueKey('keypad-next')), findsOneWidget);
    });

    testWidgets('the list shows there are more', (tester) async {
      final id = addPerson();
      addAirtel(id);
      addBank(id);
      await pump(tester, BeneficiariesScreen(ledger: ledger));

      expect(
        find.text('MTN MoMo · +250 788 123 456 · +2 more'),
        findsOneWidget,
      );
    });
  });
}
