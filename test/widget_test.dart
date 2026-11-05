import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/ranga_app.dart';
import 'package:ranga/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/fake_app_lock.dart';
import 'support/test_database.dart';

void main() {
  testWidgets('opens the database, then shows Pay', (tester) async {
    final database = TestDatabase();
    addTearDown(database.dispose);

    await tester.pumpWidget(
      RangaApp(
        openDatabase: () async => database.db,
        appLock: unlockedAppLock(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Pay'), findsNWidgets(2));
    expect(find.text('Add an MTN MoMo wallet first'), findsOneWidget);
  });

  testWidgets('a key problem explains itself and offers no reset', (
    tester,
  ) async {
    await tester.pumpWidget(
      RangaApp(
        appLock: unlockedAppLock(),
        openDatabase: () =>
            Future<Database>.error(const DatabaseKeyException('missing key')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ranga can\'t open your data'), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('newer data asks the person to update', (tester) async {
    await tester.pumpWidget(
      RangaApp(
        appLock: unlockedAppLock(),
        openDatabase: () =>
            Future<Database>.error(const DatabaseOpenException('newer')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Update the app'), findsOneWidget);
  });
}
