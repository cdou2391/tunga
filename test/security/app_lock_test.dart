import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/profile/profile_screen.dart';
import 'package:tunga/security/app_lock.dart';
import 'package:tunga/security/app_lock_gate.dart';
import 'package:tunga/security/screen_privacy.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';

void main() {
  late FakeDeviceAuth auth;
  late FakeAppLockStore store;
  late DateTime now;

  setUp(() {
    auth = FakeDeviceAuth();
    store = FakeAppLockStore();
    now = DateTime(2026, 11, 5, 12);
  });

  AppLock lock() => AppLock(auth: auth, store: store, now: () => now);

  group('opening the app', () {
    test('asks nothing when the lock is off', () async {
      final appLock = lock();
      await appLock.load();

      expect(appLock.isLocked, isFalse);
      expect(auth.asked, 0);
    });

    test('unlocks when the person passes', () async {
      store.enabled = true;
      final appLock = lock();
      await appLock.load();

      expect(auth.asked, 1);
      expect(appLock.isLocked, isFalse);
    });

    test('stays locked when they don\'t, and can ask again', () async {
      store.enabled = true;
      auth.result = DeviceAuthResult.refused;
      final appLock = lock();
      await appLock.load();
      expect(appLock.isLocked, isTrue);

      auth.result = DeviceAuthResult.passed;
      await appLock.unlock();
      expect(appLock.isLocked, isFalse);
    });

    test('a phone with no screen lock doesn\'t shut them out', () async {
      store.enabled = true;
      auth.result = DeviceAuthResult.notSetUp;
      final appLock = lock();
      await appLock.load();

      expect(appLock.isLocked, isFalse);
    });

    test('locks if the choice can\'t be read', () async {
      store.readError = Exception('storage');
      auth.result = DeviceAuthResult.refused;
      final appLock = lock();
      await appLock.load();

      expect(appLock.isLocked, isTrue);
    });
  });

  group('coming back', () {
    Future<AppLock> unlocked() async {
      store.enabled = true;
      final appLock = lock();
      await appLock.load();
      auth.asked = 0;
      return appLock;
    }

    test('within a minute doesn\'t lock, as after a USSD prompt', () async {
      final appLock = await unlocked();

      appLock.didLeave();
      now = now.add(const Duration(seconds: 59));
      await appLock.didReturn();

      expect(appLock.isLocked, isFalse);
      expect(auth.asked, 0);
    });

    test('after a minute locks and asks', () async {
      final appLock = await unlocked();
      auth.result = DeviceAuthResult.refused;

      appLock.didLeave();
      now = now.add(const Duration(minutes: 1));
      await appLock.didReturn();

      expect(appLock.isLocked, isTrue);
      expect(auth.asked, 1);
    });

    test('the time counts from first leaving', () async {
      final appLock = await unlocked();
      auth.result = DeviceAuthResult.refused;

      appLock.didLeave();
      now = now.add(const Duration(seconds: 40));
      appLock.didLeave();
      now = now.add(const Duration(seconds: 40));
      await appLock.didReturn();

      expect(appLock.isLocked, isTrue);
    });

    test('never locks when the lock is off', () async {
      final appLock = lock();
      await appLock.load();

      appLock.didLeave();
      now = now.add(const Duration(hours: 1));
      await appLock.didReturn();

      expect(appLock.isLocked, isFalse);
      expect(auth.asked, 0);
    });
  });

  group('changing the setting', () {
    test('turning on checks first, and saves', () async {
      final appLock = lock();
      await appLock.load();

      expect(await appLock.setEnabled(true), AppLockChange.changed);

      expect(auth.asked, 1);
      expect(appLock.isEnabled, isTrue);
      expect(store.enabled, isTrue);
    });

    test('turning on needs a fingerprint on the phone', () async {
      auth.fingerprint = false;
      final appLock = lock();
      await appLock.load();

      expect(await appLock.setEnabled(true), AppLockChange.noFingerprint);

      expect(auth.asked, 0);
      expect(appLock.isEnabled, isFalse);
      expect(store.enabled, isFalse);
    });

    test('refusing changes nothing, either way', () async {
      final appLock = lock();
      await appLock.load();
      auth.result = DeviceAuthResult.refused;
      expect(await appLock.setEnabled(true), AppLockChange.refused);
      expect(store.enabled, isFalse);

      store.enabled = true;
      auth.result = DeviceAuthResult.passed;
      final on = lock();
      await on.load();
      auth.result = DeviceAuthResult.refused;
      expect(await on.setEnabled(false), AppLockChange.refused);
      expect(on.isEnabled, isTrue);
      expect(store.enabled, isTrue);
    });

    test('turning off checks first too', () async {
      store.enabled = true;
      final appLock = lock();
      await appLock.load();
      auth.asked = 0;

      expect(await appLock.setEnabled(false), AppLockChange.changed);

      expect(auth.asked, 1);
      expect(store.enabled, isFalse);
    });

    test('a choice that can\'t be saved isn\'t applied', () async {
      final appLock = lock();
      await appLock.load();
      store.writeError = Exception('storage');

      expect(await appLock.setEnabled(true), AppLockChange.notSaved);

      expect(appLock.isEnabled, isFalse);
    });
  });

  group('the screens', () {
    late _FakeScreen screen;
    setUp(() => screen = _FakeScreen());

    Future<void> pumpGate(WidgetTester tester, AppLock appLock) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          builder: (context, child) =>
              AppLockGate(lock: appLock, screen: screen, child: child!),
          home: const Scaffold(body: Text('Secret')),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('the screen is hidden from previews while the lock is on', (
      tester,
    ) async {
      final appLock = lock();
      await pumpGate(tester, appLock);
      expect(screen.calls, [false]);

      await appLock.setEnabled(true);
      await tester.pumpAndSettle();
      expect(screen.calls, [false, true]);

      await appLock.setEnabled(false);
      await tester.pumpAndSettle();
      expect(screen.calls, [false, true, false]);
    });

    testWidgets('a lock that\'s on hides the screen from the start', (
      tester,
    ) async {
      store.enabled = true;
      await pumpGate(tester, lock());

      expect(screen.calls, [true]);
    });

    testWidgets('the lock covers the app, and Unlock opens it', (tester) async {
      store.enabled = true;
      auth.result = DeviceAuthResult.refused;
      await pumpGate(tester, lock());

      expect(find.text('tunga is locked'), findsOneWidget);
      expect(find.text('Secret'), findsNothing);

      auth.result = DeviceAuthResult.passed;
      await tester.tap(find.text('Unlock'));
      await tester.pumpAndSettle();

      expect(find.text('tunga is locked'), findsNothing);
      expect(find.text('Secret'), findsOneWidget);
    });

    testWidgets('going away for a while locks it', (tester) async {
      store.enabled = true;
      await pumpGate(tester, lock());
      expect(find.text('Secret'), findsOneWidget);

      auth.result = DeviceAuthResult.refused;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = now.add(const Duration(minutes: 2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(find.text('tunga is locked'), findsOneWidget);
      expect(find.text('Secret'), findsNothing);
    });

    Future<void> pumpSettings(WidgetTester tester, AppLock appLock) async {
      await appLock.load();
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: ProfileScreen(
            appLock: appLock,
            appTheme: AppTheme(store: FakeAppThemeStore()),
          ),
        ),
      );
    }

    testWidgets('the switch turns it on and off', (tester) async {
      final appLock = lock();
      await pumpSettings(tester, appLock);
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Fingerprint lock'),
            )
            .value,
        isFalse,
      );

      await tester.tap(find.text('Fingerprint lock'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Fingerprint lock'),
            )
            .value,
        isTrue,
      );
      expect(store.enabled, isTrue);

      await tester.tap(find.text('Fingerprint lock'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Fingerprint lock'),
            )
            .value,
        isFalse,
      );
      expect(store.enabled, isFalse);
    });

    testWidgets('with no fingerprint on the phone, it says so', (tester) async {
      auth.fingerprint = false;
      await pumpSettings(tester, lock());

      await tester.tap(find.text('Fingerprint lock'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Add a fingerprint'), findsOneWidget);
      expect(
        tester
            .widget<SwitchListTile>(
              find.widgetWithText(SwitchListTile, 'Fingerprint lock'),
            )
            .value,
        isFalse,
      );
    });
  });
}

class _FakeScreen implements ScreenPrivacy {
  final calls = <bool>[];

  @override
  Future<void> setHidden(bool hidden) async => calls.add(hidden);
}
