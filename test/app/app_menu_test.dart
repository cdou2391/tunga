import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:tunga/app/app_menu.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/places/merchant_places_screen.dart';
import 'package:tunga/profile/about_screen.dart';
import 'package:tunga/profile/profile_screen.dart';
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
    FakeUpdater? updater,
    Size size = const Size(320, 640),
  }) async {
    final updates = AppUpdates(updater ?? (FakeUpdater()..isAvailable = false));
    addTearDown(updates.dispose);
    if (updater != null) await updates.check();
    tester.view.physicalSize = size;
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
          child: AppMenu(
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

  testWidgets('groups features, with Settings and About last', (tester) async {
    await pump(tester, size: const Size(320, 1600));

    double top(String text) => tester.getTopLeft(find.text(text)).dy;
    expect(find.text('Add your name'), findsOneWidget);
    expect(top('Add your name'), lessThan(top('MONEY')));
    expect(top('MONEY'), lessThan(top('Accounts')));
    expect(top('Planned payments'), lessThan(top('PEOPLE & LABELS')));
    expect(top('Merchant places'), lessThan(top('YOUR DATA')));
    expect(top('Data export'), lessThan(top('APP')));
    expect(top('APP'), lessThan(top('Settings')));
    expect(top('Settings'), lessThan(top('About tunga')));
    expect(find.text('Check for updates'), findsNothing);
    // It's a tab of its own.
    expect(find.text('Budgets'), findsNothing);
  });

  testWidgets('the profile card changes the name and number', (tester) async {
    await pump(tester);

    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextFormField, 'Your name'), findsOneWidget);
    expect(find.byType(ProfileScreen), findsNothing);
  });

  testWidgets('Settings opens from its row', (tester) async {
    await pump(tester);

    await open(tester, 'Settings');

    expect(find.byType(ProfileScreen), findsOneWidget);
    expect(find.text('Fingerprint lock'), findsOneWidget);
    expect(find.text('Add your name'), findsNothing);
  });

  testWidgets('Merchant places opens the saved places', (tester) async {
    await pump(tester);

    await open(tester, 'Merchant places');

    expect(find.byType(MerchantPlacesScreen), findsOneWidget);
    expect(find.textContaining('No places yet.'), findsOneWidget);
  });

  testWidgets('About shows a dot once an update is ready', (tester) async {
    final updater = FakeUpdater()..next = const Patch(number: 2);
    await pump(tester, updater: updater);
    await tester.scrollUntilVisible(
      find.text('Version 1.2.3 · Update ready'),
      200,
      scrollable: find.byType(Scrollable).first,
    );

    expect(find.text('Version 1.2.3 · Update ready'), findsOneWidget);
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

  testWidgets('About checks for updates', (tester) async {
    await pump(tester);

    await open(tester, 'About tunga');
    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();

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
