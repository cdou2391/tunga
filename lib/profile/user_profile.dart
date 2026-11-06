import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Who's using the app.
class UserProfile {
  const UserProfile({required this.name, required this.phone});

  final String name;

  /// In its stored form, such as `250788123456`.
  final String phone;
}

/// Keeps the profile.
abstract class ProfileStore {
  /// The saved profile, or null if there isn't one yet.
  Future<UserProfile?> read();

  Future<void> save(UserProfile profile);
}

class SecureProfileStore implements ProfileStore {
  const SecureProfileStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'ranga_profile_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<UserProfile?> read() async {
    final saved = await _storage.read(key: _key);
    if (saved == null) return null;
    final fields = jsonDecode(saved) as Map<String, dynamic>;
    return UserProfile(
      name: fields['name'] as String,
      phone: fields['phone'] as String,
    );
  }

  @override
  Future<void> save(UserProfile profile) => _storage.write(
    key: _key,
    value: jsonEncode({'name': profile.name, 'phone': profile.phone}),
  );
}
