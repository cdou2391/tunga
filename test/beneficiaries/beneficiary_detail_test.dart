import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_detail_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => DateTime.utc(2026, 11, 5, 12));
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 100000,
    );
  });

  tearDown(() => database.dispose());

  String add({String? nickname, String? note}) => ledger.beneficiaries.add(
    name: 'Annette Mukamana',
    partyType: PartyType.person,
    kind: DestinationKind.phone,
    provider: 'MTN MoMo',
    identifier: '0788123456',
    nickname: nickname,
    note: note,
  );

  void pay(String id, int key, {String? description}) =>
      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 1000 + key,
        beneficiaryId: id,
        counterpartyName: 'Annette Mukamana',
        description: description,
        idempotencyKey: 'pay-$key',
        occurredAt: DateTime.utc(2026, 11, 1 + key, 9),
      );

  Future<void> pump(
    WidgetTester tester,
    String id, {
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: id),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows what is saved about the beneficiary', (tester) async {
    await pump(tester, add(nickname: 'Nettie', note: 'School support'));

    expect(find.text('Beneficiary details'), findsOneWidget);
    expect(find.text('AM'), findsOneWidget);
    expect(find.text('Annette Mukamana'), findsOneWidget);
    expect(find.text('Person'), findsOneWidget);
    expect(find.text('Active'), findsOneWidget);
    expect(find.text('Pay to'), findsOneWidget);
    expect(find.text('+250 788 123 456'), findsOneWidget);
    expect(find.text('MTN MoMo'), findsOneWidget);
    expect(find.text('Nettie'), findsOneWidget);
    expect(find.text('5 Nov 2026'), findsOneWidget);
    expect(find.text('School support'), findsOneWidget);
  });

  testWidgets('leaves out what is not saved', (tester) async {
    await pump(tester, add());

    for (final label in ['Nickname', 'Note', 'Favorite tags']) {
      expect(find.text(label), findsNothing);
    }
    expect(find.text('No payments recorded yet.'), findsOneWidget);
    expect(find.text('See all'), findsNothing);
  });

  testWidgets('the only actions are at the bottom, and sending is off', (
    tester,
  ) async {
    await pump(tester, add());

    expect(find.byType(FilledButton), findsOneWidget);
    expect(find.byType(OutlinedButton), findsOneWidget);
    final send = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(send.onPressed, isNull);
    expect(find.text('Send money'), findsOneWidget);
    expect(find.text('Archive'), findsNothing);

    final screenHeight = tester.getSize(find.byType(Scaffold)).height;
    final edit = tester.getTopLeft(find.byType(OutlinedButton));
    expect(edit.dy, greaterThan(screenHeight * 0.8));
  });

  testWidgets('recent activity shows only this beneficiary, newest first', (
    tester,
  ) async {
    final id = add();
    pay(id, 1);
    pay(id, 2, description: 'School fees');
    ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 7777,
      counterpartyName: 'Someone else',
      idempotencyKey: 'other',
    );
    await pump(tester, id);

    expect(find.text('−RWF 7,777'), findsNothing);
    expect(find.text('School fees'), findsOneWidget);
    expect(find.text('Payment'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('School fees')).dy,
      lessThan(tester.getTopLeft(find.text('Payment')).dy),
    );
  });

  testWidgets('four payments need no See all', (tester) async {
    final id = add();
    for (var key = 1; key <= 4; key++) {
      pay(id, key);
    }
    await pump(tester, id);

    expect(find.text('See all'), findsNothing);
  });

  testWidgets('See all shows every payment to them', (tester) async {
    final id = add();
    for (var key = 1; key <= 5; key++) {
      pay(id, key);
    }
    await pump(tester, id);
    await tester.tap(find.text('See all'));
    await tester.pumpAndSettle();

    expect(find.text('Paid to Annette Mukamana'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('−RWF 1,001'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('−RWF 1,001'), findsOneWidget);
  });

  testWidgets('opens a payment from recent activity', (tester) async {
    final id = add();
    pay(id, 1);
    await pump(tester, id);

    await tester.tap(find.text('Payment'));
    await tester.pumpAndSettle();

    expect(find.text('Payment details'), findsOneWidget);
  });

  testWidgets('an archived beneficiary offers only restoring', (tester) async {
    final id = add();
    ledger.beneficiaries.archive(id);
    await pump(tester, id);

    expect(find.text('Archived'), findsOneWidget);
    expect(find.text('Send money'), findsNothing);
    expect(find.text('Edit beneficiary'), findsNothing);

    await tester.tap(find.text('Restore beneficiary'));
    await tester.pumpAndSettle();

    expect(find.text('Active'), findsOneWidget);
    expect(ledger.beneficiaries.byId(id).isArchived, isFalse);
  });

  testWidgets('restoring explains a number that is now taken', (tester) async {
    final id = add();
    ledger.beneficiaries.archive(id);
    ledger.beneficiaries.add(
      name: 'Bosco',
      partyType: PartyType.person,
      kind: DestinationKind.phone,
      provider: 'MTN MoMo',
      identifier: '0788123456',
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: id),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Restore beneficiary'));
    await tester.pumpAndSettle();

    expect(find.textContaining('already saved for Bosco'), findsOneWidget);
    expect(find.text('Archived'), findsOneWidget);
  });

  testWidgets('fits a compact phone at large text', (tester) async {
    final id = add(nickname: 'A rather long nickname', note: 'A longer note');
    for (var key = 1; key <= 5; key++) {
      pay(id, key, description: 'A long description of a payment');
    }
    await pump(tester, id, textScale: 2);

    expect(tester.takeException(), isNull);
    expect(find.text('Send money'), findsOneWidget);
  });

  group('a merchant\'s location', () {
    String addShop() => ledger.beneficiaries.add(
      name: 'Test Shop',
      partyType: PartyType.business,
      kind: DestinationKind.merchantCode,
      provider: 'MTN MoMo',
      identifier: '123456',
    );

    // Made-up readings, as merchant places keeps them.
    void placeAt(String code, double latitude, double longitude, String at) =>
        database.db.execute(
          'INSERT INTO merchant_places (id, merchant_code, latitude, '
          'longitude, accuracy_m, recorded_at) VALUES (?, ?, ?, ?, 12, ?)',
          ['place:$at', code, latitude, longitude, at],
        );

    testWidgets('shows where it was last paid, and copies it', (tester) async {
      final id = addShop();
      placeAt('123456', -1.9, 30.1, '2026-11-01T09:00:00.000Z');
      placeAt('123456', -1.950123, 30.058456, '2026-11-03T09:00:00.000Z');
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await pump(tester, id);

      expect(find.text('Location'), findsOneWidget);
      expect(find.text('-1.95012, 30.05846'), findsOneWidget);

      await tester.tap(find.text('Location'));
      await tester.pumpAndSettle();
      expect(copied, '-1.95012, 30.05846');
      expect(find.text('Location copied'), findsOneWidget);
    });

    testWidgets('a named place shows its name over the coordinates', (
      tester,
    ) async {
      final id = addShop();
      placeAt('123456', -1.95, 30.06, '2026-11-03T09:00:00.000Z');
      database.db.execute(
        "UPDATE merchant_places SET place_name = 'KG 7 Ave, Kimihurura'",
      );
      await pump(tester, id);

      expect(
        find.text('KG 7 Ave, Kimihurura\n-1.95000, 30.06000'),
        findsOneWidget,
      );
    });

    testWidgets('without a place, there is no location', (tester) async {
      await pump(tester, addShop());

      expect(find.text('Location'), findsNothing);
    });
  });
}
