import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/splash_animation.dart';
import 'package:tunga/app/splash_gate.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/widgets/tunga_wordmark.dart';

void main() {
  Future<void> pump(
    WidgetTester tester,
    Future<void> ready, {
    bool reduceMotion = false,
  }) => tester.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: SplashGate(
          ready: ready,
          minimum: const Duration(seconds: 1),
          child: const Text('The app'),
        ),
      ),
    ),
  );

  testWidgets('stays for its minimum time, then fades away', (tester) async {
    await pump(tester, Future<void>.value());
    await tester.pump();

    expect(find.byType(SplashScreen), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 900));
    expect(find.byType(SplashScreen), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.byType(SplashScreen), findsNothing);
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('waits for the app to be ready', (tester) async {
    final ready = Completer<void>();
    await pump(tester, ready.future);

    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(SplashScreen), findsOneWidget);

    ready.complete();
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(SplashScreen), findsNothing);
  });

  testWidgets('a failure to start doesn\'t leave it showing', (tester) async {
    final ready = Completer<void>();
    await pump(tester, ready.future);
    ready.completeError(Exception('no data'));

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.byType(SplashScreen), findsNothing);
  });

  testWidgets('with reduced motion, it goes without fading', (tester) async {
    await pump(tester, Future<void>.value(), reduceMotion: true);

    await tester.pump(const Duration(seconds: 2));

    expect(find.byType(SplashScreen), findsNothing);
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('leaving early cleans up after itself', (tester) async {
    await pump(tester, Future<void>.value());

    await tester.pumpWidget(const SizedBox());

    expect(find.byType(SplashScreen), findsNothing);
  });

  group('the splash screen', () {
    Future<void> show(WidgetTester tester, {bool reduceMotion = false}) =>
        tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduceMotion),
              child: const SplashScreen(),
            ),
          ),
        );

    final dots = find.byWidgetPredicate(
      (widget) =>
          widget is Container &&
          (widget.decoration as BoxDecoration?)?.shape == BoxShape.circle,
    );

    testWidgets('plays the animation once, then holds the wordmark', (
      tester,
    ) async {
      await show(tester);
      expect(find.byType(TungaSplashAnimation), findsOneWidget);
      // Nothing written yet, and no dots while it plays.
      expect(find.byType(TungaWordmark), findsNothing);
      expect(dots, findsNothing);

      await tester.pump(const Duration(milliseconds: 900));
      expect(find.byType(TungaWordmark), findsOneWidget);
      expect(dots, findsNothing);

      await tester.pump(splashAnimationLength);
      await tester.pump();
      // At its end, the wordmark stays and the dots wait with it.
      expect(find.byType(TungaWordmark), findsOneWidget);
      expect(dots, findsNWidgets(3));
    });

    testWidgets('in the dark theme, it plays on the dark background', (
      tester,
    ) async {
      TungaColors.use(darkPalette);
      addTearDown(() => TungaColors.use(lightPalette));
      await show(tester);

      expect(find.byType(TungaSplashAnimation), findsOneWidget);
      final ground = tester.widget<ColoredBox>(
        find
            .descendant(
              of: find.byType(TungaSplashAnimation),
              matching: find.byType(ColoredBox),
            )
            .first,
      );
      expect(ground.color, darkPalette.background);
      await tester.pump(splashAnimationLength);
      await tester.pump();
      expect(find.byType(TungaWordmark), findsOneWidget);
    });

    testWidgets('with animations off, the wordmark stays still', (
      tester,
    ) async {
      await show(tester, reduceMotion: true);

      expect(find.byType(TungaSplashAnimation), findsNothing);
      expect(find.byType(TungaWordmark), findsOneWidget);
    });
  });
}
