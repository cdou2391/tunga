import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/fx/reporting_currency.dart';
import 'package:ranga/payments/provider_messages.dart';
import 'package:ranga/profile/about_screen.dart';
import 'package:ranga/profile/profile_screen.dart';
import 'package:ranga/profile/user_profile.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/updates/app_updates_screen.dart';
import 'package:ranga/updates/app_update_scope.dart';
import 'package:ranga/updates/app_updates.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_profile_store.dart';
import '../support/fake_app_restarter.dart';
import '../support/fake_updater.dart';

class _NoMessages implements ProviderMessages {
  @override
  Future<bool> isEnabled() async => false;

  @override
  Future<void> openSettings() async {}

  @override
  Future<List<String>> active() async => const [];

  @override
  Stream<String> get incoming => const Stream.empty();
}

void main() {
  late FakeProfileStore store;
  late Future<String> Function() readVersion;

  setUp(() {
    store = FakeProfileStore();
    readVersion = () async => '1.2.3';
  });

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    ReportingCurrency? reporting,
  }) async {
    final updates = AppUpdates(FakeUpdater()..isAvailable = false);
    addTearDown(updates.dispose);
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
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
            messages: _NoMessages(),
            profileStore: store,
            readVersion: readVersion,
            reportingCurrency: reporting,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> save(WidgetTester tester) async {
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the name and number', (tester) async {
    store.profile = const UserProfile(
      name: 'Test Person',
      phone: '250788123456',
    );
    await pump(tester);

    expect(find.text('Test Person'), findsOneWidget);
    expect(find.text('+250 788 123 456'), findsOneWidget);
    expect(find.text('TP'), findsOneWidget);
  });

  testWidgets('keeps the version in About, with no app footer', (tester) async {
    await pump(tester);

    expect(find.text('ranga'), findsNothing);
    expect(find.widgetWithText(ListTile, 'Version 1.2.3'), findsOneWidget);
    await tester.ensureVisible(find.text('About Ranga'));
    await tester.tap(find.text('About Ranga'));
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsOneWidget);
    expect(find.text('Version 1.2.3'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsNothing);
    expect(find.text('Profile'), findsOneWidget);
  });

  testWidgets('a problem finding the version keeps About available', (
    tester,
  ) async {
    readVersion = () async => throw Exception('no version');
    await pump(tester);

    expect(find.text('About Ranga'), findsOneWidget);
    expect(find.text('ranga'), findsNothing);
    expect(find.textContaining('Version'), findsNothing);
    await tester.ensureVisible(find.text('About Ranga'));
    await tester.tap(find.text('About Ranga'));
    await tester.pumpAndSettle();
    expect(find.byType(AboutScreen), findsOneWidget);
    expect(find.textContaining('Version'), findsNothing);
  });

  testWidgets('has the settings', (tester) async {
    await pump(tester);

    expect(find.text('Dark mode'), findsOneWidget);
    expect(find.text('Fingerprint'), findsOneWidget);
    expect(find.text('Read MTN and BK messages'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('SECURITY')).dy,
      lessThan(tester.getTopLeft(find.text('Fingerprint')).dy),
    );
    expect(
      tester.getTopLeft(find.text('APP PREFERENCES')).dy,
      lessThan(tester.getTopLeft(find.text('Dark mode')).dy),
    );
  });

  testWidgets('Profile opens the update checker', (tester) async {
    await pump(tester);
    await tester.ensureVisible(find.text('Check for updates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check for updates'));
    await tester.pumpAndSettle();
    expect(find.byType(AppUpdatesScreen), findsOneWidget);
    expect(find.text('Updates unavailable'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with no profile yet, it invites you to add one', (tester) async {
    await pump(tester);

    expect(find.text('Add your name'), findsOneWidget);

    await tester.tap(find.text('Add your name'));
    await tester.pumpAndSettle();

    expect(field('Your name'), findsOneWidget);
  });

  testWidgets('editing changes and saves them', (tester) async {
    store.profile = const UserProfile(
      name: 'Test Person',
      phone: '250788123456',
    );
    await pump(tester);

    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();
    expect(find.text('Test Person'), findsOneWidget);
    expect(find.text('0788123456'), findsOneWidget);

    await tester.enterText(field('Your name'), '  New Name ');
    await tester.enterText(field('Phone number'), '+250 722 000 111');
    await save(tester);

    expect(find.text('New Name'), findsOneWidget);
    expect(find.text('+250 722 000 111'), findsOneWidget);
    expect(store.profile!.name, 'New Name');
    expect(store.profile!.phone, '250722000111');
  });

  testWidgets('both are needed, and the number must be real', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Add your name'));
    await tester.pumpAndSettle();

    await save(tester);
    expect(find.text('Enter your name.'), findsOneWidget);
    expect(
      find.text('Enter a Rwandan mobile number, such as 0788 123 456.'),
      findsOneWidget,
    );

    await tester.enterText(field('Your name'), 'Test');
    await tester.enterText(field('Phone number'), '12345');
    await save(tester);
    expect(store.profile, isNull);
    expect(field('Your name'), findsOneWidget);
  });

  testWidgets('a failed save says so and stays', (tester) async {
    store.failsToSave = true;
    await pump(tester);
    await tester.tap(find.text('Add your name'));
    await tester.pumpAndSettle();

    await tester.enterText(field('Your name'), 'Test');
    await tester.enterText(field('Phone number'), '0788123456');
    await save(tester);

    expect(find.text('Couldn\'t save that. Try again.'), findsOneWidget);
    expect(field('Your name'), findsOneWidget);
  });

  testWidgets('a problem reading it just shows it empty', (tester) async {
    store.failsToRead = true;
    await pump(tester);

    expect(find.text('Add your name'), findsOneWidget);
  });

  testWidgets('fits a compact phone at large text', (tester) async {
    store.profile = const UserProfile(
      name: 'A Very Long Name That Keeps Going On And On',
      phone: '250788123456',
    );
    await pump(tester, textScale: 2, reporting: ReportingCurrency());

    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('dark profile stays usable at text scale $scale', (
      tester,
    ) async {
      RangaColors.use(darkPalette);
      addTearDown(() => RangaColors.use(lightPalette));
      store.profile = const UserProfile(
        name: 'Test Person',
        phone: '250788123456',
      );
      await pump(tester, textScale: scale, reporting: ReportingCurrency());
      expect(tester.takeException(), isNull);
      await tester.scrollUntilVisible(
        find.text('About Ranga'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('ranga'), findsNothing);
      expect(find.widgetWithText(ListTile, 'Version 1.2.3'), findsOneWidget);
      await tester.tap(find.text('About Ranga'));
      await tester.pumpAndSettle();
      expect(find.byType(AboutScreen), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Open-source licences'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Open-source licences'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
