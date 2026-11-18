import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/widgets/figure_parts.dart';

void main() {
  testWidgets('values line up at the right edge, whatever the label', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        home: const Scaffold(
          body: Column(
            children: [
              FactRow('Into', 'Test account'),
              FactRow('Remind me', 'On the day'),
              FactRow('Started', '25 Nov 2026'),
            ],
          ),
        ),
      ),
    );

    final rights = [
      for (final value in ['Test account', 'On the day', '25 Nov 2026'])
        tester.getTopRight(find.text(value)).dx,
    ];
    expect(rights.toSet(), hasLength(1));
    // And they all start from the same column.
    final lefts = [
      for (final value in ['Test account', 'On the day', '25 Nov 2026'])
        tester.getTopLeft(find.text(value)).dx,
    ];
    expect(lefts.toSet(), hasLength(1));
  });
}
