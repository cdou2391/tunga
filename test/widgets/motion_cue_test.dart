import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/splash_gate.dart';
import 'package:ranga/widgets/motion.dart';

void main() {
  Widget figure() => MaterialApp(
    home: CountUp(value: 1000, format: (shown) => Text('$shown')),
  );

  testWidgets('waits while held, then plays once released', (tester) async {
    final hold = MotionHold();
    addTearDown(hold.dispose);
    await tester.pumpWidget(MotionHoldScope(hold: hold, child: figure()));
    await tester.pump(const Duration(seconds: 2));
    // Still at the start, however long it waits.
    expect(find.text('0'), findsOneWidget);

    hold.release();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('0'), findsNothing);
    expect(find.text('1000'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('1000'), findsOneWidget);
  });

  testWidgets('plays again when replayed', (tester) async {
    final replay = MotionReplay();
    addTearDown(replay.dispose);
    await tester.pumpWidget(MotionReplayScope(replay: replay, child: figure()));
    await tester.pumpAndSettle();
    expect(find.text('1000'), findsOneWidget);

    replay.replay();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('1000'), findsNothing);

    await tester.pumpAndSettle();
    expect(find.text('1000'), findsOneWidget);
  });

  testWidgets('what the splash covers plays once it goes', (tester) async {
    final ready = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => SplashGate(
          ready: ready.future,
          minimum: Duration.zero,
          child: child!,
        ),
        home: CountUp(value: 1000, format: (shown) => Text('$shown')),
      ),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('0'), findsOneWidget);

    ready.complete();
    await tester.pumpAndSettle();
    expect(find.text('1000'), findsOneWidget);
  });

  testWidgets('with animations off, it shows at once even when held', (
    tester,
  ) async {
    final hold = MotionHold();
    addTearDown(hold.dispose);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MotionHoldScope(hold: hold, child: figure()),
      ),
    );
    await tester.pump();
    expect(find.text('1000'), findsOneWidget);
  });
}
