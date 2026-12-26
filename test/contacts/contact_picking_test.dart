import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_form_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/contacts/contact_picker.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/payments/send_money_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

class _FakeDialer implements UssdDialer {
  @override
  Future<bool> open(String code) async => true;
}

class _FakeContacts implements ContactPicker {
  PickedContact? next;
  bool fails = false;
  int opened = 0;

  @override
  Future<PickedContact?> pick() async {
    opened++;
    if (fails) throw PlatformException(code: 'unavailable');
    return next;
  }
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late _FakeContacts contacts;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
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
      RailRegistry([UssdRail(_FakeDialer())]),
    );
    contacts = _FakeContacts();
  });

  tearDown(() => database.dispose());

  Future<void> pump(WidgetTester tester, Widget screen) async {
    tester.view.physicalSize = const Size(360, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(theme: buildTungaTheme(), home: screen),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpSend(WidgetTester tester) => pump(
    tester,
    SendMoneyScreen(ledger: ledger, payments: payments, contacts: contacts),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
  }

  Future<void> send(WidgetTester tester, String amount) async {
    await press(tester, amount);
    await tap(tester, find.byKey(const ValueKey('keypad-next')));
    await tap(tester, find.textContaining('Pay RWF'));
    await tap(tester, find.text('Yes, it went through'));
  }

  String annette() => ledger.beneficiaries.add(
    name: 'Annette Mukamana',
    partyType: PartyType.person,
    kind: DestinationKind.phone,
    provider: 'MTN MoMo',
    identifier: '0788123456',
  );

  group('Send money', () {
    testWidgets('a picked contact fills in the number, under their name', (
      tester,
    ) async {
      contacts.next = const PickedContact(
        name: 'Jean Uwase',
        number: '+250 788 123 456',
      );
      await pumpSend(tester);

      await tap(tester, find.byTooltip('Contacts'));

      expect(find.text('Jean Uwase'), findsOneWidget);
      expect(find.text('0788 123 456'), findsOneWidget);
      // It moves on to the amount, as a typed number does.
      await press(tester, '1000');
      expect(find.text('1,000'), findsOneWidget);
    });

    testWidgets('a contact already saved picks that beneficiary', (
      tester,
    ) async {
      annette();
      contacts.next = const PickedContact(
        name: 'Annette',
        number: '0788 123 456',
      );
      await pumpSend(tester);

      await tap(tester, find.byTooltip('Contacts'));

      expect(find.text('Annette Mukamana'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);
    });

    testWidgets('a number that isn\'t Rwandan says so', (tester) async {
      contacts.next = const PickedContact(
        name: 'Abroad',
        number: '+1 555 0100',
      );
      await pumpSend(tester);

      await tap(tester, find.byTooltip('Contacts'));

      expect(
        find.text('Enter a Rwandan mobile number, such as 0788 123 456.'),
        findsOneWidget,
      );
      expect(find.text('Abroad'), findsNothing);
    });

    testWidgets('cancelling changes nothing', (tester) async {
      await pumpSend(tester);

      await tap(tester, find.byTooltip('Contacts'));

      expect(contacts.opened, 1);
      expect(find.text('Number, code or account'), findsOneWidget);
    });

    testWidgets('contacts that won\'t open say so', (tester) async {
      contacts.fails = true;
      await pumpSend(tester);

      await tap(tester, find.byTooltip('Contacts'));

      expect(find.text("Couldn't open contacts."), findsOneWidget);
    });

    testWidgets('changing the number drops the name', (tester) async {
      contacts.next = const PickedContact(
        name: 'Jean Uwase',
        number: '0788123456',
      );
      await pumpSend(tester);
      await tap(tester, find.byTooltip('Contacts'));

      await tap(tester, find.byKey(const ValueKey('recipient-body')));
      await tap(tester, find.byKey(const ValueKey('keypad-delete')));

      expect(find.text('Jean Uwase'), findsNothing);
      expect(find.text('0788 123 45'), findsOneWidget);
    });

    testWidgets('a merchant code has no contacts', (tester) async {
      await pumpSend(tester);

      await tap(tester, find.byKey(const ValueKey('payment-type-Pay')));

      expect(find.byTooltip('Contacts'), findsNothing);
    });
  });

  group('after paying', () {
    testWidgets('someone new can be saved, with what they were paid', (
      tester,
    ) async {
      contacts.next = const PickedContact(
        name: 'Jean Uwase',
        number: '0788123456',
      );
      await pumpSend(tester);
      await tap(tester, find.byTooltip('Contacts'));
      await send(tester, '1000');

      expect(find.text('Jean Uwase'), findsOneWidget);
      await tap(tester, find.text('Save Jean for next time'));

      expect(find.widgetWithText(TextFormField, 'Jean Uwase'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, '+250 788 123 456'),
        findsOneWidget,
      );
      await tap(tester, find.widgetWithText(FilledButton, 'Add beneficiary'));

      final saved = ledger.beneficiaries.withPhone('250788123456')!;
      expect(saved.displayName, 'Jean Uwase');
      expect(saved.provider, 'MTN MoMo');
      expect(find.text('1 transaction linked'), findsOneWidget);
      expect(
        database.db
            .select(
              'SELECT beneficiary_id FROM transactions WHERE beneficiary_id IS NOT NULL',
            )
            .single['beneficiary_id'],
        saved.id,
      );
      // Saved, so its switch stays on and can't be turned again.
      final saveSwitch = tester.widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Save Jean for next time'),
      );
      expect(saveSwitch.value, isTrue);
      expect(saveSwitch.onChanged, isNull);
    });

    testWidgets('a typed number can be saved too', (tester) async {
      await pumpSend(tester);
      await press(tester, '0788123456');
      await send(tester, '1000');

      await tap(tester, find.text('Save this number for next time'));

      expect(
        find.widgetWithText(TextFormField, '+250 788 123 456'),
        findsOneWidget,
      );
    });

    testWidgets('a merchant code typed can be saved too', (tester) async {
      await pumpSend(tester);
      await tap(tester, find.byKey(const ValueKey('payment-type-Pay')));
      await press(tester, '123456');
      await tap(tester, find.byKey(const ValueKey('keypad-next')));
      await send(tester, '1000');

      await tap(tester, find.text('Save this merchant for next time'));

      expect(find.widgetWithText(TextFormField, '123456'), findsOneWidget);
      await tap(tester, find.widgetWithText(FilledButton, 'Add beneficiary'));
      // A code alone has no name, so one is asked for.
      expect(find.text('Enter a name.'), findsOneWidget);
    });

    testWidgets('someone already saved isn\'t offered', (tester) async {
      annette();
      await pumpSend(tester);
      await press(tester, '0788123456');
      await send(tester, '1000');

      expect(find.text('Done'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
    });
  });

  group('Add beneficiary', () {
    Future<void> pumpForm(WidgetTester tester) =>
        pump(tester, BeneficiaryFormScreen(ledger: ledger, contacts: contacts));

    testWidgets('a contact fills in the name, provider and number', (
      tester,
    ) async {
      contacts.next = const PickedContact(
        name: 'Eric Habimana',
        number: '0731 234 567',
      );
      await pumpForm(tester);

      await tap(tester, find.text('From contacts'));

      expect(
        find.widgetWithText(TextFormField, 'Eric Habimana'),
        findsOneWidget,
      );
      expect(find.text('Airtel Money'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, '+250 731 234 567'),
        findsOneWidget,
      );
    });

    testWidgets('a number that isn\'t Rwandan fills in nothing', (
      tester,
    ) async {
      contacts.next = const PickedContact(
        name: 'Abroad',
        number: '+1 555 0100',
      );
      await pumpForm(tester);

      await tap(tester, find.text('From contacts'));

      expect(find.text('Choose a Rwandan mobile number.'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, 'Abroad'), findsNothing);
    });

    testWidgets('editing has no contacts', (tester) async {
      await pump(
        tester,
        BeneficiaryFormScreen(
          ledger: ledger,
          beneficiary: ledger.beneficiaries.byId(annette()),
          contacts: contacts,
        ),
      );

      expect(find.text('From contacts'), findsNothing);
    });
  });
  group('Add a number to a beneficiary', () {
    Future<void> pumpAdd(WidgetTester tester, String id) => pump(
      tester,
      BeneficiaryDestinationScreen(
        ledger: ledger,
        beneficiary: ledger.beneficiaries.byId(id),
        contacts: contacts,
      ),
    );

    testWidgets("a contact's other number is added", (tester) async {
      final id = annette();
      contacts.next = const PickedContact(
        name: 'Annette',
        number: '+250 731 234 567',
      );
      await pumpAdd(tester, id);

      await tap(tester, find.text('From contacts'));
      expect(find.text('Airtel Money'), findsOneWidget);
      expect(
        find.widgetWithText(TextFormField, '+250 731 234 567'),
        findsOneWidget,
      );
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));

      final numbers = ledger.beneficiaries
          .byId(id)
          .destinations
          .map((destination) => destination.identifier);
      expect(numbers, ['250788123456', '250731234567']);
    });

    testWidgets("the number they already have isn't filled in", (tester) async {
      final id = annette();
      contacts.next = const PickedContact(
        name: 'Annette',
        number: '0788 123 456',
      );
      await pumpAdd(tester, id);

      await tap(tester, find.text('From contacts'));

      expect(
        find.text('Annette Mukamana already has this number.'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(TextFormField, '+250 788 123 456'),
        findsNothing,
      );
    });

    testWidgets("someone else's number isn't filled in", (tester) async {
      annette();
      final bosco = ledger.beneficiaries.add(
        name: 'Bosco',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0789000111',
      );
      contacts.next = const PickedContact(
        name: 'Annette',
        number: '0788123456',
      );
      await pumpAdd(tester, bosco);

      await tap(tester, find.text('From contacts'));

      expect(
        find.text('This number is already saved for Annette Mukamana.'),
        findsOneWidget,
      );
    });

    testWidgets('typing the number they already have says so on save', (
      tester,
    ) async {
      final id = annette();
      await pumpAdd(tester, id);

      await tester.enterText(
        find.widgetWithText(TextFormField, 'Phone number'),
        '0788123456',
      );
      await tap(tester, find.widgetWithText(FilledButton, 'Save'));

      expect(
        find.text('Annette Mukamana already has this phone number.'),
        findsOneWidget,
      );
      expect(ledger.beneficiaries.byId(id).destinations, hasLength(1));
    });

    testWidgets('changing a number has no contacts', (tester) async {
      final id = annette();
      final beneficiary = ledger.beneficiaries.byId(id);
      await pump(
        tester,
        BeneficiaryDestinationScreen(
          ledger: ledger,
          beneficiary: beneficiary,
          destination: beneficiary.destinations.single,
          contacts: contacts,
        ),
      );

      expect(find.text('From contacts'), findsNothing);
    });
  });
}
