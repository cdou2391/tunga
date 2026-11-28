import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/insights/insights_screen.dart';
import 'package:tunga/insights/insights_tabs.dart';
import 'package:tunga/insights/month_bounds.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  final now = DateTime(2026, 11, 25, 12);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now.toUtc());
    ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 500000,
      openedAt: DateTime(2026, 6, 1),
    );
  });

  tearDown(() {
    monthStart = MonthStart.first;
    database.dispose();
  });

  Future<void> pump(WidgetTester tester, Size size, double scale) async {
    tester.view.physicalSize = size;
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
        home: InsightsScreen(
          ledger: ledger,
          privacyStore: FakePrivacyStore(),
          now: () => now,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final start in MonthStart.values) {
    for (final width in [320.0, 400.0]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets(
          'months from the ${start.label}, $width wide at ${scale}x: nothing '
          'moves between tabs',
          (tester) async {
            monthStart = start;
            await pump(tester, Size(width, 800), scale);

            final places = <Rect>[];
            final chrome = <(Rect, Rect)>[];
            for (final tab in InsightsTab.values) {
              await tester.tap(
                find.descendant(
                  of: find.byType(InsightsTabs),
                  matching: find.text(tab.label),
                ),
              );
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: tab.label);

              final tabs = tester.getRect(find.byType(InsightsTabs));
              final eye = tester.getRect(find.byTooltip('Hide amounts'));
              final title = tester.getRect(find.text('Insights').first);
              chrome.add((tabs, eye));
              expect(tabs.top, greaterThanOrEqualTo(title.bottom));
              // The eye is beside the title.
              expect(eye.center.dy, closeTo(title.center.dy, 1));
              expect(eye.right, lessThanOrEqualTo(width));
              // To spend says its cycle beside its figure instead.
              if (tab == InsightsTab.toSpend) {
                expect(find.byType(SpanPill), findsNothing);
                continue;
              }

              final selector = tab == InsightsTab.month
                  ? find
                        .ancestor(
                          of: find.byTooltip('Previous month'),
                          matching: find.byType(DecoratedBox),
                        )
                        .first
                  : find.byType(SpanPill);
              final at = tester.getRect(selector);
              places.add(at);

              // The whole width, under the tabs.
              expect(at.left, TungaSpacing.gutter);
              expect(at.right, width - TungaSpacing.gutter);
              expect(at.height, greaterThanOrEqualTo(TungaSpacing.touchTarget));
              expect(at.top, greaterThan(tabs.bottom));
            }
            expect(chrome.toSet(), hasLength(1), reason: '$chrome');
            expect(places.toSet(), hasLength(1), reason: '$places');
          },
        );
      }
    }
  }

  testWidgets('the arrows are at the ends, and the months still change', (
    tester,
  ) async {
    await pump(tester, const Size(400, 800), 1);
    expect(
      tester.getRect(find.byTooltip('Previous month')).left,
      closeTo(TungaSpacing.gutter, 4),
    );
    expect(
      tester.getRect(find.byTooltip('Next month')).right,
      closeTo(400 - TungaSpacing.gutter, 4),
    );
    expect(tester.getCenter(find.text('Nov 2026')).dx, closeTo(200, 1));
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    expect(find.text('Oct 2026'), findsOneWidget);

    await tester.tap(find.text('Trends'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(SpanPill));
    await tester.pumpAndSettle();
    expect(find.text('Last 12 months'), findsOneWidget);
    await tester.tap(find.text('Last 12 months'));
    await tester.pumpAndSettle();
    expect(find.text('Last 12 months'), findsOneWidget);
  });
}
