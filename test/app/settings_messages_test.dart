import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/profile/profile_screen.dart';
import 'package:tunga/payments/message_senders.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/fake_message_source.dart';

void main() {
  Future<void> pump(WidgetTester tester, FakeMessageSource messages) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: ProfileScreen(
          appLock: unlockedAppLock(),
          appTheme: AppTheme(store: FakeAppThemeStore()),
          messages: messages,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Read messages'));
    await tester.tap(find.text('Read messages'));
    await tester.pumpAndSettle();
  }

  Future<void> openAccess(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      find.text('Enable notification access'),
      250,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Enable notification access'));
    await tester.pumpAndSettle();
  }

  testWidgets('it says what it reads before opening the phone\'s settings', (
    tester,
  ) async {
    final messages = FakeMessageSource();
    await pump(tester, messages);
    expect(find.text('MTN MoMo'), findsOneWidget);
    expect(find.text('Bank of Kigali'), findsOneWidget);
    expect(find.textContaining('Texts from M-Money and MoMo'), findsOneWidget);
    expect(
      find.textContaining('Texts from BKeBANK, BK BANK and BKCardalert'),
      findsOneWidget,
    );
    expect(find.textContaining('Other texts are never read'), findsOneWidget);
    expect(messages.opens, 0);
    await openAccess(tester);
    expect(
      find.textContaining('Android grants access to notifications broadly'),
      findsOneWidget,
    );
    expect(messages.opens, 1);
  });

  testWidgets('leaving sender choices does not request Android access', (
    tester,
  ) async {
    final messages = FakeMessageSource();
    await pump(tester, messages);

    await tester.pageBack();
    await tester.pumpAndSettle();

    expect(find.text('Settings'), findsOneWidget);
    expect(messages.opens, 0);
  });

  testWidgets(
    'turning one institution off stays in tunga and keeps the other',
    (tester) async {
      final messages = FakeMessageSource()..access = true;
      messages.senders.updateAll((sender, enabled) => true);
      await pump(tester, messages);
      final mtn = find.widgetWithText(SwitchListTile, 'MTN MoMo');
      await tester.ensureVisible(mtn);
      await tester.tap(mtn);
      await tester.pumpAndSettle();

      expect(messages.senders[MessageSender.mMoney], isFalse);
      expect(messages.senders[MessageSender.momo], isFalse);
      expect(messages.senders[MessageSender.bk], isTrue);
      expect(messages.senders[MessageSender.bkBank], isTrue);
      expect(messages.senders[MessageSender.bkCard], isTrue);
      expect(messages.opens, 0);
    },
  );

  testWidgets('it shows the new choice on coming back', (tester) async {
    final messages = FakeMessageSource();
    await pump(tester, messages);

    await openAccess(tester);
    messages.access = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Notification access is enabled'), findsOneWidget);
    expect(messages.senders.values, everyElement(isFalse));
  });
}
