import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/widgets/motion.dart';
import 'package:tunga/app/app_menu.dart';
import 'package:tunga/app/app_shell.dart';
import 'package:tunga/app/tunga_nav_bar.dart';
import 'package:tunga/app/home_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_form_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/export/data_export_screen.dart';
import 'package:tunga/budgets/budget_types.dart';
import 'package:tunga/insights/insights_screen.dart';
import 'package:tunga/insights/insights_tabs.dart';
import 'package:tunga/insights/to_spend.dart';
import 'package:tunga/ledger/currency.dart';
import 'package:tunga/insights/month_bounds.dart';
import 'package:tunga/insights/month_start_setting.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/notifications/service_notice_book.dart';
import 'package:tunga/notifications/service_notices_screen.dart';
import 'package:tunga/payments/merchant_qr.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/planned/plan_form_screen.dart';
import 'package:tunga/planned/planned_types.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/transactions/activity_tile.dart';
import 'package:tunga/transactions/add_transaction_screen.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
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
    QrScanner? scanner,
    MonthStartSetting? monthStart,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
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
            appTheme: AppTheme(store: FakeAppThemeStore()),
            privacyStore: privacyStore ?? FakePrivacyStore(),
            scanner: scanner ?? _FakeScanner(),
            monthStart: monthStart,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester) async {
    await tester.tap(find.byTooltip('Menu').hitTestable().first);
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(of: find.byType(TungaNavBar), matching: find.text(label)),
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

  testWidgets('shows five labelled tabs, in order, and opens on Home', (
    tester,
  ) async {
    await pump(tester);

    expect(
      tester.widget<TungaNavBar>(find.byType(TungaNavBar)).items,
      hasLength(5),
    );
    final labels = ['Home', 'Insights', 'Pay', 'Activity', 'Budgets'];
    final positions = [
      for (final label in labels)
        tester
            .getCenter(
              find.descendant(
                of: find.byType(TungaNavBar),
                matching: find.text(label),
              ),
            )
            .dx,
    ];
    expect(positions, orderedEquals([...positions]..sort()));

    final bar = tester.widget<TungaNavBar>(find.byType(TungaNavBar));
    expect(bar.selectedIndex, 0);
    expect(find.text('Your money\nstarts here.'), findsOneWidget);
  });

  group('the Pay button in the bar', () {
    Finder inBar(String label) => find.descendant(
      of: find.byType(TungaNavBar),
      matching: find.text(label),
    );

    Material pill(WidgetTester tester) => tester.widget<Material>(
      find.ancestor(of: inBar('Pay'), matching: find.byType(Material)).first,
    );

    testWidgets('is wider than the other tabs', (tester) async {
      await pump(tester);

      final pay = find
          .ancestor(of: inBar('Pay'), matching: find.byType(Material))
          .first;
      final home = find
          .ancestor(of: inBar('Home'), matching: find.byType(InkWell))
          .first;
      expect(
        tester.getSize(pay).width,
        greaterThan(tester.getSize(home).width),
      );
    });

    testWidgets('is filled on other screens, and outlined on Pay', (
      tester,
    ) async {
      await pump(tester);
      expect(pill(tester).color, TungaColors.primaryFill);

      await openTab(tester, 'Pay');

      expect(pill(tester).color, Colors.transparent);
      final shape = pill(tester).shape! as RoundedRectangleBorder;
      expect(shape.side.color, TungaColors.primary);

      await openTab(tester, 'Activity');

      expect(pill(tester).color, TungaColors.primaryFill);
    });

    testWidgets('the open tab is in primary text, and the others aren\'t', (
      tester,
    ) async {
      await pump(tester);
      Color? tabColor(String label) =>
          tester.widget<Text>(inBar(label)).style?.color;

      expect(tabColor('Home'), TungaColors.text);
      expect(tabColor('Insights'), TungaColors.secondaryText);

      await openTab(tester, 'Activity');

      expect(tabColor('Home'), TungaColors.secondaryText);
      expect(tabColor('Activity'), TungaColors.text);
    });
  });

  testWidgets('Pay has no back arrow when it is the first screen', (
    tester,
  ) async {
    addWallet('MoMo');
    await pump(tester);
    await openTab(tester, 'Pay');

    expect(find.byType(BackButton), findsNothing);
    expect(find.byKey(const ValueKey('keypad-next')), findsOneWidget);
  });

  testWidgets('Pay says where to add a wallet when there is none', (
    tester,
  ) async {
    await pump(tester);
    await openTab(tester, 'Pay');

    expect(find.text('In the menu, under Accounts.'), findsOneWidget);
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
      tester.widget<TungaNavBar>(find.byType(TungaNavBar)).selectedIndex;

  testWidgets('Home shows net worth, assets and liabilities', (tester) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);

    await openTab(tester, 'Home');

    expect(find.text('NET WORTH'), findsOneWidget);
    // The hero shows the currency as its own small prefix.
    expect(find.text('4,000'), findsOneWidget);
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
    expect(find.text('Card'), findsNothing);

    await tester.fling(find.text('Savings'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Savings'), findsNothing);
    expect(find.text('Card'), findsOneWidget);

    await tester.fling(find.text('Card'), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Savings'), findsOneWidget);
    expect(find.text('Card'), findsNothing);
  });

  testWidgets('balances show as they are, on every card, at once', (
    tester,
  ) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);
    await openTab(tester, 'Home');

    // Nothing counts up: a balance is there to read straight away.
    expect(find.byType(CountUp), findsNothing);

    await tester.fling(find.text('Savings'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(find.byType(CountUp), findsNothing);
  });

  testWidgets('a short drag settles back on the same account', (tester) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.timedDrag(
      find.text('Savings'),
      const Offset(-40, 0),
      const Duration(seconds: 1),
    );
    await tester.pumpAndSettle();

    expect(find.text('Savings'), findsOneWidget);
    expect(find.text('MoMo'), findsNothing);
  });

  testWidgets('the card coming forward moves and fades in between', (
    tester,
  ) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.fling(find.text('Savings'), const Offset(-60, 0), 1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));

    expect(find.text('Savings'), findsOneWidget);
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpAndSettle();
    expect(find.text('Savings'), findsNothing);
  });

  testWidgets('with reduced motion it switches straight away', (tester) async {
    addWallet('MoMo');
    addOtherAccounts();
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.fling(find.text('Savings'), const Offset(-300, 0), 1000);
    await tester.pump();

    expect(find.text('Savings'), findsNothing);
  });

  testWidgets('tapping the top account after a swipe opens that one', (
    tester,
  ) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);
    await openTab(tester, 'Home');
    await tester.fling(find.text('Savings'), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Card'));
    await tester.pumpAndSettle();

    expect(find.byType(TungaNavBar), findsNothing);
    expect(find.text('Card'), findsWidgets);
  });

  testWidgets('Home keeps the gutter, with the next account peeking', (
    tester,
  ) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);
    await openTab(tester, 'Home');

    // The screen is 360 wide, with a gutter of 22.
    const gutter = 338.0;
    double cardRight(String name) => tester
        .getRect(
          find.ancestor(of: find.text(name), matching: find.byType(InkWell)),
        )
        .right;

    // The "View all" arrows; the one inside the spend pill isn't at the edge.
    final arrows = find.descendant(
      of: find.ancestor(
        of: find.text('View all'),
        matching: find.byType(InkWell),
      ),
      matching: find.byIcon(Icons.chevron_right),
    );
    expect(arrows, findsAtLeastNWidgets(2));
    // The arrow's box goes past the gutter by the space drawn around its tip.
    for (final arrow in arrows.evaluate()) {
      expect(tester.getRect(find.byWidget(arrow.widget).first).right, 344);
    }

    // With another account after it, the top card leaves room for its edge.
    expect(cardRight('Savings'), closeTo(gutter - 24, 1));
    for (final name in ['Savings', 'Card']) {
      await tester.fling(find.text(name), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text(name), findsNothing);
    }
    // The last one reaches the gutter.
    expect(cardRight('MoMo'), closeTo(gutter, 1));
  });

  group('recent transactions on Home', () {
    String addIncome(String wallet, String description, int minutesAgo) =>
        ledger.recordIncome(
          accountId: wallet,
          amountMinor: 100 + minutesAgo,
          idempotencyKey: description,
          description: description,
          occurredAt: DateTime.now().subtract(Duration(minutes: minutesAgo)),
        );

    Future<void> showRecent(WidgetTester tester) async {
      await tester.scrollUntilVisible(
        find.text('Recent transactions'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
    }

    testWidgets('shows only the 5 latest, newest first', (tester) async {
      final wallet = addWallet('MoMo');
      for (var i = 1; i <= 7; i++) {
        addIncome(wallet, 'Item $i', i);
      }
      await pump(tester, height: 1600);
      await openTab(tester, 'Home');
      await showRecent(tester);

      for (var i = 1; i <= 5; i++) {
        expect(find.text('Item $i'), findsOneWidget);
      }
      expect(find.text('Item 6'), findsNothing);
      expect(find.text('Item 7'), findsNothing);
      expect(
        tester.getTopLeft(find.text('Item 1')).dy,
        lessThan(tester.getTopLeft(find.text('Item 2')).dy),
      );
    });

    testWidgets('leaves out opening balances', (tester) async {
      addWallet('MoMo');
      await pump(tester, height: 1600);
      await openTab(tester, 'Home');
      await showRecent(tester);

      expect(find.text('No transactions yet.'), findsOneWidget);
      expect(find.text('Opening balance'), findsNothing);
    });

    testWidgets('a line opens that transaction', (tester) async {
      final wallet = addWallet('MoMo');
      addIncome(wallet, 'Salary', 1);
      await pump(tester, height: 1600);
      await openTab(tester, 'Home');
      await showRecent(tester);

      await tester.tap(find.text('Salary'));
      await tester.pumpAndSettle();

      expect(find.byType(TungaNavBar), findsNothing);
      expect(find.text('Salary'), findsWidgets);
    });

    testWidgets('View all opens Activities', (tester) async {
      addWallet('MoMo');
      await pump(tester, height: 1600);
      await openTab(tester, 'Home');
      await showRecent(tester);

      await tester.tap(find.text('View all').last);
      await tester.pumpAndSettle();

      expect(selectedTab(tester), 3);
    });

    testWidgets('a new transaction shows on coming back', (tester) async {
      final wallet = addWallet('MoMo');
      await pump(tester, height: 1600);
      await openTab(tester, 'Pay');
      addIncome(wallet, 'Salary', 1);

      await openTab(tester, 'Home');
      await showRecent(tester);

      expect(find.text('Salary'), findsOneWidget);
    });

    testWidgets('hiding balances hides these amounts too', (tester) async {
      final wallet = addWallet('MoMo');
      addIncome(wallet, 'Salary', 1);
      await pump(tester, height: 1600);
      await openTab(tester, 'Home');

      await tester.tap(find.byTooltip('Hide balances'));
      await tester.pumpAndSettle();
      await showRecent(tester);

      expect(find.text('Salary'), findsOneWidget);
      // The net worth figure and this amount.
      expect(find.text('••••••'), findsNWidgets(2));
      expect(find.textContaining('101'), findsNothing);
    });
  });

  testWidgets('Home opens an account and all the accounts', (tester) async {
    addWallet('MoMo');
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('MoMo'));
    await tester.pumpAndSettle();
    expect(find.byType(TungaNavBar), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('View all').first);
    await tester.pumpAndSettle();
    expect(find.text('Your accounts'), findsOneWidget);
  });

  testWidgets('Home with no accounts says where to start, not a zero', (
    tester,
  ) async {
    await pump(tester);
    await openTab(tester, 'Home');

    expect(find.text('Your money\nstarts here.'), findsOneWidget);
    expect(find.text('Find accounts from SMS'), findsOneWidget);
    expect(find.text('NET WORTH'), findsNothing);
    expect(find.text('0'), findsNothing);
    expect(find.text('Accounts'), findsNothing);

    await tester.tap(find.text('Add an account'));
    await tester.pumpAndSettle();
    expect(find.byType(TungaNavBar), findsNothing);
  });

  testWidgets('Home shows a new account straight away', (tester) async {
    await pump(tester);
    await openTab(tester, 'Pay');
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
    expect(find.text('••••••'), findsOneWidget);
    expect(find.text('RWF ••••••'), findsNWidgets(3));
    expect(store.hidden, isTrue);

    await tester.tap(find.byTooltip('Show balances'));
    await tester.pumpAndSettle();

    expect(find.text('RWF ••••••'), findsNothing);
    expect(store.hidden, isFalse);
  });

  testWidgets('hiding amounts on Insights hides them on Home, and back', (
    tester,
  ) async {
    addWallet('MoMo');
    final store = FakePrivacyStore();
    await pump(tester, privacyStore: store);
    await openTab(tester, 'Insights');

    await tester.tap(find.byTooltip('Hide amounts'));
    await tester.pumpAndSettle();
    expect(store.hidden, isTrue);

    await openTab(tester, 'Home');
    expect(find.textContaining('1,000'), findsNothing);
    await tester.tap(find.byTooltip('Show balances'));
    await tester.pumpAndSettle();

    await openTab(tester, 'Insights');
    expect(find.byTooltip('Hide amounts'), findsOneWidget);
  });

  testWidgets('balances stay hidden when the app opens again', (tester) async {
    addWallet('MoMo');
    await pump(tester, privacyStore: FakePrivacyStore()..hidden = true);
    await openTab(tester, 'Home');

    expect(find.textContaining('1,000'), findsNothing);
    expect(find.byTooltip('Show balances'), findsOneWidget);
  });

  testWidgets('balances hidden in Settings are hidden on Home', (tester) async {
    addWallet('MoMo');
    final store = FakePrivacyStore();
    await pump(tester, privacyStore: store);
    await openTab(tester, 'Home');
    expect(find.byTooltip('Hide balances'), findsOneWidget);

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    final hide = find.widgetWithText(SwitchListTile, 'Hide balances');
    expect(tester.widget<SwitchListTile>(hide).value, isFalse);
    await tester.tap(hide);
    await tester.pumpAndSettle();
    expect(store.hidden, isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.byTooltip('Show balances'), findsOneWidget);
    expect(find.textContaining('1,000'), findsNothing);
  });

  testWidgets('quick send starts a payment to that person', (tester) async {
    addWallet('MoMo');
    addRecipient('Annette Mukamana');
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Annette'));
    await tester.pumpAndSettle();

    expect(selectedTab(tester), 2);
    expect(find.text('Annette Mukamana'), findsOneWidget);
  });

  testWidgets('quick send shows the most paid this past month first', (
    tester,
  ) async {
    final wallet = addWallet('MoMo');
    // Its own numbers, so the shared count stays single-digit for others.
    for (final (i, name) in [
      'Ann A',
      'Ben B',
      'Cal C',
      'Dee D',
      'Eve E',
      'Fay F',
    ].indexed) {
      ledger.beneficiaries.add(
        name: name,
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '078800000$i',
      );
    }
    final now = DateTime.now();
    var key = 0;
    void pay(String name, int daysAgo) => ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 10,
      beneficiaryId: ledger.beneficiaries
          .active()
          .firstWhere((saved) => saved.displayName == name)
          .id,
      idempotencyKey: 'quick-${key++}',
      occurredAt: now.subtract(Duration(days: daysAgo)),
    );
    // Fay was paid least recently, but most often.
    for (final daysAgo in [12, 11, 10]) {
      pay('Fay F', daysAgo);
    }
    pay('Ann A', 2);
    for (final name in ['Ann A', 'Ben B', 'Cal C', 'Dee D', 'Eve E']) {
      pay(name, 1);
    }
    await pump(tester);
    await openTab(tester, 'Home');

    final fay = tester.getTopLeft(find.text('Fay'));
    expect(fay.dx, lessThan(tester.getTopLeft(find.text('Ann')).dx));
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
    // There's clear space between people, and the rest scrolls into view.
    final step =
        tester.getCenter(find.text('BB')).dx -
        tester.getCenter(find.text('AA')).dx;
    // 52 wide circles, with at least 16 between them.
    expect(step, greaterThanOrEqualTo(52 + 16));
    await tester.drag(find.text('Ann'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopRight(find.text('Add')).dx, lessThan(360));
  });

  testWidgets('quick send can add someone', (tester) async {
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.byType(TungaNavBar), findsNothing);
  });

  testWidgets('Home\'s Send and Pay open that kind of payment', (tester) async {
    addWallet('MoMo');
    await pump(tester);

    await openTab(tester, 'Home');
    await tester.tap(find.text('Pay').first);
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 2);
    expect(find.text('Merchant'), findsOneWidget);

    await openTab(tester, 'Home');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 2);
    expect(find.text('Merchant'), findsNothing);
    expect(find.text('Number, code or account'), findsOneWidget);
  });

  testWidgets('Record opens the transaction form', (tester) async {
    addWallet('MoMo');
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Record'));
    await tester.pumpAndSettle();

    expect(find.byType(AddTransactionScreen), findsOneWidget);
  });

  testWidgets('Home\'s Scan QR scans, then pays that merchant', (tester) async {
    addWallet('MoMo');
    final scanner = _FakeScanner('000123@momopay');
    await pump(tester, scanner: scanner);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Scan QR'));
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 2);
    expect(find.text('Merchant'), findsOneWidget);
    expect(find.text('000123'), findsOneWidget);
    expect(scanner.opened, 1);
  });

  testWidgets('backing out of Home\'s scan leaves Pay on Merchant', (
    tester,
  ) async {
    addWallet('MoMo');
    final scanner = _FakeScanner();
    await pump(tester, scanner: scanner);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Scan QR'));
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 2);
    expect(find.text('Merchant'), findsOneWidget);
    expect(scanner.opened, 1);

    // Pay from the bar afterwards doesn't scan again.
    await openTab(tester, 'Home');
    await tester.tap(find.text('Send'));
    await tester.pumpAndSettle();
    expect(find.text('Merchant'), findsNothing);
    expect(scanner.opened, 1);
  });

  testWidgets(
    'Home bell shows unread notices and opening one clears its badge',
    (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.byType(ServiceNoticesScreen), findsOneWidget);
      expect(find.text('No notifications yet'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      const message = 'MoMo services will be unavailable for maintenance.';
      ledger.serviceNotices.record(
        ServiceNoticeMessage(
          sender: 'MoMo',
          body: message,
          receivedAt: DateTime.now(),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Badge), findsOneWidget);
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      final semantics = tester.ensureSemantics();
      expect(find.bySemanticsLabel(RegExp('Unread')), findsOneWidget);
      semantics.dispose();
      await tester.tap(find.text('MoMo'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SelectableText>(find.byType(SelectableText)).data,
        message,
      );
      expect(ledger.serviceNotices.unreadCount, 0);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(Badge), findsNothing);
    },
  );

  testWidgets('overdue planned income doesn\'t light the bell', (tester) async {
    final wallet = addWallet('MoMo');
    final today = rwandaToday(DateTime.now());
    ledger.plans.add(
      title: 'From Jess',
      amountMinor: 250000,
      firstDueOn: today.subtract(const Duration(days: 1)),
      repeat: Repeat.once,
      sourceAccountId: wallet,
      direction: PlanDirection.income,
    );
    await pump(tester);
    await openTab(tester, 'Home');
    expect(find.byType(Badge), findsNothing);
  });

  /// Pays a made-up internet company about the same in each of the last
  /// five months, so it looks like a monthly bill.
  void payInternetMonthly() {
    final wallet = addWallet('MoMo');
    final now = DateTime.now();
    for (var back = 1; back <= 5; back++) {
      ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 35000,
        idempotencyKey: 'message:internet:$back',
        occurredAt: DateTime(now.year, now.month - back, 5, 9),
        counterpartyName: 'Test Internet',
      );
    }
  }

  /// Scrolls Home until [target] is at the top, clear of the floating bar.
  Future<void> scrollHomeTo(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  testWidgets('Home suggests planning a monthly payment, and can put it off', (
    tester,
  ) async {
    payInternetMonthly();
    await pump(tester);
    await openTab(tester, 'Home');

    final banner = find.byKey(const ValueKey('suggestion-banner'));
    await scrollHomeTo(tester, banner);
    expect(
      find.text('You pay Test Internet about RWF 35,000 every month.'),
      findsOneWidget,
    );

    await tester.tap(find.byTooltip('Hide suggestion'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remind me later'));
    await tester.pumpAndSettle();
    expect(banner, findsNothing);
    expect(ledger.discovery.pick(['plan:name:Test Internet']), isNull);
  });

  testWidgets('Home\'s suggestion opens a plan filled in from it', (
    tester,
  ) async {
    payInternetMonthly();
    await pump(tester);
    await openTab(tester, 'Home');

    final act = find.text('Plan this payment');
    await scrollHomeTo(tester, act);
    await tester.tap(act);
    await tester.pumpAndSettle();

    expect(find.byType(PlanFormScreen), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Test Internet'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '35,000'), findsOneWidget);
  });

  testWidgets('Home suggests planning regular income, then payday months', (
    tester,
  ) async {
    addTearDown(() => monthStart = MonthStart.first);
    final wallet = addWallet('MoMo');
    final now = DateTime.now();
    for (var back = 1; back <= 5; back++) {
      ledger.recordFromMessage(
        toAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 500000,
        idempotencyKey: 'message:salary:$back',
        occurredAt: DateTime(now.year, now.month - back, 25, 9),
        counterpartyName: 'Test Employer',
      );
    }
    final setting = MonthStartSetting();
    await pump(tester, monthStart: setting);
    await openTab(tester, 'Home');

    final act = find.text('Plan this income');
    await scrollHomeTo(tester, act);
    expect(
      find.text(
        'You receive about RWF 500,000 from Test Employer around the 25th '
        'each month.',
      ),
      findsOneWidget,
    );
    await tester.tap(act);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Test Employer'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, '500,000'), findsOneWidget);

    final add = find.text('Add planned income');
    await tester.ensureVisible(add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(find.text('Start your months on payday?'), findsOneWidget);
    await tester.tap(find.text('Start on the 25th'));
    await tester.pumpAndSettle();

    expect(setting.start, MonthStart.payday);
    final plan = ledger.plans.plans().single;
    expect(plan.isIncome, isTrue);
    expect(plan.schedule.startsOn.day, 25);
    expect(find.text('Plan this income'), findsNothing);
  });

  testWidgets('Home suggests saving a number paid often', (tester) async {
    final wallet = addWallet('MoMo');
    final now = DateTime.now();
    for (var back = 1; back <= 3; back++) {
      ledger.recordFromMessage(
        fromAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 5000,
        idempotencyKey: 'message:jess:$back',
        occurredAt: now.subtract(Duration(days: back * 7)),
        counterpartyName: 'Test Jess',
        counterpartyIdentifier: '0788123456',
      );
    }
    await pump(tester);
    await openTab(tester, 'Home');

    final act = find.text('Save recipient');
    await scrollHomeTo(tester, act);
    expect(find.text('Pay Test Jess faster next time'), findsOneWidget);
    await tester.tap(act);
    await tester.pumpAndSettle();

    expect(find.byType(BeneficiaryFormScreen), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Test Jess'), findsOneWidget);
    expect(find.text('+250 788 123 456'), findsOneWidget);
  });

  testWidgets('no suggestion on Home when they\'re turned off', (tester) async {
    payInternetMonthly();
    ledger.discovery.setOn(false);
    await pump(tester);
    await openTab(tester, 'Home');
    expect(find.byKey(const ValueKey('suggestion-banner')), findsNothing);
  });

  testWidgets('Home\'s Airtime opens buying airtime', (tester) async {
    addWallet('MoMo');
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Airtime'));
    await tester.pumpAndSettle();

    expect(selectedTab(tester), 2);
    expect(find.text('For me'), findsOneWidget);
    expect(find.text('Someone else'), findsOneWidget);
  });

  testWidgets('the profile button opens Settings', (tester) async {
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Fingerprint lock'), findsOneWidget);
    expect(find.byType(TungaNavBar), findsNothing);
  });

  testWidgets('Insights shows this month from the ledger', (tester) async {
    addWallet('MoMo');
    await pump(tester);

    await openTab(tester, 'Insights');

    expect(find.byType(InsightsScreen), findsOneWidget);
    expect(find.text('NET SO FAR'), findsOneWidget);
    expect(find.text('Spending pace'), findsNothing);
  });

  testWidgets('the menu opens Settings, with the fingerprint switch', (
    tester,
  ) async {
    await pump(tester);
    await openMenu(tester);

    await tester.scrollUntilVisible(
      find.text('Settings'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();

    expect(find.text('Fingerprint lock'), findsOneWidget);
  });

  testWidgets('the menu opens Accounts and data export', (tester) async {
    await pump(tester);
    await openMenu(tester);

    await tester.tap(find.text('Data export'));
    await tester.pumpAndSettle();
    expect(find.byType(DataExportScreen), findsOneWidget);
    expect(
      find.text('Add an account before exporting transactions.'),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Back from it, the menu has closed.
    expect(find.byType(AppMenu), findsNothing);
    await openMenu(tester);
    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();

    expect(find.text('Add your first account'), findsOneWidget);
    expect(find.byType(TungaNavBar), findsNothing);
  });

  testWidgets('the menu opens category management', (tester) async {
    await pump(tester);
    await openMenu(tester);
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    expect(find.text('Expense categories'), findsOneWidget);
    expect(find.byTooltip('Add category'), findsOneWidget);
    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    expect(find.text('Salary'), findsOneWidget);
    expect(find.byType(TungaNavBar), findsNothing);
  });

  testWidgets('a tab keeps its search when another tab opens', (tester) async {
    await pump(tester);
    await openTab(tester, 'Activity');
    await tester.tap(find.byTooltip('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'rent');
    await tester.pump();

    await openTab(tester, 'Pay');
    await openTab(tester, 'Activity');

    expect(find.text('rent'), findsOneWidget);
  });

  group('tapping a tab in the bar', () {
    ScrollPosition homeList(WidgetTester tester) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: find.byType(HomeScreen),
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position;

    Future<void> scrollHome(WidgetTester tester) async {
      await tester.drag(find.byType(HomeScreen), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(homeList(tester).pixels, greaterThan(0));
    }

    testWidgets('again takes the open tab back to the top', (tester) async {
      await pump(tester, height: 480);
      await scrollHome(tester);

      await openTab(tester, 'Home');

      expect(homeList(tester).pixels, 0);
    });

    testWidgets('opens another tab at its top', (tester) async {
      await pump(tester, height: 480);
      await scrollHome(tester);
      await openTab(tester, 'Insights');

      await openTab(tester, 'Home');

      expect(homeList(tester).pixels, 0);
    });

    testWidgets('slides the tab in from its start once it is drawn', (
      tester,
    ) async {
      await pump(tester);
      double opacity() => tester
          .widget<Opacity>(
            find
                .ancestor(
                  of: find.byType(IndexedStack),
                  matching: find.byType(Opacity),
                )
                .first,
          )
          .opacity;

      await tester.tap(
        find.descendant(
          of: find.byType(TungaNavBar),
          matching: find.text('Insights'),
        ),
      );
      // However long the first frame takes, the slide hasn't begun.
      await tester.pump(const Duration(seconds: 1));
      expect(opacity(), closeTo(0.3, 0.001));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(opacity(), allOf(greaterThan(0.3), lessThan(1)));
      await tester.pumpAndSettle();
      expect(opacity(), 1);
    });
  });

  group('showing a tab again', () {
    int homeLoads(WidgetTester tester) =>
        tester.widget<HomeScreen>(find.byType(HomeScreen)).refreshCount;

    testWidgets('loads nothing when nothing changed', (tester) async {
      addWallet('MoMo');
      await pump(tester);
      final loads = homeLoads(tester);

      for (final label in ['Insights', 'Pay', 'Activity', 'Budgets', 'Home']) {
        await openTab(tester, label);
      }
      expect(homeLoads(tester), loads);
    });

    testWidgets('loads again after the data changed', (tester) async {
      await pump(tester);
      final loads = homeLoads(tester);
      await openTab(tester, 'Insights');

      addWallet('MoMo');
      await openTab(tester, 'Home');

      expect(homeLoads(tester), greaterThan(loads));
      expect(find.text('MoMo'), findsWidgets);
    });

    testWidgets('hides balances hidden on another tab', (tester) async {
      addWallet('MoMo');
      await pump(tester);
      expect(find.byTooltip('Hide balances'), findsOneWidget);

      await openTab(tester, 'Insights');
      await tester.tap(find.byTooltip('Hide amounts'));
      await tester.pumpAndSettle();
      await openTab(tester, 'Home');

      expect(find.byTooltip('Show balances'), findsOneWidget);
    });

    testWidgets('no tab writes anything just by loading', (tester) async {
      addWallet('MoMo');
      await pump(tester);
      for (final label in ['Insights', 'Pay', 'Activity', 'Budgets', 'Home']) {
        await openTab(tester, label);
      }
      final version = ledger.dataVersion;

      for (final label in ['Insights', 'Pay', 'Activity', 'Budgets', 'Home']) {
        await openTab(tester, label);
      }
      expect(ledger.dataVersion, version);
    });
  });

  testWidgets('a tab shows what changed while it was closed', (tester) async {
    await pump(tester);
    await openTab(tester, 'Pay');
    expect(find.text('Add an MTN MoMo wallet first'), findsOneWidget);
    await openTab(tester, 'Activity');
    expect(find.text('Opening balance'), findsNothing);

    addWallet('MoMo');
    await openTab(tester, 'Pay');
    expect(find.text('Add an MTN MoMo wallet first'), findsNothing);
    expect(find.text('MoMo'), findsOneWidget);

    await openTab(tester, 'Activity');
    expect(find.text('Opening balance'), findsOneWidget);
  });

  testWidgets('back returns to Home before leaving the app', (tester) async {
    await pump(tester);
    await openTab(tester, 'Insights');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final bar = tester.widget<TungaNavBar>(find.byType(TungaNavBar));
    expect(bar.selectedIndex, 0);
    expect(find.text('Your money\nstarts here.'), findsOneWidget);
  });

  testWidgets('every tab fits a compact phone at large text', (tester) async {
    addWallet('MoMo');
    await pump(tester, textScale: 2);

    for (final label in ['Activity', 'Budgets', 'Home', 'Insights', 'Pay']) {
      await openTab(tester, label);
      expect(tester.takeException(), isNull);
    }
    await openMenu(tester);
    expect(tester.takeException(), isNull);
  });

  group('what can be spent today, on Home', () {
    String addBank(int balance) => ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Bank of Kigali',
      openingBalanceMinor: balance,
    );

    void setAside({int essential = 150000, int cushion = 100000}) {
      ledger.budgets.create(
        name: 'Food',
        currency: 'RWF',
        amountMinor: essential,
        categoryIds: ['category:food'],
        kind: BudgetKind.essential,
      );
      ledger.cushions.set('RWF', cushion);
    }

    String today() => formatMoney(
      loadToSpend(ledger, DateTime.now()).currencies.first.dailyMinor!,
      'RWF',
    );

    testWidgets('says what can be spent today, and opens the working', (
      tester,
    ) async {
      addBank(600000);
      setAside();
      await pump(tester);

      final pill = find.text('You can spend ${today()} today');
      expect(pill, findsOneWidget);

      await tester.tap(pill);
      await tester.pumpAndSettle();
      final bar = tester.widget<TungaNavBar>(find.byType(TungaNavBar));
      expect(bar.selectedIndex, 1);
      expect(
        tester.widget<InsightsTabs>(find.byType(InsightsTabs)).selected,
        InsightsTab.toSpend,
      );
    });

    void spendToday(String bank, int amount) => ledger.recordManualPayment(
      accountId: bank,
      amountMinor: amount,
      categoryId: 'category:entertainment',
      counterpartyName: 'Test Shop',
      occurredAt: DateTime.now(),
      idempotencyKey: 'spend-$amount',
    );

    int share() =>
        loadToSpend(ledger, DateTime.now()).currencies.first.dailyMinor!;

    testWidgets("what's spent today comes off it in full", (tester) async {
      final bank = addBank(600000);
      setAside();
      final morning = share();
      spendToday(bank, 5000);
      await pump(tester);

      expect(
        find.text('You can spend ${formatMoney(morning - 5000, 'RWF')} today'),
        findsOneWidget,
      );
    });

    testWidgets('says how much over today, past its share', (tester) async {
      final bank = addBank(600000);
      setAside();
      spendToday(bank, share() + 3000);
      await pump(tester);

      expect(find.text('RWF 3,000 over today'), findsOneWidget);
      expect(find.textContaining('You can spend'), findsNothing);
    });

    testWidgets('says about, with nothing set aside yet', (tester) async {
      addBank(600000);
      await pump(tester);

      expect(find.text('You can spend about ${today()} today'), findsOne);
    });

    testWidgets('says how short, when more is set aside than there is', (
      tester,
    ) async {
      addBank(200000);
      setAside();
      await pump(tester);

      expect(find.text("You're short RWF 50,000"), findsOneWidget);
      expect(find.textContaining('You can spend'), findsNothing);
    });

    testWidgets('hides its amount with the other balances', (tester) async {
      addBank(600000);
      setAside();
      await pump(tester, privacyStore: FakePrivacyStore()..hidden = true);

      expect(find.text('You can spend RWF ${'••••••'} today'), findsOneWidget);
      expect(find.text('You can spend ${today()} today'), findsNothing);
    });

    testWidgets('is missing before there are accounts', (tester) async {
      await pump(tester);

      expect(find.textContaining('You can spend'), findsNothing);
    });

    testWidgets('fits a compact phone at large text', (tester) async {
      addBank(600000);
      setAside();
      await pump(tester, width: 320, textScale: 2);

      expect(tester.takeException(), isNull);
      expect(find.text('You can spend ${today()} today'), findsOneWidget);
    });
  });

  group('the menu', () {
    testWidgets('slides in from the left, from every tab', (tester) async {
      await pump(tester);

      for (final label in ['Home', 'Insights', 'Pay', 'Activity', 'Budgets']) {
        await openTab(tester, label);
        await tester.tap(find.byTooltip('Menu').hitTestable().first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        // On its way in, it's partly off the left edge.
        expect(tester.getTopLeft(find.byType(AppMenu)).dx, lessThan(0));
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(find.byType(AppMenu)).dx, 0);
        expect(find.text('Accounts'), findsOneWidget);

        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        // Back closes the menu and stays on the tab.
        expect(find.byType(AppMenu), findsNothing);
        expect(
          tester.widget<TungaNavBar>(find.byType(TungaNavBar)).selectedIndex,
          ['Home', 'Insights', 'Pay', 'Activity', 'Budgets'].indexOf(label),
        );
      }
    });

    testWidgets('Budgets is a tab, without a way back', (tester) async {
      await pump(tester);
      await openTab(tester, 'Budgets');

      expect(find.text('Budgets').hitTestable(), findsWidgets);
      expect(find.byType(BackButton).hitTestable(), findsNothing);
      expect(find.byTooltip('Menu').hitTestable(), findsOneWidget);
    });

    testWidgets('Budgets\' add button sits clear of the bar', (tester) async {
      final category =
          database.db.select('SELECT id FROM categories LIMIT 1').first['id']
              as String;
      ledger.budgets.create(
        name: 'Food',
        currency: 'RWF',
        amountMinor: 100000,
        categoryIds: [category],
      );
      await pump(tester);
      await openTab(tester, 'Budgets');

      expect(
        tester.getRect(find.byTooltip('Create budget')).bottom,
        lessThan(tester.getRect(find.byType(TungaNavBar)).top),
      );
      await tester.tap(find.byTooltip('Create budget'));
      await tester.pumpAndSettle();
      expect(find.byType(TungaNavBar), findsNothing);
    });
  });

  testWidgets('Home shows the planned payment to deal with first', (
    tester,
  ) async {
    final today = rwandaToday(DateTime.now());
    ledger.plans.add(
      title: 'Netflix',
      amountMinor: 11000,
      firstDueOn: today.add(const Duration(days: 5)),
    );
    ledger.plans.add(
      title: 'Rent',
      amountMinor: 150000,
      firstDueOn: today.subtract(const Duration(days: 2)),
    );
    await pump(tester, height: 1800);

    await tester.scrollUntilVisible(
      find.text('Coming up'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    // Overdue first.
    expect(find.text('Rent'), findsOneWidget);
    expect(find.text('Netflix'), findsNothing);
    // Lined up with the section's heading, like the rest of Home.
    expect(
      tester
          .getTopLeft(
            find
                .descendant(
                  of: find.byType(ActivityTile),
                  matching: find.byType(Container),
                )
                .first,
          )
          .dx,
      tester.getTopLeft(find.text('Coming up')).dx,
    );
  });
}

/// Gives [next] as what a scan reads.
class _FakeScanner implements QrScanner {
  _FakeScanner([this.next]);

  final String? next;
  int opened = 0;

  @override
  Future<String?> scan([BuildContext? context]) async {
    opened++;
    return next;
  }
}
