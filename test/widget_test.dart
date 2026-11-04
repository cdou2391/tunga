import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/app/ranga_app.dart';
import 'package:ranga/data/database/app_database.dart';
import 'package:sqlite3/sqlite3.dart';

import 'support/test_database.dart';

void main() {
  testWidgets('opens the database, then shows accounts', (tester) async {
    final database = TestDatabase();
    addTearDown(database.dispose);

    await tester.pumpWidget(RangaApp(openDatabase: () async => database.db));
    await tester.pumpAndSettle();

    expect(find.text('Accounts'), findsOneWidget);
    expect(find.text('Add your first account'), findsOneWidget);
  });

  testWidgets('a key problem explains itself and offers no reset', (
    tester,
  ) async {
    await tester.pumpWidget(
      RangaApp(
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
        openDatabase: () =>
            Future<Database>.error(const DatabaseOpenException('newer')),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Update the app'), findsOneWidget);
  });
}
