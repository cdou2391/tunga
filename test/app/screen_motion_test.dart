import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/widgets/figure_parts.dart';

void main() {
  Future<void> pump(WidgetTester tester, {bool reduceMotion = false}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: buildRangaTheme(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const Scaffold(
                        body: HeroFigure(minor: 250000, currency: 'RWF'),
                      ),
                    ),
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

  testWidgets('a screen slides and fades in, and its figure counts up', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));

    // On its way in: partly faded, and the figure not there yet.
    expect(tester.hasRunningAnimations, isTrue);
    final fades = tester.widgetList<FadeTransition>(
      find.ancestor(
        of: find.byType(HeroFigure),
        matching: find.byType(FadeTransition),
      ),
    );
    expect(fades.any((fade) => fade.opacity.value < 1), isTrue);
    expect(find.text('250,000'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('250,000'), findsOneWidget);
  });

  testWidgets('with animations off, a screen opens at once', (tester) async {
    await pump(tester, reduceMotion: true);
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump();

    expect(find.text('250,000'), findsOneWidget);
  });
}
