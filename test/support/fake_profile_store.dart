import 'package:tunga/profile/user_profile.dart';

class FakeProfileStore implements ProfileStore {
  UserProfile? profile;
  bool failsToRead = false;
  bool failsToSave = false;

  @override
  Future<UserProfile?> read() async {
    if (failsToRead) throw Exception('storage');
    return profile;
  }

  @override
  Future<void> save(UserProfile profile) async {
    if (failsToSave) throw Exception('storage');
    this.profile = profile;
  }
}
