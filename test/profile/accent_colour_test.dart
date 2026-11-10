import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/profile/profile_screen.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_profile_store.dart';

void main() {
  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('choose steel blue and green, dark=$dark scale=$scale', (
        tester,
      ) async {
        final store = FakeAppThemeStore()..dark = dark;
        final appTheme = AppTheme(store: store);
        addTearDown(appTheme.dispose);
        addTearDown(() => RangaColors.use(lightPalette));
        await appTheme.load();
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ListenableBuilder(
            listenable: appTheme,
            builder: (context, _) => MaterialApp(
              theme: buildRangaTheme(),
              themeAnimationDuration: Duration.zero,
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: ProfileScreen(
                appLock: unlockedAppLock(),
                appTheme: appTheme,
                profileStore: FakeProfileStore(),
                readVersion: () async => '0.24.9',
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final accentRow = find.widgetWithText(ListTile, 'Accent colour');
        await tester.ensureVisible(accentRow);
        await tester.pumpAndSettle();
        await tester.tap(accentRow);
        await tester.pumpAndSettle();
        expect(find.text('Green'), findsWidgets);
        await tester.tap(find.widgetWithText(ListTile, 'Steel blue').last);
        await tester.pumpAndSettle();
        expect(appTheme.accent, AppAccent.steelBlue);
        expect(store.accent, AppAccent.steelBlue);
        expect(appTheme.isDark, dark);
        expect(find.widgetWithText(ListTile, 'Steel blue'), findsOneWidget);
        final theme = Theme.of(tester.element(find.text('Profile')));
        expect(
          theme.colorScheme.primary,
          paletteFor(isDark: dark, accent: AppAccent.steelBlue).primary,
        );
        expect(tester.takeException(), isNull);
        final darkRow = find.widgetWithText(SwitchListTile, 'Dark mode');
        await tester.ensureVisible(darkRow);
        await tester.pumpAndSettle();
        await tester.tap(darkRow);
        await tester.pumpAndSettle();
        expect(appTheme.isDark, !dark);
        expect(appTheme.accent, AppAccent.steelBlue);
        await tester.ensureVisible(accentRow);
        await tester.pumpAndSettle();
        await tester.tap(accentRow);
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Green').last);
        await tester.pumpAndSettle();
        expect(appTheme.accent, AppAccent.green);
        expect(store.accent, AppAccent.green);
        expect(appTheme.isDark, !dark);
        expect(tester.takeException(), isNull);
      });
    }
  }
}
