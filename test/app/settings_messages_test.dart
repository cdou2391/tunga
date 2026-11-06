import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/profile/profile_screen.dart';
import 'package:ranga/payments/provider_messages.dart';
import 'package:ranga/theme/app_theme.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';

class _FakeMessages implements ProviderMessages {
  _FakeMessages({this.enabled = false});

  bool enabled;
  int opened = 0;

  @override
  Future<bool> isEnabled() async => enabled;

  @override
  Future<void> openSettings() async => opened++;

  @override
  Future<List<String>> active() async => const [];

  @override
  Stream<String> get incoming => const Stream.empty();
}

void main() {
  Future<void> pump(WidgetTester tester, _FakeMessages messages) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        home: ProfileScreen(
          appLock: unlockedAppLock(),
          appTheme: AppTheme(store: FakeAppThemeStore()),
          messages: messages,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  bool isOn(WidgetTester tester) => tester
      .widget<SwitchListTile>(
        find.widgetWithText(SwitchListTile, 'Read MTN and BK messages'),
      )
      .value;

  testWidgets('it says what it reads before opening the phone\'s settings', (
    tester,
  ) async {
    final messages = _FakeMessages();
    await pump(tester, messages);
    expect(isOn(tester), isFalse);

    await tester.tap(find.text('Read MTN and BK messages'));
    await tester.pumpAndSettle();
    expect(find.textContaining('nothing leaves your phone'), findsOneWidget);
    expect(messages.opened, 0);

    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(messages.opened, 1);
  });

  testWidgets('saying not now opens nothing', (tester) async {
    final messages = _FakeMessages();
    await pump(tester, messages);

    await tester.tap(find.text('Read MTN and BK messages'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();

    expect(messages.opened, 0);
  });

  testWidgets('turning it off goes straight to the phone\'s settings', (
    tester,
  ) async {
    final messages = _FakeMessages(enabled: true);
    await pump(tester, messages);
    expect(isOn(tester), isTrue);

    await tester.tap(find.text('Read MTN and BK messages'));
    await tester.pumpAndSettle();

    expect(messages.opened, 1);
  });

  testWidgets('it shows the new choice on coming back', (tester) async {
    final messages = _FakeMessages();
    await pump(tester, messages);

    messages.enabled = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(isOn(tester), isTrue);
  });
}
