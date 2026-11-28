import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/fx/reporting_currency.dart';
import 'package:tunga/profile/profile_screen.dart';
import 'package:tunga/profile/message_settings_screen.dart';
import 'package:tunga/profile/user_profile.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/updates/app_update_scope.dart';
import 'package:tunga/updates/app_updates.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_profile_store.dart';
import '../support/fake_app_restarter.dart';
import '../support/fake_updater.dart';
import '../support/fake_message_source.dart';

void main() {
  late FakeProfileStore store;

  setUp(() {
    store = FakeProfileStore();
  });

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
            profileStore: store,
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
      TungaColors.use(darkPalette);
      addTearDown(() => TungaColors.use(lightPalette));
      store.profile = const UserProfile(
        name: 'Test Person',
        phone: '250788123456',
      );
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
