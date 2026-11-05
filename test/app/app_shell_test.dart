import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/app_shell.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_app_lock.dart';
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
    double height = 1000,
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
            appLock: unlockedAppLock(),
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
    type: TrackedAccountType.mobileWallet,
    institution: 'MTN MoMo',
    fundingProvider: 'MTN MoMo',
    openingBalanceMinor: 1000,
  );

  testWidgets('shows five labelled tabs, in order, and opens on Pay', (
    tester,
  ) async {
    await pump(tester);

    expect(find.byType(NavigationDestination), findsNWidgets(5));
    final labels = ['Home', 'Pay', 'Insights', 'Activities', 'More'];
    final positions = [
      for (final label in labels)
        tester
            .getCenter(
              find.descendant(
                of: find.byType(NavigationBar),
                matching: find.text(label),
              ),
            )
            .dx,
    ];
    expect(positions, orderedEquals([...positions]..sort()));

    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, 1);
    expect(find.text('Add an MTN MoMo wallet first'), findsOneWidget);
  });

  testWidgets('Pay has no back arrow when it is the first screen', (
    tester,
  ) async {
    addWallet('MoMo');
    await pump(tester);

    expect(find.byType(BackButton), findsNothing);
    expect(find.text('Continue'), findsOneWidget);
  });

  testWidgets('Pay says where to add a wallet when there is none', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('In More, under Accounts.'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });

  testWidgets('Home doesn\'t show the accounts', (tester) async {
    addWallet('MoMo');
    await pump(tester);

    await openTab(tester, 'Home');

    expect(find.text('Home is coming'), findsOneWidget);
    expect(find.text('Total balance'), findsNothing);
    expect(find.text('Your accounts'), findsNothing);
    expect(find.text('MoMo'), findsNothing);
  });

  testWidgets('Insights is a placeholder with no made-up numbers', (
    tester,
  ) async {
    addWallet('MoMo');
    await pump(tester);

    await openTab(tester, 'Insights');

    expect(find.text('Insights are coming'), findsOneWidget);
    expect(find.textContaining('RWF'), findsNothing);
  });

  testWidgets('More opens Settings, with the fingerprint switch', (
    tester,
  ) async {
    await pump(tester);
    await openTab(tester, 'More');

    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Fingerprint'), findsOneWidget);
  });

  testWidgets('More opens Accounts and marks the rest unavailable', (
    tester,
  ) async {
    await pump(tester);
    await openTab(tester, 'More');

    for (final label in ['Categories', 'Data export']) {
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
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'rent');
    await tester.pump();

    await openTab(tester, 'Pay');
    await openTab(tester, 'Activities');

    expect(find.text('rent'), findsOneWidget);
  });

  testWidgets('a tab shows what changed while it was closed', (tester) async {
    await pump(tester);
    expect(find.text('Add an MTN MoMo wallet first'), findsOneWidget);
    await openTab(tester, 'Activities');
    expect(find.text('Opening balance'), findsNothing);

    addWallet('MoMo');
    await openTab(tester, 'Pay');
    expect(find.text('Add an MTN MoMo wallet first'), findsNothing);
    expect(find.text('MoMo'), findsOneWidget);

    await openTab(tester, 'Activities');
    expect(find.text('Opening balance'), findsOneWidget);
  });

  testWidgets('back returns to Pay before leaving the app', (tester) async {
    await pump(tester);
    await openTab(tester, 'Insights');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, 1);
    expect(find.text('Insights are coming'), findsNothing);
  });

  testWidgets('every tab fits a compact phone at large text', (tester) async {
    addWallet('MoMo');
    await pump(tester, textScale: 2);

    for (final label in ['Activities', 'More', 'Home', 'Insights', 'Pay']) {
      await openTab(tester, label);
      expect(tester.takeException(), isNull);
    }
  });
}
