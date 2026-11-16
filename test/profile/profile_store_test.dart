import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/profile/user_profile.dart';

import '../support/fake_profile_store.dart';
import '../support/test_database.dart';

const UserProfile _someone = UserProfile(
  name: 'Test Person',
  phone: '250788000111',
);

void main() {
  late TestDatabase database;
  late FakeProfileStore earlier;

  setUp(() {
    database = TestDatabase();
    earlier = FakeProfileStore();
  });

  tearDown(() => database.dispose());

  DatabaseProfileStore store() =>
      DatabaseProfileStore(database.db, earlier: earlier);

  test('nothing saved reads as none', () async {
    expect(await store().read(), isNull);
  });

  test('a saved profile is kept in the database', () async {
    await store().save(_someone);
    database.reopen();

    final read = await DatabaseProfileStore(database.db).read();

    expect(read?.name, 'Test Person');
    expect(read?.phone, '250788000111');
  });

  test('a profile kept before is moved into the database', () async {
    earlier.profile = _someone;

    expect((await store().read())?.name, 'Test Person');
    earlier.profile = null;

    expect((await store().read())?.phone, '250788000111');
  });

  test('the database wins over the earlier store', () async {
    earlier.profile = const UserProfile(name: 'Old', phone: '250788000999');
    await store().save(_someone);

    expect((await store().read())?.name, 'Test Person');
  });

  test('an earlier store that fails reads as none', () async {
    earlier.failsToRead = true;

    expect(await store().read(), isNull);
  });

  test('saving again replaces it', () async {
    await store().save(_someone);
    await store().save(const UserProfile(name: 'New', phone: '250788000222'));

    final read = await store().read();
    expect(read?.name, 'New');
    expect(read?.phone, '250788000222');
  });
}
