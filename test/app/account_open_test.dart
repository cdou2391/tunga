import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/account_detail_screen.dart';
import 'package:tunga/accounts/account_open_route.dart';
import 'package:tunga/accounts/accounts_screen.dart';
import 'package:tunga/app/home_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_message_source.dart';
import '../support/test_database.dart';

class _Privacy implements BalancePrivacyStore {
  _Privacy({this.hidden = false});

  final bool hidden;

  @override
  Future<bool> isHidden() async => hidden;

  @override
  Future<void> setHidden(bool isHidden) async {}
}

/// Opening an account's details, with its balance carried from where it
/// was shown into the details and back.
void main() {
  late TestDatabase database;
  late Ledger ledger;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });

  tearDown(() => database.dispose());

  String momo({int balance = 125000}) => ledger.createAccount(
    name: 'MoMo',
    type: TrackedAccountType.mobileWallet,
    institution: 'MTN MoMo',
    fundingProvider: 'MTN MoMo',
    openingBalanceMinor: balance,
  );

  Future<void> pump(
    WidgetTester tester, {
    bool reduceMotion = false,
    bool hidden = false,
    double textScale = 1,
    double height = 1400,
  }) async {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        // Above the navigator, so the details see it too.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduceMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: HomeScreen(
          // A new privacy choice is read by a new Home.
          key: ValueKey(hidden),
          ledger: ledger,
          payments: PaymentOrchestrator(database.db, ledger, RailRegistry([])),
          onSendMoney: () {},
          onSendTo: (_) {},
          onPay: () {},
          onScanQr: () {},
          onAirtime: () {},
          onProfile: () {},
          onViewActivities: () {},
          privacyStore: _Privacy(hidden: hidden),
          messages: FakeMessageSource(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// The balance where it's shown before opening, ready to fly.
  Finder balanceHero(String accountId) => find.byWidgetPredicate(
    (widget) =>
        widget is AccountBalanceHero &&
        widget.tag == accountBalanceTag(accountId),
  );

  /// The details' balance, where it flies to.
  Finder balanceTarget(String accountId) => find.byWidgetPredicate(
    (widget) =>
        widget is Hero &&
        widget is! AccountBalanceHero &&
        widget.tag == accountBalanceTag(accountId),
  );

  Finder card() => find.text('MoMo').first;

  Future<void> open(WidgetTester tester) async {
    await tester.ensureVisible(card());
    await tester.tap(card());
  }

  ModalRoute<dynamic>? routeOf(WidgetTester tester) =>
      ModalRoute.of(tester.element(find.byType(AccountDetailScreen)));

  testWidgets('the balance flies from the card into the details and back', (
    tester,
  ) async {
    final id = momo();
    await pump(tester);
    expect(balanceHero(id), findsOneWidget);
    final onHome = find.text('RWF 125,000').evaluate().length;
    // Home has its own RWF 0, Liabilities; a count from nothing would add one.
    final zeros = find.text('RWF 0').evaluate().length;

    await open(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    // Mid-way, both figures share the flight, and nothing overflows.
    expect(find.text('RWF 125,000'), findsWidgets);
    expect(find.text('125,000'), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.pumpAndSettle();
    expect(routeOf(tester), isA<AccountOpenRoute<void>>());
    expect(routeOf(tester)!.transitionDuration, accountOpenDuration);
    expect(balanceTarget(id), findsOneWidget);
    expect(find.text('125,000'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 140));
    // Just after landing, the card already shows the whole balance.
    expect(find.text('RWF 0'), findsNWidgets(zeros));
    await tester.pumpAndSettle();
    expect(find.byType(AccountDetailScreen), findsNothing);
    expect(find.text('RWF 125,000'), findsNWidgets(onHome));
    // Landed back, the card shows its balance, not a count from nothing.
    expect(find.text('RWF 0'), findsNWidgets(zeros));
  });

  testWidgets(
    'pressing settles the card a little, and letting go restores it',
    (tester) async {
      momo();
      await pump(tester);
      double scale() => tester
          .widget<AnimatedScale>(
            find.ancestor(of: card(), matching: find.byType(AnimatedScale)),
          )
          .scale;

      final press = await tester.startGesture(tester.getCenter(card()));
      await tester.pump(const Duration(milliseconds: 200));
      expect(scale(), 0.98);

      // Sliding away is no tap: it lets go without opening.
      await press.moveBy(const Offset(0, 60));
      await press.up();
      await tester.pumpAndSettle();
      expect(scale(), 1);
      expect(find.byType(AccountDetailScreen), findsNothing);
    },
  );

  testWidgets('quick taps open the details once', (tester) async {
    momo();
    await pump(tester);

    await open(tester);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tap(card(), warnIfMissed: false);
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tap(card(), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(
      find.byType(AccountDetailScreen, skipOffstage: false),
      findsOneWidget,
    );

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AccountDetailScreen, skipOffstage: false), findsNothing);
  });

  testWidgets('back while it opens turns it around, and Home stays put', (
    tester,
  ) async {
    final id = momo();
    await pump(tester, height: 700);
    final scrollable = tester.state<ScrollableState>(
      find
          .byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          )
          .first,
    );
    scrollable.position.jumpTo(40);
    await tester.pump();

    await tester.tap(card());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 60));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();

    expect(find.byType(AccountDetailScreen), findsNothing);
    expect(balanceHero(id), findsOneWidget);
    expect(scrollable.position.pixels, 40);
  });

  testWidgets('with animations off, it only fades, briefly, with no flight', (
    tester,
  ) async {
    final id = momo();
    await pump(tester, reduceMotion: true);
    expect(balanceHero(id), findsNothing);

    await open(tester);
    await tester.pumpAndSettle();
    expect(routeOf(tester)!.transitionDuration, accountOpenStillDuration);
    expect(balanceHero(id), findsNothing);
    expect(find.text('125,000'), findsOneWidget);
  });

  testWidgets('every account opens this way; a hidden balance stays put', (
    tester,
  ) async {
    final bank = ledger.createAccount(
      name: 'Test Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 50000,
    );
    await pump(tester);
    expect(balanceHero(bank), findsOneWidget);
    await tester.tap(find.text('Test Bank').first);
    await tester.pumpAndSettle();
    expect(routeOf(tester), isA<AccountOpenRoute<void>>());

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await pump(tester, hidden: true);
    expect(balanceHero(bank), findsNothing);
    await tester.tap(find.text('Test Bank').first);
    await tester.pumpAndSettle();
    expect(routeOf(tester), isA<AccountOpenRoute<void>>());
  });

  testWidgets('from Accounts, a row carries its balance too', (tester) async {
    final id = momo();
    final other = ledger.createAccount(
      name: 'Test Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 50000,
    );
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: AccountsScreen(ledger: ledger),
      ),
    );
    await tester.pumpAndSettle();
    expect(balanceHero(id), findsOneWidget);
    expect(balanceHero(other), findsOneWidget);

    await tester.tap(find.text('Test Bank'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(routeOf(tester), isA<AccountOpenRoute<void>>());
    expect(find.text('50,000'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AccountDetailScreen), findsNothing);
    expect(find.text('RWF 50,000'), findsOneWidget);
  });

  testWidgets('a large balance at large text fits all the way', (tester) async {
    momo(balance: 9876543210);
    await pump(tester, textScale: 2);

    await open(tester);
    await tester.pump();
    for (var frame = 0; frame < 12; frame++) {
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(find.text('9,876,543,210'), findsOneWidget);

    await tester.binding.handlePopRoute();
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
  });
}
