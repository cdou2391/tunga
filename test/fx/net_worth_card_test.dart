import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/app_shell.dart';
import 'package:tunga/app/home_screen.dart';
import 'package:tunga/fx/reporting_currency.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/test_database.dart';

class _ShownPrivacy implements BalancePrivacyStore {
  @override
  Future<bool> isHidden() async => false;

  @override
  Future<void> setHidden(bool isHidden) async {}
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String dollars;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 100000,
    );
    dollars = ledger.createAccount(
      name: 'Dollars',
      type: TrackedAccountType.bank,
      currency: 'USD',
      openingBalanceMinor: 10000,
    );
  });

  tearDown(() => database.dispose());

  Future<void> pump(WidgetTester tester, {String currency = 'RWF'}) async {
    tester.view.physicalSize = const Size(360, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final reporting = ReportingCurrency();
    await reporting.set(currency);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: AppShell(
          ledger: ledger,
          payments: PaymentOrchestrator(
            database.db,
            ledger,
            const RailRegistry([]),
          ),
          appLock: unlockedAppLock(),
          appTheme: AppTheme(store: FakeAppThemeStore()),
          privacyStore: _ShownPrivacy(),
          reportingCurrency: reporting,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void publish(String rwfPerUsd) => ledger.rates.save(
    provider: 'Test',
    base: 'USD',
    effectiveAt: DateTime.utc(2026, 11, 7, 12),
    rates: {'RWF': rwfPerUsd},
  );

  testWidgets('without a rate, says what the total leaves out', (tester) async {
    await pump(tester);

    expect(find.text('RWF 100,000'), findsWidgets);
    expect(find.text('Leaves out USD: no rate yet'), findsOneWidget);
  });

  testWidgets('with a rate, adds everything up and says how old it is', (
    tester,
  ) async {
    publish('1450');
    await pump(tester);

    expect(find.text('RWF 245,000'), findsWidgets);
    expect(find.textContaining('Rates from 7 Nov 2026'), findsOneWidget);
    expect(find.textContaining('Leaves out'), findsNothing);
  });

  testWidgets('shows the total in the chosen currency', (tester) async {
    publish('1450');
    await pump(tester, currency: 'USD');

    // RWF 100,000 is USD 68.97, with USD 100.00 already in dollars.
    expect(find.text('USD 168.97'), findsWidgets);
  });

  testWidgets('Settings through the menu changes Home reporting currency', (
    tester,
  ) async {
    publish('1450');
    await pump(tester);
    await tester.tap(find.byTooltip('Menu').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Settings'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Totals in'));
    await tester.tap(find.text('Totals in'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USD'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();

    expect(find.text('USD 168.97'), findsWidgets);
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Totals in'), findsOneWidget);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'Totals in'),
        matching: find.text('USD'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('an account left out of net worth isn\'t in the total', (
    tester,
  ) async {
    ledger.updateAccount(
      accountId: dollars,
      name: 'Dollars',
      countsInNetWorth: false,
    );
    await pump(tester);

    expect(find.text('RWF 100,000'), findsWidgets);
    expect(find.textContaining('Leaves out'), findsNothing);
  });
}
