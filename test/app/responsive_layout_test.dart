import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/accounts/account_detail_screen.dart';
import 'package:ranga/app/app_shell.dart';
import 'package:ranga/app/home_screen.dart';
import 'package:ranga/app/ranga_nav_bar.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/payments/payment_orchestrator.dart';
import 'package:ranga/payments/payment_rail.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/test_database.dart';

class _ShownPrivacy implements BalancePrivacyStore {
  @override
  Future<bool> isHidden() async => false;

  @override
  Future<void> setHidden(bool isHidden) async {}
}

/// Windows the app has to work in, in logical pixels: a small old phone, the
/// most common Android size, two current phones, and a large one.
const _windows = [
  Size(320, 568),
  Size(360, 640),
  Size(360, 780),
  Size(393, 852),
  Size(412, 915),
  Size(480, 1000),
];

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String walletId;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    walletId = ledger.createAccount(
      name: 'Everyday wallet with a long name',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      maskedIdentifier: '1234',
      openingBalanceMinor: 1250000,
    );
    ledger.createAccount(
      name: 'Main bank account',
      type: TrackedAccountType.bank,
      institution: 'Bank of Kigali',
      maskedIdentifier: '6359',
      openingBalanceMinor: 98765400,
    );
  });

  tearDown(() {
    RangaColors.use(lightPalette);
    database.dispose();
  });

  Future<void> pumpApp(
    WidgetTester tester,
    Size window, {
    double textScale = 1,
    Widget? home,
  }) async {
    tester.view.physicalSize = window;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        builder: (context, child) => RangaAdaptiveTheme(child: child!),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child:
              home ??
              AppShell(
                ledger: ledger,
                payments: PaymentOrchestrator(
                  database.db,
                  ledger,
                  const RailRegistry([]),
                ),
                appLock: unlockedAppLock(),
                appTheme: AppTheme(store: FakeAppThemeStore()),
                privacyStore: _ShownPrivacy(),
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

  group('picks sizes from the window, not the screen\'s resolution', () {
    test('a narrow or short window is compact', () {
      expect(RangaSizes.forWindow(const Size(320, 568)), RangaSizes.compact);
      expect(RangaSizes.forWindow(const Size(360, 600)), RangaSizes.compact);
    });

    test('most phones are standard', () {
      expect(RangaSizes.forWindow(const Size(360, 780)), RangaSizes.standard);
      expect(RangaSizes.forWindow(const Size(393, 852)), RangaSizes.standard);
    });

    test('a large phone is spacious', () {
      expect(RangaSizes.forWindow(const Size(412, 915)), RangaSizes.spacious);
    });

    test('body text is the same size on every phone', () {
      for (final sizes in [
        RangaSizes.compact,
        RangaSizes.standard,
        RangaSizes.spacious,
      ]) {
        final text = buildRangaTheme(sizes: sizes).textTheme;
        expect(text.bodyLarge?.fontSize, 16);
        expect(text.bodyMedium?.fontSize, 14);
      }
    });

    test('number pad keys are never too small to tap', () {
      for (final sizes in [
        RangaSizes.compact,
        RangaSizes.standard,
        RangaSizes.spacious,
      ]) {
        expect(
          sizes.keypadKeyFor(400),
          greaterThanOrEqualTo(RangaSizes.minTouchTarget),
        );
        expect(sizes.keypadKeyFor(2000), sizes.keypadKey);
      }
    });
  });

  for (final window in _windows) {
    for (final textScale in [1.0, 1.3, 1.5]) {
      final name = '${window.width.toInt()}x${window.height.toInt()}';
      testWidgets('every tab fits $name at ${textScale}x text', (tester) async {
        await pumpApp(tester, window, textScale: textScale);
        for (final label in ['Activities', 'More', 'Insights', 'Pay', 'Home']) {
          await openTab(tester, label);
          expect(tester.takeException(), isNull, reason: label);
        }
      });
    }
  }

  testWidgets('every tab fits in dark mode', (tester) async {
    RangaColors.use(darkPalette);
    await pumpApp(tester, const Size(360, 640), textScale: 1.3);
    for (final label in ['Activities', 'More', 'Insights', 'Pay', 'Home']) {
      await openTab(tester, label);
      expect(tester.takeException(), isNull, reason: label);
    }
  });

  for (final window in _windows) {
    final name = '${window.width.toInt()}x${window.height.toInt()}';
    testWidgets('on Pay at $name, the keypad and Continue stay above the bar', (
      tester,
    ) async {
      await pumpApp(tester, window, textScale: 1.3);
      await openTab(tester, 'Pay');

      final keys = [
        for (final id in ['1', '5', '9', 'delete', '0', 'next'])
          tester.getRect(find.byKey(ValueKey('keypad-$id'))),
      ];
      final bottomKey = keys
          .map((r) => r.bottom)
          .reduce((a, b) => a > b ? a : b);
      final continueRect = tester.getRect(
        find.widgetWithText(FilledButton, 'Continue'),
      );
      final bar = tester.getRect(find.byType(RangaNavBar));

      for (final key in keys) {
        expect(key.height, greaterThanOrEqualTo(RangaSizes.minTouchTarget));
        expect(key.width, greaterThanOrEqualTo(RangaSizes.minTouchTarget));
      }
      expect(continueRect.top, greaterThanOrEqualTo(bottomKey));
      expect(continueRect.bottom, lessThanOrEqualTo(bar.top));
      expect(
        continueRect.height,
        greaterThanOrEqualTo(RangaSizes.minTouchTarget),
      );
    });
  }

  testWidgets('a taller window gets taller keys, a short one stays tappable', (
    tester,
  ) async {
    Future<double> keyHeight(Size window) async {
      await pumpApp(tester, window);
      await openTab(tester, 'Pay');
      return tester.getSize(find.byKey(const ValueKey('keypad-5'))).height;
    }

    final short = await keyHeight(const Size(360, 640));
    final tall = await keyHeight(const Size(412, 915));
    expect(short, greaterThanOrEqualTo(RangaSizes.minTouchTarget));
    expect(tall, greaterThan(short));
  });

  testWidgets('on Pay the form scrolls above the anchored keypad', (
    tester,
  ) async {
    await pumpApp(tester, const Size(320, 568), textScale: 1.5);
    await openTab(tester, 'Pay');

    final keypadTop = tester
        .getRect(find.byKey(const ValueKey('keypad-1')))
        .top;
    await tester.dragUntilVisible(
      find.text('Category'),
      find.byType(ListView).first,
      const Offset(0, -80),
    );
    await tester.pumpAndSettle();
    // The keypad didn't move; the form went under it.
    expect(
      tester.getRect(find.byKey(const ValueKey('keypad-1'))).top,
      keypadTop,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('typing on Pay shows each digit', (tester) async {
    await pumpApp(tester, const Size(393, 852));
    await openTab(tester, 'Pay');
    for (final digit in '0788123456'.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    expect(find.text('0788 123 456'), findsOneWidget);
    for (final digit in '2500'.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    expect(find.textContaining('2,500'), findsWidgets);
  });

  testWidgets('typing an amount only builds what shows it', (tester) async {
    await pumpApp(tester, const Size(393, 852));
    await openTab(tester, 'Pay');
    for (final digit in '0788123456'.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    final rebuilt = <String>[];
    debugOnRebuildDirtyWidget = (element, builtOnce) =>
        rebuilt.add(element.widget.runtimeType.toString());
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    for (final digit in '12345'.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
    debugOnRebuildDirtyWidget = null;

    expect(find.textContaining('12,345'), findsWidgets);
    // The amount did build again, so the check above means something.
    expect(rebuilt, contains('ValueListenableBuilder<String>'));
    expect(rebuilt, isNot(contains('SendMoneyScreen')));
    expect(rebuilt, isNot(contains('PaymentKeypad')));
  });

  for (final window in [const Size(320, 568), const Size(412, 915)]) {
    final name = '${window.width.toInt()}x${window.height.toInt()}';
    testWidgets('account details fit $name at 1.5x text', (tester) async {
      await pumpApp(
        tester,
        window,
        textScale: 1.5,
        home: AccountDetailScreen(
          ledger: ledger,
          accountId: walletId,
          payments: PaymentOrchestrator(
            database.db,
            ledger,
            const RailRegistry([]),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(find.text('Reconcile'), findsOneWidget);
    });
  }
}
