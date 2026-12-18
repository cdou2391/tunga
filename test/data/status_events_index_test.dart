import 'package:flutter_test/flutter_test.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;

  setUp(() => database = TestDatabase());
  tearDown(() => database.dispose());

  test("a payment's status events are found by the payment", () {
    final plan = database.db
        .select(
          '''
          EXPLAIN QUERY PLAN
          SELECT ev.provider_reference FROM payment_status_events ev
          WHERE ev.intent_id = ? AND ev.provider_reference IS NOT NULL
          ORDER BY ev.rowid DESC LIMIT 1
        ''',
          ['intent'],
        )
        .map((row) => row['detail'] as String)
        .join('\n');

    expect(plan, contains('ix_status_events_intent'));
    expect(plan, isNot(contains('SCAN ev')));
  });
}
