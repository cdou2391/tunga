import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/app_shell.dart';
import 'package:ranga/app/home_screen.dart';
import 'package:ranga/beneficiaries/beneficiary_types.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/transactions/add_transaction_screen.dart';

import '../support/fake_app_lock.dart';
import '../support/test_database.dart';

class FakePrivacyStore implements BalancePrivacyStore {
  bool hidden = false;

  @override
  Future<bool> isHidden() async => hidden;

  @override
  Future<void> setHidden(bool isHidden) async => hidden = isHidden;
}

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
    BalancePrivacyStore? privacyStore,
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
            privacyStore: privacyStore ?? FakePrivacyStore(),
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

  var recipientCount = 0;

  void addRecipient(String name) => ledger.beneficiaries.add(
    name: name,
    partyType: PartyType.person,
    kind: DestinationKind.phone,
    provider: 'MTN MoMo',
    identifier: '078812345${recipientCount++}',
  );

  void addOtherAccounts() {
    final savings = ledger.createAccount(
      name: 'Savings',
      type: TrackedAccountType.bank,
      institution: 'BPR Bank',
      openingBalanceMinor: 5000,
    );
    ledger.createAccount(
      name: 'Card',
      type: TrackedAccountType.creditCard,
      openingBalanceMinor: 2000,
    );
    ledger.setFavorite(savings);
  }

  int selectedTab(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

  testWidgets('Home shows net worth, assets and liabilities', (tester) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);

    await openTab(tester, 'Home');

    expect(find.text('Net worth'), findsOneWidget);
    expect(find.text('RWF 4,000'), findsOneWidget);
    expect(find.text('Assets'), findsOneWidget);
    expect(find.text('RWF 6,000'), findsOneWidget);
    expect(find.text('Liabilities'), findsOneWidget);
    expect(find.text('RWF 2,000'), findsOneWidget);
  });

  testWidgets('Home swipes through the accounts, favorite first', (
    tester,
  ) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);
    await openTab(tester, 'Home');

    expect(find.text('Savings'), findsOneWidget);
    expect(find.text('MoMo'), findsNothing);

    await tester.fling(find.text('Savings'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Savings'), findsNothing);
  });

  testWidgets('Home opens an account and all the accounts', (tester) async {
    addWallet('MoMo');
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('MoMo'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('View all').first);
    await tester.pumpAndSettle();
    expect(find.text('Your accounts'), findsOneWidget);
  });

  testWidgets('Home with no accounts asks for one', (tester) async {
    await pump(tester);
    await openTab(tester, 'Home');

    expect(find.text('Add your first account'), findsOneWidget);
    expect(find.text('RWF 0'), findsNWidgets(3));

    await tester.tap(find.text('Add account'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Home shows a new account straight away', (tester) async {
    await pump(tester);
    addWallet('MoMo');

    await openTab(tester, 'Home');

    expect(find.text('MoMo'), findsOneWidget);
    expect(find.text('RWF 1,000'), findsWidgets);
  });

  testWidgets('hiding balances hides them all, and is remembered', (
    tester,
  ) async {
    addWallet('MoMo');
    final store = FakePrivacyStore();
    await pump(tester, privacyStore: store);
    await openTab(tester, 'Home');

    await tester.tap(find.byTooltip('Hide balances'));
    await tester.pumpAndSettle();

    expect(find.textContaining('1,000'), findsNothing);
    expect(find.text('RWF ••••••'), findsNWidgets(4));
    expect(store.hidden, isTrue);

    await tester.tap(find.byTooltip('Show balances'));
    await tester.pumpAndSettle();

    expect(find.text('RWF ••••••'), findsNothing);
    expect(store.hidden, isFalse);
  });

  testWidgets('balances stay hidden when the app opens again', (tester) async {
    addWallet('MoMo');
    await pump(tester, privacyStore: FakePrivacyStore()..hidden = true);
    await openTab(tester, 'Home');

    expect(find.textContaining('1,000'), findsNothing);
    expect(find.byTooltip('Show balances'), findsOneWidget);
  });

  testWidgets('quick send starts a payment to that person', (tester) async {
    addWallet('MoMo');
    addRecipient('Annette Mukamana');
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Annette'));
    await tester.pumpAndSettle();

    expect(selectedTab(tester), 1);
    expect(find.text('Annette Mukamana'), findsOneWidget);
  });

  testWidgets('Home fits the eye button and quick send on a compact phone', (
    tester,
  ) async {
    addWallet('MoMo');
    for (final name in ['Ann A', 'Ben B', 'Cal C', 'Dee D', 'Eve E']) {
      addRecipient(name);
    }
    await pump(tester);
    await openTab(tester, 'Home');

    expect(
      tester.getCenter(find.byTooltip('Hide balances')).dx,
      greaterThanOrEqualTo(300),
    );
    expect(find.text('Eve'), findsOneWidget);
    expect(tester.getTopRight(find.text('Add')).dx, lessThan(344));
  });

  testWidgets('quick send can add someone', (tester) async {
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('Home\'s Send money and Pay open that kind of payment', (
    tester,
  ) async {
    addWallet('MoMo');
    await pump(tester);

    await openTab(tester, 'Home');
    await tester.tap(find.text('Pay').first);
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 1);
    expect(find.text('Merchant'), findsOneWidget);

    await openTab(tester, 'Home');
    await tester.tap(find.text('Send\nmoney'));
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 1);
    expect(find.text('Merchant'), findsNothing);
    expect(find.text('Momo'), findsOneWidget);
  });

  testWidgets('Add transaction opens the form', (tester) async {
    addWallet('MoMo');
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Add\ntransaction'));
    await tester.pumpAndSettle();

    expect(find.byType(AddTransactionScreen), findsOneWidget);
  });

  testWidgets('Home\'s unsupported actions do nothing', (tester) async {
    addWallet('MoMo');
    await pump(tester);
    await openTab(tester, 'Home');

    for (final label in ['Scan QR', 'Airtime']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(selectedTab(tester), 0);
    }
    final bell = tester.widget<IconButton>(
      find.widgetWithIcon(IconButton, Icons.notifications_none),
    );
    expect(bell.onPressed, isNull);
  });

  testWidgets('the profile button opens More', (tester) async {
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();

    expect(selectedTab(tester), 4);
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
