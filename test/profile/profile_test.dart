import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/payments/provider_messages.dart';
import 'package:ranga/profile/profile_screen.dart';
import 'package:ranga/profile/user_profile.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_profile_store.dart';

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

  Future<void> pump(WidgetTester tester, {double textScale = 1}) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: ProfileScreen(
            appLock: unlockedAppLock(),
            appTheme: AppTheme(store: FakeAppThemeStore()),
            messages: _NoMessages(),
            profileStore: store,
            readVersion: readVersion,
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

  testWidgets('shows the app\'s name and version', (tester) async {
    await pump(tester);

    expect(find.text('ranga'), findsOneWidget);
    expect(find.text('Version 1.2.3'), findsOneWidget);
  });

  testWidgets('a problem finding the version still shows the name', (
    tester,
  ) async {
    readVersion = () async => throw Exception('no version');
    await pump(tester);

    expect(find.text('ranga'), findsOneWidget);
    expect(find.textContaining('Version'), findsNothing);
  });

  testWidgets('has the settings', (tester) async {
    await pump(tester);

    expect(find.text('Dark mode'), findsOneWidget);
    expect(find.text('Fingerprint'), findsOneWidget);
    expect(find.text('Read MTN and BK messages'), findsOneWidget);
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
    await pump(tester, textScale: 2);

    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Edit profile'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
