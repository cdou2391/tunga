import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/beneficiaries/beneficiary_types.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/notifications/service_notices_screen.dart';
import 'package:ranga/planned/due_dates.dart';
import 'package:ranga/planned/planned_types.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late String landlord;
  // Midday in Rwanda on 2 Dec 2026.
  final now = DateTime.utc(2026, 12, 2, 10);

  DateTime day(int year, int month, int date) => calendarDay(year, month, date);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 1000000,
      openedAt: DateTime.utc(2026, 1, 1),
    );
    landlord = ledger.beneficiaries.add(
      name: 'Landlord',
      partyType: PartyType.person,
      kind: DestinationKind.phone,
      provider: 'MTN MoMo',
      identifier: '0788123456',
    );
  });

  tearDown(() => database.dispose());

  String rent({String? beneficiary}) => ledger.plans.add(
    title: 'Rent',
    amountMinor: 150000,
    firstDueOn: day(2026, 11, 30),
    repeat: Repeat.monthly,
    beneficiaryId: beneficiary,
  );

  // A transaction recorded from a text, as message capture records it.
  String fromText(
    int amount,
    DateTime at, {
    String key = 'message:1',
    String? beneficiary,
  }) {
    final id = ledger.recordFromMessage(
      fromAccountId: wallet,
      feeAccountId: wallet,
      amountMinor: amount,
      feeMinor: 100,
      idempotencyKey: key,
      occurredAt: at,
      counterpartyName: 'Test Person',
    );
    if (beneficiary != null) {
      database.db.execute(
        'UPDATE transactions SET beneficiary_id = ? WHERE id = ?',
        [beneficiary, id],
      );
    }
    return id;
  }

  group('suggestions', () {
    test('a payment to the plan\'s beneficiary near the due date', () {
      final id = rent(beneficiary: landlord);
      final paid = fromText(
        140000,
        DateTime.utc(2026, 11, 27, 9),
        beneficiary: landlord,
      );

      final suggestion = ledger.plans.suggestions().single;
      expect(suggestion.transactionId, paid);
      expect(suggestion.planId, id);
      expect(suggestion.dueOn, day(2026, 11, 30));
      expect(suggestion.amountMinor, 140000);
      // Nothing is linked by itself.
      expect(ledger.plans.settlementsBy(paid), isEmpty);
    });

    test('exactly what\'s due, within three days, without a beneficiary', () {
      rent();
      fromText(150000, DateTime.utc(2026, 12, 1, 9));
      fromText(150000, DateTime.utc(2026, 12, 6, 9), key: 'message:2');
      fromText(120000, DateTime.utc(2026, 11, 30, 12), key: 'message:3');

      expect(ledger.plans.suggestions(), hasLength(1));
    });

    test('a payment to someone else isn\'t suggested', () {
      rent(beneficiary: landlord);
      final other = ledger.beneficiaries.add(
        name: 'Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '123456',
      );
      fromText(150000, DateTime.utc(2026, 11, 30, 9), beneficiary: other);

      expect(ledger.plans.suggestions(), isEmpty);
    });

    test('one transaction is suggested for one occurrence at most', () {
      rent();
      ledger.plans.add(
        title: 'School fees',
        amountMinor: 150000,
        firstDueOn: day(2026, 11, 30),
      );
      fromText(150000, DateTime.utc(2026, 11, 30, 9));

      expect(ledger.plans.suggestions(), hasLength(1));
    });

    test('confirming links it; turning it down isn\'t asked again', () {
      final id = rent(beneficiary: landlord);
      fromText(150000, DateTime.utc(2026, 11, 30, 9), beneficiary: landlord);
      final first = ledger.plans.suggestions().single;

      ledger.plans.dismissSuggestion(first);
      expect(ledger.plans.suggestions(), isEmpty);

      fromText(
        150000,
        DateTime.utc(2026, 11, 29, 9),
        key: 'message:2',
        beneficiary: landlord,
      );
      final second = ledger.plans.suggestions().single;
      ledger.plans.confirmSuggestion(second);

      expect(
        ledger.plans.occurrence(id, day(2026, 11, 30)).status,
        OccurrenceStatus.paid,
      );
      expect(ledger.plans.suggestions(), isEmpty);
    });

    test('something typed in by hand isn\'t suggested', () {
      rent();
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 150000,
        idempotencyKey: 'by-hand',
        occurredAt: DateTime.utc(2026, 11, 30, 9),
      );

      expect(ledger.plans.suggestions(), isEmpty);
    });
  });

  group('Notifications', () {
    Future<void> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRangaTheme(),
          home: ServiceNoticesScreen(
            notices: ledger.serviceNotices,
            ledger: ledger,
            now: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('a planned payment that\'s due has its own filter', (
      tester,
    ) async {
      rent();
      await pump(tester);

      expect(find.text('Due · 1'), findsOneWidget);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Was due 30 Nov'), findsOneWidget);
      expect(find.text('Record'), findsOneWidget);
    });

    testWidgets('a suggestion is confirmed from To confirm', (tester) async {
      final id = rent(beneficiary: landlord);
      fromText(150000, DateTime.utc(2026, 11, 30, 9), beneficiary: landlord);
      await pump(tester);

      expect(find.text('To confirm · 1'), findsOneWidget);
      expect(find.text('Settles Rent, due 30 Nov?'), findsOneWidget);
      await tester.ensureVisible(find.text('Confirm'));
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();

      expect(
        ledger.plans.occurrence(id, day(2026, 11, 30)).status,
        OccurrenceStatus.paid,
      );
      expect(find.text('Settles Rent, due 30 Nov?'), findsNothing);
      expect(find.text('Due · 1'), findsNothing);
    });

    testWidgets('a suggestion can be turned down', (tester) async {
      final id = rent(beneficiary: landlord);
      fromText(150000, DateTime.utc(2026, 11, 30, 9), beneficiary: landlord);
      await pump(tester);

      await tester.ensureVisible(find.text('Not this'));
      await tester.tap(find.text('Not this'));
      await tester.pumpAndSettle();

      expect(find.text('Settles Rent, due 30 Nov?'), findsNothing);
      expect(
        ledger.plans.occurrence(id, day(2026, 11, 30)).status,
        OccurrenceStatus.overdue,
      );
    });
  });
}
