import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/splash_gate.dart';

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
}
