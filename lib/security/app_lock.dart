import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// What came of asking the person to prove it's them.
enum DeviceAuthResult {
  passed,
  refused,

  /// The phone has no screen lock at all, so nothing can be checked.
  notSetUp,

  /// Too many failed tries: the phone won't check again for a while.
  lockedOut,
}

/// The phone's own fingerprint and screen lock.
abstract class DeviceAuth {
  /// Whether a fingerprint is enrolled on this phone.
  Future<bool> hasFingerprint();

  Future<DeviceAuthResult> authenticate();
}

/// Falls back to the phone's PIN or pattern, so a fingerprint that stops being
/// read, or is removed, can't lock someone out of their data for good.
class LocalDeviceAuth implements DeviceAuth {
  LocalDeviceAuth({LocalAuthentication? auth})
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  @override
  Future<bool> hasFingerprint() async {
    try {
      return (await _auth.getAvailableBiometrics()).isNotEmpty;
    } on Exception {
      return false;
    }
  }

  @override
  Future<DeviceAuthResult> authenticate() async {
    try {
      if (!await _auth.isDeviceSupported()) return DeviceAuthResult.notSetUp;
      return await _auth.authenticate(localizedReason: 'Unlock tunga')
          ? DeviceAuthResult.passed
          : DeviceAuthResult.refused;
    } on LocalAuthException catch (error) {
      return switch (error.code) {
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout ||
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable =>
          DeviceAuthResult.lockedOut,
        _ => DeviceAuthResult.refused,
      };
    } on Exception {
      return DeviceAuthResult.refused;
    }
  }
}

/// Where the person's choice is kept.
abstract class AppLockStore {
  Future<bool> read();

  Future<void> write(bool enabled);
}

/// Kept in secure storage rather than the database, so it can't be changed by
/// editing a copy of the app's files.
class SecureAppLockStore implements AppLockStore {
  const SecureAppLockStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'tunga_fingerprint_lock_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> read() async => await _storage.read(key: _key) == 'on';

  @override
  Future<void> write(bool enabled) =>
      _storage.write(key: _key, value: enabled ? 'on' : 'off');
}

/// What came of turning the lock on or off.
enum AppLockChange {
  changed,
  refused,
  noFingerprint,

  /// Too many failed tries; it can be tried again in a while.
  lockedOut,
  notSaved,
}

/// Whether the app is locked, and the rules for when it locks.
class AppLock extends ChangeNotifier {
  AppLock({
    required this._auth,
    required this._store,
    this.lockAfter = const Duration(minutes: 1),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final DeviceAuth _auth;
  final AppLockStore _store;
  final DateTime Function() _now;

  /// How long the app can be left before it locks. Paying leaves the app for
  /// the provider's PIN prompt, which shouldn't lock it on the way back.
  final Duration lockAfter;

  bool _isLoaded = false;
  bool _isEnabled = false;
  bool _isLocked = false;
  bool _isAuthenticating = false;
  DateTime? _leftAt;

  bool get isLoaded => _isLoaded;
  bool get isEnabled => _isEnabled;
  bool get isLocked => _isLocked;

  /// Reads the choice and locks if it's on. If it can't be read, this locks
  /// anyway, because that's the safe mistake: the phone can still let them in.
  Future<void> load() async {
    try {
      _isEnabled = await _store.read();
    } on Exception {
      _isEnabled = true;
    }
    _isLocked = _isEnabled;
    _isLoaded = true;
    notifyListeners();
    await unlock();
  }

  /// Asks the phone. A phone with no screen lock has nothing to ask with, so
  /// it lets the person in instead of shutting them out of their data.
  Future<void> unlock() async {
    if (!_isLocked || _isAuthenticating) return;
    final result = await _authenticate();
    // Locked out stays locked, as refused does.
    if (result == DeviceAuthResult.passed ||
        result == DeviceAuthResult.notSetUp) {
      _isLocked = false;
      notifyListeners();
    }
  }

  /// Call when the app goes to the background. The phone's own prompt can send
  /// it there too, which doesn't count as leaving.
  void didLeave() {
    if (!_isAuthenticating) _leftAt ??= _now();
  }

  /// Call when the app comes back.
  Future<void> didReturn() async {
    final leftAt = _leftAt;
    _leftAt = null;
    if (_isEnabled &&
        !_isLocked &&
        leftAt != null &&
        _now().difference(leftAt) >= lockAfter) {
      _isLocked = true;
      notifyListeners();
    }
    await unlock();
  }

  /// Turns the lock on or off, after checking it's really them.
  Future<AppLockChange> setEnabled(bool enabled) async {
    if (enabled == _isEnabled || _isAuthenticating) {
      return AppLockChange.refused;
    }
    if (enabled && !await _auth.hasFingerprint()) {
      return AppLockChange.noFingerprint;
    }
    final result = await _authenticate();
    if (result == DeviceAuthResult.refused) return AppLockChange.refused;
    if (result == DeviceAuthResult.lockedOut) return AppLockChange.lockedOut;
    if (enabled && result == DeviceAuthResult.notSetUp) {
      return AppLockChange.noFingerprint;
    }
    try {
      await _store.write(enabled);
    } on Exception {
      return AppLockChange.notSaved;
    }
    _isEnabled = enabled;
    notifyListeners();
    return AppLockChange.changed;
  }

  Future<DeviceAuthResult> _authenticate() async {
    _isAuthenticating = true;
    try {
      return await _auth.authenticate();
    } finally {
      _isAuthenticating = false;
    }
  }
}
