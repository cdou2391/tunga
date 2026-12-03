import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/accounts_screen.dart';
import 'package:tunga/app/app_shell.dart';
import 'package:tunga/app/home_screen.dart';
import 'package:tunga/app/tunga_nav_bar.dart';
import 'package:tunga/categories/categories_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/onboarding/onboarding_screen.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/security/app_lock.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/widgets/hidden_amount.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_message_source.dart';
import '../support/test_database.dart';

double _luminance(Color color) {
  double channel(double value) => value <= 0.03928
      ? value / 12.92
      : math.pow((value + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(color.r) +
      0.7152 * channel(color.g) +
      0.0722 * channel(color.b);
}

/// WCAG's contrast ratio of [foreground], drawn over [background].
double _contrast(Color foreground, Color background) {
  final a = _luminance(Color.alphaBlend(foreground, background));
  final b = _luminance(background);
  return (math.max(a, b) + 0.05) / (math.min(a, b) + 0.05);
}

class _Privacy implements BalancePrivacyStore {
  _Privacy({this.hidden = false});

  final bool hidden;

  @override
  Future<bool> isHidden() async => hidden;
  @override
  Future<void> setHidden(bool isHidden) async {}
}

void main() {
  group('every palette', () {
    for (final isDark in [false, true]) {
      for (final accent in AppAccent.values) {
        final name = '${isDark ? 'dark' : 'light'} ${accent.name}';

        test('$name: text is readable on every surface', () {
          final palette = paletteFor(isDark: isDark, accent: accent);
          for (final surface in [
            palette.background,
            palette.card,
            palette.raised,
          ]) {
            for (final text in [
              palette.text,
              palette.secondaryText,
              palette.tertiaryText,
              palette.softText,
              palette.primary,
              palette.positive,
              palette.error,
              palette.warningText,
            ]) {
              expect(_contrast(text, surface), greaterThanOrEqualTo(4.5));
            }
          }
          expect(
            _contrast(palette.onPrimaryFill, palette.primaryFill),
            greaterThanOrEqualTo(4.5),
          );
        });

        test('$name: text fields can be seen', () {
          TungaColors.use(paletteFor(isDark: isDark, accent: accent));
          addTearDown(() => TungaColors.use(lightPalette));
          for (final surface in [TungaColors.background, TungaColors.card]) {
            expect(
              _contrast(TungaColors.fieldBorder, surface),
              greaterThanOrEqualTo(3),
            );
          }
        });
      }
    }
  });

  group('the screens', () {
    late TestDatabase database;
    late Ledger ledger;

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db);
      ledger.createAccount(
        name: 'Main MTN',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        maskedIdentifier: '1234',
        openingBalanceMinor: 743000,
      );
    });

    tearDown(() => database.dispose());

    Widget app(Widget home) => MaterialApp(
      theme: buildTungaTheme(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: home,
    );

    Widget shell({bool hidden = false}) => AppShell(
      ledger: ledger,
      payments: PaymentOrchestrator(
        database.db,
        ledger,
        const RailRegistry([]),
      ),
      appLock: unlockedAppLock(),
      appTheme: AppTheme(store: FakeAppThemeStore()),
      privacyStore: _Privacy(hidden: hidden),
    );

    Future<void> expectReachable(WidgetTester tester) async {
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    testWidgets('Pay\'s controls are big enough and named', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(shell()));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(TungaNavBar),
          matching: find.text('Pay'),
        ),
      );
      await tester.pumpAndSettle();

      await expectReachable(tester);
      handle.dispose();
    });

    testWidgets('back buttons and tabs are big enough and named', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(AccountsScreen(ledger: ledger)));
      await tester.pumpAndSettle();
      await expectReachable(tester);

      await tester.pumpWidget(app(CategoriesScreen(ledger: ledger)));
      await tester.pumpAndSettle();
      await expectReachable(tester);
      handle.dispose();
    });

    testWidgets('onboarding\'s controls are big enough and named', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        app(
          OnboardingScreen(
            ledger: ledger,
            appLock: AppLock(auth: FakeDeviceAuth(), store: FakeAppLockStore()),
            messages: FakeMessageSource(),
            onFinished: () {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      await expectReachable(tester);

      await tester.tap(find.text('Skip'));
      await tester.pumpAndSettle();
      await expectReachable(tester);

      await tester.tap(find.text('Find accounts automatically'));
      await tester.pumpAndSettle();
      await expectReachable(tester);
      handle.dispose();
    });

    testWidgets('hidden balances are read as hidden, not as dots', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(shell(hidden: true)));
      await tester.pumpAndSettle();

      expect(find.bySemanticsLabel(RegExp(hiddenAmount)), findsNothing);
      expect(find.bySemanticsLabel(RegExp('hidden')), findsWidgets);
      handle.dispose();
    });

    testWidgets('section titles are headings', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(AccountsScreen(ledger: ledger)));
      await tester.pumpAndSettle();

      expect(
        tester.getSemantics(find.text('Your accounts')),
        matchesSemantics(label: 'Your accounts', isHeader: true),
      );
      handle.dispose();
    });
  });
}
