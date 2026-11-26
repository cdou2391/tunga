import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/more_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/profile/about_screen.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/updates/app_update_scope.dart';
import 'package:tunga/updates/app_updates.dart';
import 'package:tunga/updates/app_updates_screen.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_restarter.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_profile_store.dart';
import '../support/fake_updater.dart';
import '../support/test_database.dart';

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
    Future<String> Function()? readVersion,
    double textScale = 1,
  }) async {
    final updates = AppUpdates(FakeUpdater()..isAvailable = false);
    addTearDown(updates.dispose);
    tester.view.physicalSize = const Size(320, 640);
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
          child: MoreScreen(
            ledger: ledger,
            payments: PaymentOrchestrator(
              database.db,
              ledger,
              RailRegistry([]),
            ),
            appLock: unlockedAppLock(),
            appTheme: AppTheme(store: FakeAppThemeStore()),
            profileStore: FakeProfileStore(),
            readVersion: readVersion ?? () async => '1.2.3',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      find.text(label),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('ends with updates, then About with the version', (tester) async {
    await pump(tester);
    await tester.scrollUntilVisible(
      find.text('Version 1.2.3'),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(top('Backup'), lessThan(top('Check for updates')));
    expect(top('Check for updates'), lessThan(top('About tunga')));
    expect(top('About tunga'), lessThan(top('Version 1.2.3')));
  });

  testWidgets('About opens with the version', (tester) async {
    await pump(tester);

    await open(tester, 'About tunga');

    expect(find.byType(AboutScreen), findsOneWidget);
    expect(find.text('Version 1.2.3'), findsOneWidget);
  });

  testWidgets('a problem finding the version keeps About available', (
    tester,
  ) async {
    await pump(tester, readVersion: () async => throw Exception('no version'));

    await open(tester, 'About tunga');

    expect(find.byType(AboutScreen), findsOneWidget);
    expect(find.textContaining('Version'), findsNothing);
  });

  testWidgets('Check for updates opens the update checker', (tester) async {
    await pump(tester);

    await open(tester, 'Check for updates');

    expect(find.byType(AppUpdatesScreen), findsOneWidget);
    expect(find.text('Updates unavailable'), findsOneWidget);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('fits a compact phone at text scale $scale', (tester) async {
      TungaColors.use(darkPalette);
      addTearDown(() => TungaColors.use(lightPalette));
      await pump(tester, textScale: scale);

      await tester.scrollUntilVisible(
        find.text('Version 1.2.3'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  }
}
