import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/updates/app_restart.dart';
import 'package:tunga/updates/app_updates.dart';
import 'package:tunga/updates/restart_update_button.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../support/fake_app_restarter.dart';
import '../support/fake_updater.dart';

void main() {
  testWidgets('restart confirmation fits large text on a small screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final updates = AppUpdates(FakeUpdater()..next = const Patch(number: 2));
    addTearDown(updates.dispose);
    await updates.check();
    final restarter = FakeAppRestarter();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: RestartUpdateButton(updates: updates, restarter: restarter),
        ),
      ),
    );
    await tester.tap(find.text('Restart to apply'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Restart now'));
    await tester.tap(find.text('Restart now'));
    await tester.pumpAndSettle();
    expect(restarter.restarts, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restart requires confirmation and can be cancelled', (
    tester,
  ) async {
    final updates = AppUpdates(FakeUpdater()..next = const Patch(number: 2));
    addTearDown(updates.dispose);
    await updates.check();
    final restarter = FakeAppRestarter();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RestartUpdateButton(updates: updates, restarter: restarter),
        ),
      ),
    );
    await tester.tap(find.text('Restart to apply'));
    await tester.pumpAndSettle();
    expect(restarter.restarts, 0);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(restarter.restarts, 0);
    await tester.tap(find.text('Restart to apply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restart now'));
    await tester.pumpAndSettle();
    expect(restarter.restarts, 1);
  });

  testWidgets('restart failures leave the app usable', (tester) async {
    final updates = AppUpdates(FakeUpdater()..next = const Patch(number: 2));
    addTearDown(updates.dispose);
    await updates.check();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RestartUpdateButton(
            updates: updates,
            restarter: FakeAppRestarter()..fails = true,
          ),
        ),
      ),
    );
    await tester.tap(find.text('Restart to apply'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restart now'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Couldn’t restart'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  test('Android restart uses only the dedicated platform command', () async {
    const channel = MethodChannel('tech.corecrest.tunga/updates');
    final calls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async => calls.add(call));
    addTearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null),
    );
    await const AndroidAppRestarter().restart();
    expect(calls.single.method, 'restart');
    expect(calls.single.arguments, isNull);
  });
}
