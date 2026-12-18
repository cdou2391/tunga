import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/payments/message_senders.dart';
import 'package:tunga/payments/provider_messages.dart';
import 'package:tunga/profile/message_settings_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_message_source.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    FakeMessageSource source, {
    double scale = 1,
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: MessageSettingsScreen(messages: source),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder tile(MessageInstitution institution) =>
      find.widgetWithText(SwitchListTile, institution.label);

  bool isOn(WidgetTester tester, MessageInstitution institution) =>
      tester.widget<SwitchListTile>(tile(institution)).value;

  testWidgets(
    'an institution turns all its sender IDs on, and stays on when reopened',
    (tester) async {
      final source = FakeMessageSource();
      await pump(tester, source);
      expect(
        find.textContaining('Other texts are never read'),
        findsOneWidget,
      );
      await tester.ensureVisible(tile(MessageInstitution.mtn));
      await tester.tap(tile(MessageInstitution.mtn));
      await tester.pumpAndSettle();
      expect(source.senders, {
        MessageSender.mMoney: true,
        MessageSender.bk: false,
        MessageSender.bkBank: false,
        MessageSender.bkCard: false,
        MessageSender.momo: true,
        MessageSender.airtel: false,
        MessageSender.imBank: false,
      });
      await tester.pumpWidget(const SizedBox());
      await pump(tester, source);
      expect(isOn(tester, MessageInstitution.mtn), isTrue);
      expect(isOn(tester, MessageInstitution.bk), isFalse);
      expect(source.opens, 0);
    },
  );

  testWidgets('it shows on while any of its sender IDs is read, and turns '
      'them all off together', (tester) async {
    final source = FakeMessageSource()..senders[MessageSender.bkCard] = true;
    await pump(tester, source);
    expect(isOn(tester, MessageInstitution.bk), isTrue);

    await tester.ensureVisible(tile(MessageInstitution.bk));
    await tester.tap(tile(MessageInstitution.bk));
    await tester.pumpAndSettle();

    expect(source.senders.values, everyElement(isFalse));
    expect(isOn(tester, MessageInstitution.bk), isFalse);
  });

  testWidgets('a failed save leaves the previous choice in place', (
    tester,
  ) async {
    final source = FakeMessageSource()..failSave = true;
    await pump(tester, source);
    await tester.ensureVisible(tile(MessageInstitution.mtn));
    await tester.tap(tile(MessageInstitution.mtn));
    await tester.pumpAndSettle();
    expect(find.textContaining('Couldn’t save that choice'), findsOneWidget);
    expect(isOn(tester, MessageInstitution.mtn), isFalse);
    expect(find.textContaining('private write failure'), findsNothing);
  });

  testWidgets(
    'access is separate from selected IDs and refreshes on returning',
    (tester) async {
      final source = FakeMessageSource()..senders[MessageSender.momo] = true;
      await pump(tester, source);
      final enable = find.text('Enable notification access');
      await tester.scrollUntilVisible(enable, 250);
      await tester.pumpAndSettle();
      await tester.tap(enable);
      await tester.pumpAndSettle();
      expect(source.opens, 1);
      source.access = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Notification access is enabled'), findsOneWidget);
      expect(source.senders[MessageSender.momo], isTrue);
      expect(source.senders[MessageSender.mMoney], isFalse);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('a failed settings read can be retried without assuming access', (
    tester,
  ) async {
    final source = FakeMessageSource()..failRead = true;
    await pump(tester, source);
    expect(
      find.textContaining('Couldn’t load message settings'),
      findsOneWidget,
    );
    expect(find.byType(SwitchListTile), findsNothing);
    source.failRead = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    for (final institution in MessageInstitution.values) {
      expect(tile(institution), findsOneWidget);
    }
  });

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('sender settings fit dark=$dark text=$scale', (tester) async {
        TungaColors.use(dark ? steelBlueDarkPalette : steelBlueLightPalette);
        addTearDown(() => TungaColors.use(lightPalette));
        final source = FakeMessageSource();
        await pump(tester, source, scale: scale);
        for (final institution in MessageInstitution.values) {
          await tester.scrollUntilVisible(tile(institution), 250);
          expect(isOn(tester, institution), isFalse);
        }
        await tester.scrollUntilVisible(
          find.text('Enable notification access'),
          250,
        );
        expect(
          find.textContaining('Android grants access to notifications broadly'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }
  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.pumpAndSettle();
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('SMS access can be allowed from here', (tester) async {
    final source = FakeMessageSource();
    await pump(tester, source);
    await tester.scrollUntilVisible(find.text('SMS access is needed'), 200);
    expect(find.text('SMS access is needed'), findsOneWidget);

    await tapText(tester, 'Allow SMS access');

    expect(source.smsRequests, 1);
    expect(find.text('SMS access is allowed'), findsOneWidget);
    expect(find.text('Manage SMS access'), findsOneWidget);
  });

  testWidgets('once Android won\'t ask again, the phone\'s settings open', (
    tester,
  ) async {
    final source = FakeMessageSource()..smsAnswer = SmsAccess.blocked;
    await pump(tester, source);
    await tester.scrollUntilVisible(find.text('Allow SMS access'), 200);

    await tapText(tester, 'Allow SMS access');

    expect(source.appSettingsOpens, 1);
    expect(find.text('SMS access is needed'), findsOneWidget);
  });
}
