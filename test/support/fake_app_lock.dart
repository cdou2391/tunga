import 'package:tunga/security/app_lock.dart';

class FakeDeviceAuth implements DeviceAuth {
  bool fingerprint = true;
  DeviceAuthResult result = DeviceAuthResult.passed;
  int asked = 0;

  @override
  Future<bool> hasFingerprint() async => fingerprint;

  @override
  Future<DeviceAuthResult> authenticate() async {
    asked++;
    return result;
  }
}

class FakeAppLockStore implements AppLockStore {
  FakeAppLockStore({this.enabled = false});

  bool enabled;
  Object? readError;
  Object? writeError;

  @override
  Future<bool> read() async {
    final error = readError;
    if (error != null) throw error;
    return enabled;
  }

  @override
  Future<void> write(bool enabled) async {
    final error = writeError;
    if (error != null) throw error;
    this.enabled = enabled;
  }
}

/// A lock that's off, for tests about something else.
AppLock unlockedAppLock() =>
    AppLock(auth: FakeDeviceAuth(), store: FakeAppLockStore());
