import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/app_shell.dart';
import 'package:ranga/app/ranga_nav_bar.dart';
import 'package:ranga/app/home_screen.dart';
import 'package:ranga/beneficiaries/beneficiary_types.dart';
import 'package:ranga/export/data_export_screen.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/notifications/service_notice_book.dart';
import 'package:ranga/notifications/service_notices_screen.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/transactions/add_transaction_screen.dart';
import 'package:ranga/widgets/person_avatar.dart';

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
            appTheme: AppTheme(store: FakeAppThemeStore()),
            privacyStore: privacyStore ?? FakePrivacyStore(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(of: find.byType(RangaNavBar), matching: find.text(label)),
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
      tester.widget<RangaNavBar>(find.byType(RangaNavBar)).items,
      hasLength(5),
    );
    final labels = ['Home', 'Insights', 'Pay', 'Activities', 'More'];
    final positions = [
      for (final label in labels)
        tester
            .getCenter(
              find.descendant(
                of: find.byType(RangaNavBar),
                matching: find.text(label),
              ),
            )
            .dx,
    ];
    expect(positions, orderedEquals([...positions]..sort()));

    final bar = tester.widget<RangaNavBar>(find.byType(RangaNavBar));
    expect(bar.selectedIndex, 0);
    expect(find.text('Net worth'), findsOneWidget);
  });

  group('the Pay button in the bar', () {
    Finder pill() => find
        .ancestor(
          of: find.descendant(
            of: find.byType(RangaNavBar),
            matching: find.text('Pay'),
          ),
          matching: find.byType(AnimatedContainer),
        )
        .first;

    Color background(WidgetTester tester) =>
        (tester.widget<AnimatedContainer>(pill()).decoration! as BoxDecoration)
            .color!;

    testWidgets('is wider than the other tabs', (tester) async {
      await pump(tester);

      final home = find
          .ancestor(
            of: find.descendant(
              of: find.byType(RangaNavBar),
              matching: find.text('Home'),
            ),
            matching: find.byType(AnimatedContainer),
          )
          .first;
      expect(
        tester.getSize(pill()).width,
        greaterThan(tester.getSize(home).width),
      );
    });

    testWidgets('is solid green on other screens, and pale on Pay', (
      tester,
    ) async {
      await pump(tester);
      await tester.pumpAndSettle();
      expect(background(tester), RangaColors.primaryFill);

      await openTab(tester, 'Pay');

      expect(background(tester), RangaColors.mainActionSelected);

      await openTab(tester, 'Activities');

      expect(background(tester), RangaColors.primaryFill);
    });

    testWidgets('the open tab has a soft pill, and the others don\'t', (
      tester,
    ) async {
      await pump(tester);
      Color? tabColor(String label) =>
          (tester
                      .widget<AnimatedContainer>(
                        find
                            .ancestor(
                              of: find.descendant(
                                of: find.byType(RangaNavBar),
                                matching: find.text(label),
                              ),
                              matching: find.byType(AnimatedContainer),
                            )
                            .first,
                      )
                      .decoration!
                  as BoxDecoration)
              .color;

      expect(tabColor('Home'), isNot(Colors.transparent));
      expect(tabColor('Insights'), Colors.transparent);

      await openTab(tester, 'Pay');

      expect(tabColor('Home'), Colors.transparent);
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
      tester.widget<RangaNavBar>(find.byType(RangaNavBar)).selectedIndex;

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

    expect(find.byType(RangaNavBar), findsNothing);
    expect(find.text('Card'), findsWidgets);
  });

  testWidgets('Home keeps one right margin, on every account', (tester) async {
    addWallet('MoMo');
    addOtherAccounts();
    await pump(tester);
    await openTab(tester, 'Home');

    // The screen is 360 wide, with a margin of 16.
    const margin = 344.0;
    double deckRight() => find
        .byType(Card)
        .evaluate()
        .map((card) => tester.getRect(find.byWidget(card.widget)).right)
        .reduce((a, b) => a > b ? a : b);

    final arrows = find.byIcon(Icons.chevron_right);
    expect(arrows, findsAtLeastNWidgets(2));
    // The arrow's box goes past the margin by the space drawn around its tip.
    for (final arrow in arrows.evaluate()) {
      expect(tester.getRect(find.byWidget(arrow.widget).first).right, 350);
    }

    expect(deckRight(), closeTo(margin, 1));
    for (final name in ['Savings', 'Card']) {
      await tester.fling(find.text(name), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text(name), findsNothing);
      expect(deckRight(), closeTo(margin, 1), reason: 'after $name');
    }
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

      expect(find.byType(RangaNavBar), findsNothing);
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
      expect(find.text('••••••'), findsOneWidget);
      expect(find.textContaining('101'), findsNothing);
    });
  });

  testWidgets('Home opens an account and all the accounts', (tester) async {
    addWallet('MoMo');
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('MoMo'));
    await tester.pumpAndSettle();
    expect(find.byType(RangaNavBar), findsNothing);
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
    expect(find.byType(RangaNavBar), findsNothing);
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

    expect(selectedTab(tester), 2);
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
    // There's clear space between people, and the rest scrolls into view.
    final gap =
        tester.getTopLeft(find.byType(PersonAvatar).at(1)).dx -
        tester.getTopRight(find.byType(PersonAvatar).first).dx;
    expect(gap, greaterThanOrEqualTo(16));
    await tester.drag(find.text('Ann'), const Offset(-200, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopRight(find.text('Add')).dx, lessThan(360));
  });

  testWidgets('quick send can add someone', (tester) async {
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();

    expect(find.byType(RangaNavBar), findsNothing);
  });

  testWidgets('Home\'s Send money and Pay open that kind of payment', (
    tester,
  ) async {
    addWallet('MoMo');
    await pump(tester);

    await openTab(tester, 'Home');
    await tester.tap(find.text('Pay').first);
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 2);
    expect(find.text('Merchant'), findsOneWidget);

    await openTab(tester, 'Home');
    await tester.tap(find.text('Send\nmoney'));
    await tester.pumpAndSettle();
    expect(selectedTab(tester), 2);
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

    for (final label in ['Scan QR']) {
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(selectedTab(tester), 0);
    }
  });

  testWidgets(
    'Home bell shows unread notices and opening one clears its badge',
    (tester) async {
      await pump(tester);
      await tester.tap(find.byTooltip('Notifications'));
      await tester.pumpAndSettle();
      expect(find.byType(ServiceNoticesScreen), findsOneWidget);
      expect(find.text('No service notices yet'), findsOneWidget);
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
      expect(find.text('Unread'), findsOneWidget);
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

  testWidgets('the profile button opens Profile', (tester) async {
    await pump(tester);
    await openTab(tester, 'Home');

    await tester.tap(find.byTooltip('Profile'));
    await tester.pumpAndSettle();

    expect(find.text('Fingerprint'), findsOneWidget);
    expect(find.byType(RangaNavBar), findsNothing);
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

  testWidgets('More opens Profile, with the fingerprint switch', (
    tester,
  ) async {
    await pump(tester);
    await openTab(tester, 'More');

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(find.text('Fingerprint'), findsOneWidget);
  });

  testWidgets('More opens Accounts and data export', (tester) async {
    await pump(tester);
    await openTab(tester, 'More');

    await tester.tap(find.text('Data export'));
    await tester.pumpAndSettle();
    expect(find.byType(DataExportScreen), findsOneWidget);
    expect(
      find.text('Add an account before exporting transactions.'),
      findsOneWidget,
    );
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Accounts'));
    await tester.pumpAndSettle();

    expect(find.text('Add your first account'), findsOneWidget);
    expect(find.byType(RangaNavBar), findsNothing);
  });

  testWidgets('More opens category management', (tester) async {
    await pump(tester);
    await openTab(tester, 'More');
    await tester.tap(find.text('Categories'));
    await tester.pumpAndSettle();
    expect(find.text('Expense categories'), findsOneWidget);
    expect(find.text('Add category'), findsOneWidget);
    await tester.tap(find.text('Income'));
    await tester.pumpAndSettle();
    expect(find.text('Salary'), findsOneWidget);
    expect(find.byType(RangaNavBar), findsNothing);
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
    await openTab(tester, 'Pay');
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

  testWidgets('back returns to Home before leaving the app', (tester) async {
    await pump(tester);
    await openTab(tester, 'Insights');

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    final bar = tester.widget<RangaNavBar>(find.byType(RangaNavBar));
    expect(bar.selectedIndex, 0);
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
