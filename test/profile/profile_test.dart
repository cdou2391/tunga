import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/fx/reporting_currency.dart';
import 'package:tunga/profile/profile_screen.dart';
import 'package:tunga/profile/message_settings_screen.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/updates/app_update_scope.dart';
import 'package:tunga/updates/app_updates.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_app_restarter.dart';
import '../support/fake_updater.dart';
import '../support/fake_message_source.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    ReportingCurrency? reporting,
    double height = 780,
  }) async {
    final updates = AppUpdates(FakeUpdater()..isAvailable = false);
    addTearDown(updates.dispose);
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: child!,
        ),
        home: AppUpdateScope(
          updates: updates,
          restarter: FakeAppRestarter(),
          child: ProfileScreen(
            appLock: unlockedAppLock(),
            appTheme: AppTheme(store: FakeAppThemeStore()),
            messages: FakeMessageSource(),
            reportingCurrency: reporting,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('who\'s using the app is shown in More, not here', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Add your name'), findsNothing);
    expect(find.byTooltip('Edit profile'), findsNothing);
  });

  testWidgets('has the settings, in groups', (tester) async {
    await pump(tester, height: 1600);

    expect(find.text('Dark mode'), findsOneWidget);
    expect(find.text('Fingerprint lock'), findsOneWidget);
    expect(find.text('Read messages'), findsOneWidget);
    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('SECURITY & PRIVACY'), lessThan(top('Fingerprint lock')));
    expect(top('Fingerprint lock'), lessThan(top('APPEARANCE')));
    expect(top('APPEARANCE'), lessThan(top('Dark mode')));
    expect(top('Accent colour'), lessThan(top('TEXTS & NOTIFICATIONS')));
    expect(top('TEXTS & NOTIFICATIONS'), lessThan(top('Read messages')));
    expect(top('Read messages'), lessThan(top('Phone notifications')));
  });

  testWidgets('Read Messages opens the supported sender choices', (
    tester,
  ) async {
    await pump(tester);
    await tester.ensureVisible(find.text('Read messages'));
    await tester.tap(find.text('Read messages'));
    await tester.pumpAndSettle();
    expect(find.byType(MessageSettingsScreen), findsOneWidget);
    expect(find.text('MTN MoMo'), findsOneWidget);
    expect(find.text('Bank of Kigali'), findsOneWidget);
    expect(find.textContaining('Texts from M-Money and MoMo'), findsOneWidget);
    expect(
      find.textContaining('Texts from BKeBANK, BK BANK and BKCardalert'),
      findsOneWidget,
    );
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('dark Settings stay usable at text scale $scale', (
      tester,
    ) async {
      TungaColors.use(darkPalette);
      addTearDown(() => TungaColors.use(lightPalette));
      await pump(tester, textScale: scale, reporting: ReportingCurrency());
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('Totals in'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('About tunga'), findsNothing);
      expect(find.text('Check for updates'), findsNothing);
    });
  }
}
