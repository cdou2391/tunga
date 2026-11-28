import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/notifications/phone_notices.dart';
import 'package:tunga/payments/account_finder.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/planned/phone_reminders.dart';
import 'package:tunga/profile/profile_screen.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_message_source.dart';
import '../support/fake_profile_store.dart';
import '../support/test_database.dart';

class _Notices implements PhoneNotices {
  bool enabled = false;
  final found = <FoundAccount>[];

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> setEnabled(bool value) async => enabled = value;

  @override
  Future<void> accountFound(FoundAccount account) async => found.add(account);
}

class _Reminders implements PhoneReminders {
  _Reminders(this.access);

  final NotificationAccess access;
  int asked = 0;

  @override
  Future<void> sync(List<PhoneReminder> reminders) async {}

  @override
  Future<NotificationAccess> requestAccess() async {
    asked++;
    return access;
  }

  @override
  Future<void> openSettings() async {}
}

// Made up, in MoMo's and BK's formats.
const _momoFirst =
    'You have received 10000 RWF from TEST PERSON (*********915) at '
    '2026-10-01 10:00:00. Message from sender: x. Balance:42210 RWF. FT '
    'Id: 31750000001.';
const _momoSecond =
    '*165*S*5000 RWF transferred to Test PERSON (250788123456) at 2026-10-02 '
    '18:47:49 .Fee: 20RWF.Balance: 37190RWF.';
const _bk =
    'Dear TEST PERSON, your account ********5678 has been credited RWF7,000. '
    'Ref: FT00000TEST1 on 04-10-2026 18:00:00. Txn Description: Test . Txn '
    'Charge: RWF0. Notification Charge: RWF0. Available Balance: RWF17,000. '
    'For inquiries call BK: 250700000000.';

void main() {
  group('a text about an untracked account', () {
    late TestDatabase database;
    late Ledger ledger;
    late _Notices notices;
    late PaymentOrchestrator payments;
    final now = DateTime.utc(2026, 10, 5, 10);

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now);
      notices = _Notices();
      payments = PaymentOrchestrator(
        database.db,
        ledger,
        const RailRegistry([]),
        now: () => now,
        onNewAccount: notices.accountFound,
      );
    });

    tearDown(() => database.dispose());

    test('tells the person once, the first time', () {
      payments.receiveMessage(_momoFirst);
      payments.receiveMessage(_momoSecond);
      payments.receiveMessage(_momoFirst);

      expect(notices.found.map(foundAccountName), ['MTN MoMo']);
    });

    test('names a bank account by its last digits', () {
      payments.receiveMessage(_bk);

      expect(notices.found.map(foundAccountName), ['Bank of Kigali ••5678']);
    });

    test('not once it is tracked or turned down', () {
      ledger.skipFoundAccounts(['momo']);
      payments.receiveMessage(_momoFirst);

      expect(notices.found, isEmpty);
    });
  });

  group('the switch in Settings', () {
    Future<void> pump(
      WidgetTester tester,
      _Notices notices,
      _Reminders reminders,
    ) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: ProfileScreen(
            appLock: unlockedAppLock(),
            appTheme: AppTheme(store: FakeAppThemeStore()),
            messages: FakeMessageSource(),
            profileStore: FakeProfileStore(),
            phoneNotices: notices,
            phoneReminders: reminders,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    Finder tile() => find.widgetWithText(SwitchListTile, 'Phone notifications');

    testWidgets('turning it on asks to notify, then saves it', (tester) async {
      final notices = _Notices();
      final reminders = _Reminders(NotificationAccess.granted);
      await pump(tester, notices, reminders);

      await tester.tap(tile());
      await tester.pumpAndSettle();

      expect(reminders.asked, 1);
      expect(notices.enabled, isTrue);
      expect(tester.widget<SwitchListTile>(tile()).value, isTrue);

      await tester.tap(tile());
      await tester.pumpAndSettle();
      expect(notices.enabled, isFalse);
      expect(reminders.asked, 1);
    });

    testWidgets('without permission it stays off', (tester) async {
      final notices = _Notices();
      await pump(tester, notices, _Reminders(NotificationAccess.denied));

      await tester.tap(tile());
      await tester.pumpAndSettle();

      expect(notices.enabled, isFalse);
      expect(tester.widget<SwitchListTile>(tile()).value, isFalse);
      expect(find.text('Notifications are off for tunga'), findsOneWidget);
    });
  });
}
