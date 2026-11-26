import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/tunga_nav_bar.dart';
import 'package:tunga/theme/tunga_theme.dart';

void main() {
  const items = [
    TungaNavItem('Home', Icons.home_outlined),
    TungaNavItem('Pay', Icons.send_outlined, isMain: true),
    TungaNavItem('More', Icons.menu),
  ];

  Future<List<int>> pump(
    WidgetTester tester, {
    bool disableAnimations = false,
  }) async {
    final tapped = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: disableAnimations),
          child: Scaffold(
            bottomNavigationBar: TungaNavBar(
              items: items,
              selectedIndex: 0,
              onDestinationSelected: tapped.add,
            ),
          ),
        ),
      ),
    );
    return tapped;
  }

  double scaleOf(WidgetTester tester, IconData icon) => tester
      .widget<ScaleTransition>(
        find.ancestor(
          of: find.byIcon(icon),
          matching: find.byType(ScaleTransition),
        ),
      )
      .scale
      .value;

  for (final (label, icon) in [
    ('More', Icons.menu),
    ('Pay', Icons.send_outlined),
  ]) {
    testWidgets('tapping $label bounces its icon', (tester) async {
      final tapped = await pump(tester);
      expect(scaleOf(tester, icon), 1);

      await tester.tap(find.text(label));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(scaleOf(tester, icon), lessThan(1));
      await tester.pump(const Duration(milliseconds: 150));
      expect(scaleOf(tester, icon), greaterThan(1));
      // Only the tapped one moves.
      expect(scaleOf(tester, Icons.home_outlined), 1);

      await tester.pumpAndSettle();
      expect(scaleOf(tester, icon), 1);
      expect(tapped, [items.indexWhere((item) => item.label == label)]);
    });
  }

  testWidgets('stays still when animations are off', (tester) async {
    final tapped = await pump(tester, disableAnimations: true);

    await tester.tap(find.text('More'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(scaleOf(tester, Icons.menu), 1);
    expect(tapped, [2]);
  });
}
