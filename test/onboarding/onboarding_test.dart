import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/onboarding/onboarding_screen.dart';
import 'package:ranga/security/app_lock.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_profile_store.dart';
import '../support/test_database.dart';

class FakeOnboardingStore implements OnboardingStore {
  FakeOnboardingStore({this.done = false});

  bool done;
  Object? readError;

  @override
  Future<bool> isDone() async {
    final error = readError;
    if (error != null) throw error;
    return done;
  }

  @override
  Future<void> markDone() async => done = true;
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late FakeDeviceAuth auth;
  late FakeAppLockStore lockStore;
  late AppLock appLock;
  late FakeOnboardingStore store;
  late FakeProfileStore profiles;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    auth = FakeDeviceAuth();
    lockStore = FakeAppLockStore();
    appLock = AppLock(auth: auth, store: lockStore);
    store = FakeOnboardingStore();
    profiles = FakeProfileStore();
  });

  tearDown(() => database.dispose());

  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    bool pastWelcome = true,
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: OnboardingGate(
            ledger: ledger,
            appLock: appLock,
            store: store,
            profileStore: profiles,
            child: const Text('The app'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    if (pastWelcome &&
        find.text('Move money. Stay in control.').evaluate().isNotEmpty) {
      await tester.scrollUntilVisible(
        find.text('Get started'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Get started'));
      await tester.pumpAndSettle();
    }
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> enterDetails(WidgetTester tester) async {
    await tester.enterText(field('Your name'), 'Test Person');
    await tester.enterText(field('MoMo number'), '0788 123 456');
  }

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.scrollUntilVisible(
      find.text(label),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('the first open welcomes, with both ways in', (tester) async {
    await pump(tester, pastWelcome: false);

    expect(find.text('Move money. Stay in control.'), findsOneWidget);
    expect(find.text('Quick payments'), findsOneWidget);
    expect(find.text('Track accounts'), findsOneWidget);
    expect(find.text('Clear activity history'), findsOneWidget);
    expect(find.text('Get started'), findsOneWidget);
    expect(find.text('I already use Ranga'), findsOneWidget);
    expect(find.text('The app'), findsNothing);
    expect(store.done, isFalse);
  });

  testWidgets('I already use Ranga goes straight to the app', (tester) async {
    await pump(tester, pastWelcome: false);

    await tap(tester, 'I already use Ranga');

    expect(find.text('The app'), findsOneWidget);
    expect(store.done, isTrue);
    expect(ledger.accounts(), isEmpty);
  });

  testWidgets('the welcome fits a compact phone at large text', (tester) async {
    await pump(tester, textScale: 2, pastWelcome: false);

    expect(tester.takeException(), isNull);
    await tap(tester, 'Get started');
    expect(find.text('Add your MoMo account'), findsOneWidget);
  });

  testWidgets('Get started asks for a MoMo account', (tester) async {
    await pump(tester);

    expect(find.text('Add your MoMo account'), findsOneWidget);
    expect(find.text('Step 1 of 2'), findsOneWidget);
    expect(find.text('The app'), findsNothing);
  });

  testWidgets('both steps done opens the app, with Pay enabled and a lock', (
    tester,
  ) async {
    await pump(tester);

    await enterDetails(tester);
    await tester.enterText(field('Balance'), '42,000');
    await tap(tester, 'Add account');

    final account = ledger.accounts().single;
    expect(account.name, 'MoMo');
    expect(account.type, TrackedAccountType.mobileWallet);
    expect(account.institution, 'MTN MoMo');
    expect(account.fundingProvider, 'MTN MoMo');
    expect(account.balanceMinor, 42000);
    expect(find.text('Secure Ranga'), findsOneWidget);
    expect(find.text('Step 2 of 2'), findsOneWidget);
    expect(store.done, isFalse);

    await tap(tester, 'Turn on fingerprint');

    expect(appLock.isEnabled, isTrue);
    expect(lockStore.enabled, isTrue);
    expect(find.text('The app'), findsOneWidget);
    expect(store.done, isTrue);
  });

  testWidgets('adding the account saves your name and number', (tester) async {
    await pump(tester);

    await enterDetails(tester);
    await tester.enterText(field('Balance'), '1000');
    await tap(tester, 'Add account');

    expect(profiles.profile!.name, 'Test Person');
    expect(profiles.profile!.phone, '250788123456');
    expect(ledger.accounts().single.maskedIdentifier, '3456');
    expect(find.text('Secure Ranga'), findsOneWidget);
  });

  testWidgets('your name and an MTN number are needed', (tester) async {
    await pump(tester);

    await tester.enterText(field('Balance'), '1000');
    await tap(tester, 'Add account');
    expect(find.text('Enter your name.'), findsOneWidget);
    expect(
      find.text('Enter your MTN number, such as 0788 123 456.'),
      findsOneWidget,
    );
    expect(ledger.accounts(), isEmpty);

    await tester.enterText(field('Your name'), 'Test Person');
    await tester.enterText(field('MoMo number'), '0728123456');
    await tap(tester, 'Add account');
    expect(ledger.accounts(), isEmpty);
    expect(profiles.profile, isNull);
  });

  testWidgets('skipping saves no profile', (tester) async {
    await pump(tester);

    await tap(tester, 'Skip for now');

    expect(profiles.profile, isNull);
  });

  testWidgets('a problem saving your name doesn\'t stand in the way', (
    tester,
  ) async {
    profiles.failsToSave = true;
    await pump(tester);

    await enterDetails(tester);
    await tester.enterText(field('Balance'), '1000');
    await tap(tester, 'Add account');

    expect(ledger.accounts(), hasLength(1));
    expect(find.text('Secure Ranga'), findsOneWidget);
  });

  testWidgets('both steps can be skipped', (tester) async {
    await pump(tester);

    await tap(tester, 'Skip for now');
    expect(ledger.accounts(), isEmpty);
    expect(find.text('Secure Ranga'), findsOneWidget);

    await tap(tester, 'Skip for now');
    expect(appLock.isEnabled, isFalse);
    expect(auth.asked, 0);
    expect(find.text('The app'), findsOneWidget);
    expect(store.done, isTrue);
  });

  testWidgets('the account needs a name and a balance', (tester) async {
    await pump(tester);

    await tester.enterText(field('Account name'), '');
    await tap(tester, 'Add account');

    expect(find.text('Enter a name for this account.'), findsOneWidget);
    expect(
      find.text('Enter what this account holds today, or 0 if it\'s empty.'),
      findsOneWidget,
    );
    expect(ledger.accounts(), isEmpty);
  });

  testWidgets('a balance of zero is fine', (tester) async {
    await pump(tester);

    await enterDetails(tester);
    await tester.enterText(field('Balance'), '0');
    await tap(tester, 'Add account');

    expect(ledger.accounts().single.balanceMinor, 0);
  });

  testWidgets('a balance can\'t be negative', (tester) async {
    await pump(tester);

    await enterDetails(tester);
    await tester.enterText(field('Balance'), '-5');
    await tap(tester, 'Add account');

    expect(ledger.accounts(), isEmpty);
  });

  testWidgets('with no fingerprint on the phone, it says so and can skip', (
    tester,
  ) async {
    auth.fingerprint = false;
    await pump(tester);
    await tap(tester, 'Skip for now');

    await tap(tester, 'Turn on fingerprint');

    expect(find.textContaining('Add a fingerprint'), findsOneWidget);
    expect(find.text('Secure Ranga'), findsOneWidget);
    expect(appLock.isEnabled, isFalse);

    await tap(tester, 'Skip for now');
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('refusing the fingerprint stays on the step', (tester) async {
    auth.result = DeviceAuthResult.refused;
    await pump(tester);
    await tap(tester, 'Skip for now');

    await tap(tester, 'Turn on fingerprint');

    expect(find.text('Secure Ranga'), findsOneWidget);
    expect(appLock.isEnabled, isFalse);
  });

  testWidgets('it doesn\'t show again once finished', (tester) async {
    store.done = true;
    await pump(tester);

    expect(find.text('The app'), findsOneWidget);
    expect(find.text('Add your MoMo account'), findsNothing);
  });

  testWidgets('someone who already has accounts never sees it', (tester) async {
    ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'BK',
      openingBalanceMinor: 0,
    );
    await pump(tester);

    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('a storage problem doesn\'t stand in the way', (tester) async {
    store.readError = Exception('storage');
    await pump(tester);

    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('fits a compact phone at large text', (tester) async {
    await pump(tester, textScale: 2);
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('Skip for now'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    await tap(tester, 'Skip for now');
    expect(find.text('Secure Ranga'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
