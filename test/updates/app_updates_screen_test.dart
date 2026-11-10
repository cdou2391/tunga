import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/updates/app_updates_screen.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

import '../support/fake_updater.dart';

void main() {
  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'download and show restart instructions, dark=$dark scale=$scale',
        (tester) async {
          final updater = FakeUpdater()
            ..status = UpdateStatus.outdated
            ..updateGate = Completer<void>();
          RangaColors.use(dark ? steelBlueDarkPalette : steelBlueLightPalette);
          addTearDown(() => RangaColors.use(lightPalette));
          tester.view.physicalSize = const Size(360, 780);
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: buildRangaTheme(),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: AppUpdatesScreen(
                updater: updater,
                readVersion: () async => '0.24.9+64',
              ),
            ),
          );
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 300));
          expect(find.text('Downloading update'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.byType(FilledButton),
            180,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pump();
          expect(
            tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
            isNull,
          );
          expect(find.textContaining('Force stop'), findsNothing);
          updater.updateGate!.complete();
          await tester.pumpAndSettle();
          tester
              .state<ScrollableState>(find.byType(Scrollable).last)
              .position
              .jumpTo(0);
          await tester.pumpAndSettle();
          expect(find.text('Ready to restart'), findsOneWidget);
          expect(find.text('Installed version 0.24.9+64'), findsOneWidget);
          expect(find.text('Patch 1 installed'), findsOneWidget);
          await tester.scrollUntilVisible(
            find.textContaining('Force stop'),
            180,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          expect(
            find.textContaining('accounts and transactions will stay'),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.scrollUntilVisible(
            find.text('Check again'),
            180,
            scrollable: find.byType(Scrollable).last,
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Check again'));
          await tester.pumpAndSettle();
          expect(updater.downloads, 1);
        },
      );
    }
  }

  testWidgets('failed check explains retry and does not expose diagnostics', (
    tester,
  ) async {
    final updater = FakeUpdater()..checkError = Exception('private diagnostic');
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        home: AppUpdatesScreen(
          updater: updater,
          readVersion: () async => '0.24.9+64',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('connection'), findsOneWidget);
    expect(find.textContaining('private diagnostic'), findsNothing);
    updater.checkError = null;
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(find.text('No new update found'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('leaving during a check does not update a disposed screen', (
    tester,
  ) async {
    final updater = FakeUpdater()..checkGate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: AppUpdatesScreen(
          updater: updater,
          readVersion: () async => '0.24.9+64',
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Checking for updates'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    updater.checkGate!.complete();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(updater.downloads, 0);
  });
}
