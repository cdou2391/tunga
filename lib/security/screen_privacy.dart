import 'package:flutter/services.dart';

/// Keeps the app's screen out of the app switcher's preview, screenshots and
/// screen recordings.
abstract class ScreenPrivacy {
  Future<void> setHidden(bool hidden);
}

/// Android's FLAG_SECURE on tunga's window.
class AndroidScreenPrivacy implements ScreenPrivacy {
  const AndroidScreenPrivacy();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.tunga/screen',
  );

  @override
  Future<void> setHidden(bool hidden) =>
      _channel.invokeMethod<void>('setHidden', {'hidden': hidden});
}
