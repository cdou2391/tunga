import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/tunga_app.dart';
import 'package:tunga/onboarding/onboarding_screen.dart';
import 'package:tunga/updates/whats_new.dart';

import '../support/fake_app_lock.dart';
import '../support/test_database.dart';

class _Store implements OnboardingStore {
  _Store({required this.done});

  final bool done;

  @override
  Future<bool> isDone() async => done;

  @override
  Future<void> markDone() async {}

  @override
  Future<bool> wasRestored() async => false;

  @override
  Future<void> markRestored() async {}

  @override
  Future<OnboardingCheckpoint?> checkpoint() async => null;

  @override
  Future<void> saveCheckpoint(OnboardingCheckpoint at) async {}
}

const _notes = WhatsNew(
  id: 'test-1',
  items: [
    WhatsNewItem(
      icon: Icons.star_outline,
      title: 'A new thing',
      howTo: 'Tap the new thing to use it.',
    ),
  ],
);

void main() {
  Future<void> open(
    WidgetTester tester,
    TestDatabase database, {
    required bool setUp,
  }) async {
    await tester.pumpWidget(
      TungaApp(
        key: UniqueKey(),
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
        onboardingStore: _Store(done: setUp),
        splashMinimum: Duration.zero,
        whatsNew: _notes,
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('shows what changed once after an update, then never again', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);

    await open(tester, database, setUp: true);
    expect(find.text('New in tunga'), findsOneWidget);
    expect(find.text('A new thing'), findsOneWidget);
    expect(find.text('Tap the new thing to use it.'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('New in tunga'), findsNothing);

    // The next opening.
    await open(tester, database, setUp: true);
    expect(find.text('New in tunga'), findsNothing);
  });

  testWidgets('counts as seen once shown, even if never closed', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);

    await open(tester, database, setUp: true);
    expect(find.text('New in tunga'), findsOneWidget);
    expect(WhatsNewBook(database.db).hasSeen(_notes), isTrue);
  });

  testWidgets('someone setting up for the first time never sees it', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);

    await open(tester, database, setUp: false);
    expect(find.text('New in tunga'), findsNothing);
    expect(WhatsNewBook(database.db).hasSeen(currentWhatsNew), isTrue);
  });

  test('newer notes show even after older ones were seen', () {
    final database = TestDatabase();
    addTearDown(database.dispose);
    final book = WhatsNewBook(database.db)..markSeen(_notes);

    expect(book.hasSeen(_notes), isTrue);
    expect(book.hasSeen(const WhatsNew(id: 'test-2', items: [])), isFalse);
  });
}
