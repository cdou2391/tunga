import 'package:flutter/services.dart';

abstract interface class AppRestarter {
  Future<void> restart();
}

/// Restarts the Android process, including the message listener, without
/// clearing preferences, encryption keys, or the database.
class AndroidAppRestarter implements AppRestarter {
  const AndroidAppRestarter();

  static const _channel = MethodChannel('tech.corecrest.tunga/updates');

  @override
  Future<void> restart() => _channel.invokeMethod<void>('restart');
}
