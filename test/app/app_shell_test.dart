import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/app_shell.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });

  tearDown(() => database.dispose());

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    double width = 360,
    double height = 780,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: AppShell(
            ledger: ledger,
            payments: PaymentOrchestrator(
              database.db,
              ledger,
              const RailRegistry([]),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  String addWallet(String name) => ledger.createAccount(
    name: name,
    type: TrackedAccountType.cash,
    openingBalanceMinor: 1000,
  );

  testWidgets('shows four labelled tabs and opens on the accounts', (
    tester,
  ) async {
    await pump(tester);

    expect(find.byType(NavigationDestination), findsNWidgets(4));
    for (final label in ['Home', 'Pay', 'Activities', 'More']) {
      expect(find.text(label), findsOneWidget);
    }
    expect(find.text('Insights'), findsNothing);
    expect(find.text('Accounts'), findsOneWidget);
  });

  testWidgets('Pay asks for a wallet when there is none', (tester) async {
    await pump(tester);
    await openTab(tester, 'Pay');

    expect(find.text('Add an MTN MoMo wallet first'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('More opens Accounts and marks the rest unavailable', (
    tester,
  ) async {
    await pump(tester);
    await openTab(tester, 'More');

    for (final label in ['Categories', 'Data export', 'Settings']) {
      final row = tester.widget<ListTile>(
        find.ancestor(of: find.text(label), matching: find.byType(ListTile)),
      );
      expect(row.enabled, isFalse);
    }

    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();

    expect(find.text('Add your first account'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('a tab keeps its search when another tab opens', (tester) async {
    await pump(tester);
    await openTab(tester, 'Activities');
    await tester.enterText(find.byType(TextField).first, 'rent');
    await tester.pump();

    await openTab(tester, 'Pay');
    await openTab(tester, 'Activities');

    expect(find.text('rent'), findsOneWidget);
  });

  testWidgets('a tab shows what changed while it was closed', (tester) async {
    await pump(tester);
    await openTab(tester, 'Activities');
    expect(find.text('Wallet'), findsNothing);

    addWallet('Wallet');
    await openTab(tester, 'Home');
    expect(find.text('Wallet'), findsWidgets);

    await openTab(tester, 'Activities');
    expect(find.text('Opening balance'), findsOneWidget);
  });

  testWidgets('back returns to Home before leaving the app', (tester) async {
    await pump(tester);
    await openTab(tester, 'Pay');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(find.text('Add an MTN MoMo wallet first'), findsNothing);
    expect(find.text('Accounts'), findsOneWidget);
  });

  testWidgets('every tab fits a compact phone at large text', (tester) async {
    await pump(tester, textScale: 2);

    for (final label in ['Pay', 'Activities', 'More', 'Home']) {
      await openTab(tester, label);
      expect(tester.takeException(), isNull);
    }
  });
}
