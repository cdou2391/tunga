import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/account_detail_screen.dart';
import 'package:tunga/app/home_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/widgets/motion.dart';

import '../support/fake_message_source.dart';
import '../support/test_database.dart';

class _Privacy implements BalancePrivacyStore {
  bool hidden = false;

  @override
  Future<bool> isHidden() async => hidden;

  @override
  Future<void> setHidden(bool isHidden) async => hidden = isHidden;
}

/// How Home moves: what shows at once, what comes up once, and how it
/// answers a finger and new figures.
void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late _Privacy privacy;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    privacy = _Privacy();
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      openingBalanceMinor: 125000,
    );
  });

  tearDown(() => database.dispose());

  Widget app({
    int refreshCount = 0,
    bool reduceMotion = false,
    MotionHold? hold,
  }) {
    Widget home = HomeScreen(
      key: const ValueKey('home'),
      ledger: ledger,
      payments: PaymentOrchestrator(database.db, ledger, RailRegistry([])),
      onSendMoney: () {},
      onSendTo: (_) {},
      onPay: () {},
      onScanQr: () {},
      onAirtime: () {},
      onProfile: () {},
      onViewActivities: () {},
      privacyStore: privacy,
      messages: FakeMessageSource(),
      refreshCount: refreshCount,
    );
    if (hold != null) home = MotionHoldScope(hold: hold, child: home);
    return MaterialApp(
      theme: buildTungaTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: home,
    );
  }

  void size(WidgetTester tester, {double height = 1400}) {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  /// How far the part below the balance and actions has come in.
  double entered(WidgetTester tester) => tester
      .widget<FadeTransition>(
        find
            .ancestor(
              of: find.text('Recent transactions'),
              matching: find.byType(FadeTransition),
            )
            .first,
      )
      .opacity
      .value;

  bool fadesIn(WidgetTester tester, String text) => find
      .ancestor(of: find.text(text), matching: find.byType(FadeTransition))
      .evaluate()
      .map((element) => (element.widget as FadeTransition).opacity.value)
      .any((opacity) => opacity < 1);

  double scaleOf(WidgetTester tester, Finder finder) => tester
      .widget<AnimatedScale>(
        find.ancestor(of: finder, matching: find.byType(AnimatedScale)).first,
      )
      .scale;

  group('first appearance', () {
    testWidgets('the balance and actions show at once; the rest comes up', (
      tester,
    ) async {
      size(tester);
      await tester.pumpWidget(app());
      await tester.pump();

      // Net worth counts up, once; the actions are there at once.
      expect(find.text('125,000'), findsNothing);
      expect(fadesIn(tester, 'Send'), isFalse);
      expect(entered(tester), lessThan(1));

      await tester.pumpAndSettle();
      expect(entered(tester), 1);
      expect(find.text('125,000'), findsOneWidget);
    });

    testWidgets('it waits for the splash screen to go', (tester) async {
      size(tester);
      final hold = MotionHold();
      await tester.pumpWidget(app(hold: hold));
      await tester.pump(const Duration(seconds: 1));
      expect(entered(tester), 0);

      hold.release();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(entered(tester), inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(entered(tester), 1);
    });

    testWidgets('coming back and new data keep the view as it is', (
      tester,
    ) async {
      size(tester, height: 700);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final list = tester.state<ScrollableState>(
        find
            .byWidgetPredicate(
              (widget) =>
                  widget is Scrollable &&
                  widget.axisDirection == AxisDirection.down,
            )
            .first,
      );
      list.position.jumpTo(120);
      await tester.pump();

      // New data, as switching tabs brings.
      await tester.pumpWidget(app(refreshCount: 1));
      await tester.pump();
      expect(entered(tester), 1);
      expect(list.position.pixels, 120);

      // Back from an account.
      await tester.tap(find.text('MoMo').first);
      await tester.pumpAndSettle();
      expect(find.byType(AccountDetailScreen), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(entered(tester), 1);
      await tester.pumpAndSettle();
      expect(entered(tester), 1);
      expect(list.position.pixels, 120);
    });
  });

  group('press', () {
    testWidgets('a quick action settles under a finger, and back', (
      tester,
    ) async {
      size(tester);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      final press = await tester.startGesture(
        tester.getCenter(find.text('Pay')),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(scaleOf(tester, find.text('Pay')), 0.95);

      await press.up();
      await tester.pumpAndSettle();
      expect(scaleOf(tester, find.text('Pay')), 1);
    });

    testWidgets('a press that turns into a scroll lets go', (tester) async {
      size(tester, height: 700);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      final press = await tester.startGesture(
        tester.getCenter(find.text('Airtime')),
      );
      await tester.pump(const Duration(milliseconds: 150));
      expect(scaleOf(tester, find.text('Airtime')), 0.95);
      for (var step = 0; step < 6; step++) {
        await press.moveBy(const Offset(0, -20));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.pumpAndSettle();
      expect(scaleOf(tester, find.text('Airtime')), 1);
      await press.up();
      await tester.pumpAndSettle();
    });

    testWidgets('a card press that turns into a swipe lets go', (tester) async {
      ledger.createAccount(
        name: 'Test Bank',
        type: TrackedAccountType.bank,
        institution: 'Made up',
        openingBalanceMinor: 50000,
      );
      size(tester);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();
      final top = find.text('MoMo').first;

      final press = await tester.startGesture(tester.getCenter(top));
      await tester.pump(const Duration(milliseconds: 150));
      expect(scaleOf(tester, top), 0.98);
      for (var step = 0; step < 6; step++) {
        await press.moveBy(const Offset(-25, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await press.up();
      await tester.pumpAndSettle();
      expect(scaleOf(tester, find.text('MoMo').first), 1);
      expect(find.byType(AccountDetailScreen), findsNothing);
    });
  });

  group('new figures', () {
    testWidgets('a balance fades into its new amount, in place', (
      tester,
    ) async {
      size(tester);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      ledger.recordManualPayment(
        accountId: wallet,
        amountMinor: 25000,
        counterpartyName: 'Test Shop',
        idempotencyKey: 'pay',
      );
      await tester.pumpWidget(app(refreshCount: 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      // Both, crossing over, and the old one going.
      expect(find.text('125,000'), findsOneWidget);
      expect(find.text('100,000'), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpAndSettle();
      expect(find.text('125,000'), findsNothing);
      expect(find.text('100,000'), findsOneWidget);
      expect(find.text('RWF 100,000'), findsWidgets);
    });

    testWidgets('hiding balances is at once', (tester) async {
      size(tester);
      await tester.pumpWidget(app());
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Hide balances'));
      await tester.pump();
      expect(find.text('125,000'), findsNothing);
      expect(find.text('RWF 125,000'), findsNothing);
    });
  });

  testWidgets('with animations off, nothing moves', (tester) async {
    size(tester);
    await tester.pumpWidget(app(reduceMotion: true));
    await tester.pump();
    expect(entered(tester), 1);

    final press = await tester.startGesture(tester.getCenter(find.text('Pay')));
    await tester.pump(const Duration(milliseconds: 150));
    expect(scaleOf(tester, find.text('Pay')), 1);
    await press.up();
    await tester.pumpAndSettle();

    ledger.recordManualPayment(
      accountId: wallet,
      amountMinor: 25000,
      counterpartyName: 'Test Shop',
      idempotencyKey: 'pay',
    );
    await tester.pumpWidget(app(refreshCount: 1, reduceMotion: true));
    await tester.pump();
    expect(find.text('125,000'), findsNothing);
    expect(find.text('100,000'), findsOneWidget);
  });

  testWidgets('large text fits as it comes in and settles', (tester) async {
    size(tester);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: app(),
      ),
    );
    for (var frame = 0; frame < 10; frame++) {
      await tester.pump(const Duration(milliseconds: 30));
      expect(tester.takeException(), isNull);
    }
  });
}
