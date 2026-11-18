import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/planned/due_dates.dart';
import 'package:ranga/planned/planned_payments_screen.dart';
import 'package:ranga/planned/subscription_marks.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/test_database.dart';

void main() {
  group('matching a plan\'s name', () {
    String? nameOf(String title) => subscriptionMarkFor(title)?.name;

    test('in any case, with other words around it', () {
      expect(nameOf('Netflix'), 'Netflix');
      expect(nameOf('netflix premium'), 'Netflix');
      expect(nameOf('Netflix (family)'), 'Netflix');
      expect(nameOf('My NETFLIX plan'), 'Netflix');
    });

    test('by another name it goes by', () {
      expect(nameOf('Amazon Prime'), 'Prime Video');
      expect(nameOf('ChatGPT Plus'), 'ChatGPT');
      expect(nameOf('OpenAI'), 'ChatGPT');
      expect(nameOf('Office 365'), 'Microsoft 365');
      expect(nameOf('Disney+'), 'Disney+');
      expect(nameOf('Claude Pro'), 'Claude');
    });

    test('the most specific name wins', () {
      expect(nameOf('YouTube Music'), 'YouTube Music');
      expect(nameOf('YouTube'), 'YouTube Premium');
      expect(nameOf('Apple Music'), 'Apple Music');
    });

    test('only whole words', () {
      expect(nameOf('Rent'), isNull);
      expect(nameOf('Primetime gym'), isNull);
      expect(nameOf('Canalside parking'), isNull);
      expect(nameOf('Apple'), isNull);
    });
  });

  group('on Planned payments', () {
    late TestDatabase database;
    late Ledger ledger;
    final now = DateTime.utc(2026, 11, 13, 10);

    setUp(() {
      database = TestDatabase();
      ledger = Ledger(database.db, now: () => now);
    });

    tearDown(() => database.dispose());

    testWidgets('a known subscription shows its initial, the rest an icon', (
      tester,
    ) async {
      // Made-up plans.
      for (final (title, amount) in [('Netflix', 11000), ('Rent', 150000)]) {
        ledger.plans.add(
          title: title,
          amountMinor: amount,
          firstDueOn: calendarDay(2026, 11, 20),
          repeat: Repeat.monthly,
        );
      }
      tester.view.physicalSize = const Size(400, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildRangaTheme(),
          home: PlannedPaymentsScreen(ledger: ledger, now: () => now),
        ),
      );
      await tester.pumpAndSettle();

      final tile = find.byType(SubscriptionTile);
      expect(tile, findsOneWidget);
      expect(tester.widget<SubscriptionTile>(tile).mark.name, 'Netflix');
      expect(
        find.descendant(of: tile, matching: find.text('N')),
        findsOneWidget,
      );
    });
  });
}
