import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/insights/insights_screen.dart';
import 'package:tunga/widgets/motion.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  final now = DateTime(2026, 11, 19, 12);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now.toUtc());
    // Made-up money.
    final bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      openingBalanceMinor: 100000,
      openedAt: DateTime(2026, 8, 1),
    );
    ledger.recordIncome(
      accountId: bank,
      amountMinor: 500000,
      idempotencyKey: 'in',
      occurredAt: DateTime(2026, 11, 2),
    );
    ledger.recordManualPayment(
      accountId: bank,
      amountMinor: 120000,
      categoryId: 'category:shopping',
      idempotencyKey: 'out',
      occurredAt: DateTime(2026, 11, 5),
    );
  });

  tearDown(() => database.dispose());

  Future<void> pump(WidgetTester tester, {bool reduceMotion = false}) async {
    tester.view.physicalSize = const Size(400, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        // The real display settings, with only animations changed.
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: InsightsScreen(
          ledger: ledger,
          privacyStore: FakePrivacyStore(),
          now: () => now,
        ),
      ),
    );
  }

  testWidgets('figures count up to exactly what they are', (tester) async {
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 120));
    // Part of the way there.
    expect(find.text('380,000'), findsNothing);
    expect(tester.hasRunningAnimations, isTrue);

    await tester.pumpAndSettle();
    expect(find.text('380,000'), findsOneWidget);
  });

  testWidgets('a section comes in after the one above it', (tester) async {
    await pump(tester);
    await tester.pump(const Duration(milliseconds: 60));
    final reveals = tester
        .widgetList<Opacity>(
          find.descendant(
            of: find.byType(Reveal),
            matching: find.byType(Opacity),
          ),
        )
        .map((opacity) => opacity.opacity)
        .toList();
    // The first is further in than the last.
    expect(reveals.first, greaterThan(reveals.last));
    await tester.pumpAndSettle();
  });

  testWidgets('with animations off, it all shows at once', (tester) async {
    await pump(tester, reduceMotion: true);
    await tester.pump();

    expect(find.text('380,000'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);

    // Tabs change straight away too.
    await tester.tap(find.text('Trends'));
    await tester.pump();
    expect(find.text('In and out'), findsOneWidget);
    expect(find.text('NET SO FAR'), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a tab change plays the new tab in', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Trends'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Side by side, the next sliding in as the last slides out.
    expect(find.text('NET SO FAR'), findsOneWidget);
    expect(find.text('In and out', skipOffstage: false), findsOneWidget);

    await tester.pumpAndSettle();
    expect(find.text('NET SO FAR'), findsNothing);
    expect(find.text('In and out'), findsOneWidget);
  });

  testWidgets('a drag shows the next tab under the finger', (tester) async {
    await pump(tester);
    await tester.pumpAndSettle();

    final gesture = await tester.startGesture(
      tester.getCenter(find.text('NET SO FAR')),
    );
    // A finger moves in steps: the first claims the drag, the next moves it.
    await gesture.moveBy(const Offset(-20, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(-130, 0));
    await tester.pump();
    // Part way: both tabs showing, and still on Month.
    expect(find.text('NET SO FAR'), findsOneWidget);
    expect(find.text('In and out', skipOffstage: false), findsOneWidget);

    // Let go before half way and it settles back.
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.text('NET SO FAR'), findsOneWidget);
    expect(find.text('In and out'), findsNothing);
  });
}
