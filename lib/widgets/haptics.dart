import 'package:flutter/services.dart';

/// Short vibrations at the moments of a payment that matter.
class Haptics {
  const Haptics();

  static const _channel = MethodChannel('tech.corecrest.tunga/haptics');

  /// A firm tap as a payment starts. tunga is in front then, so Flutter's own
  /// feedback does, and it follows the phone's touch feedback setting.
  Future<void> paymentStarted() => HapticFeedback.mediumImpact();

  /// A double pulse the moment tunga recognises the provider's text about a
  /// payment. Android vibrates it natively, so it's felt even while the
  /// provider's USSD prompt is still over tunga.
  Future<void> messageIdentified() async {
    try {
      await _channel.invokeMethod<bool>('messageIdentified');
    } on PlatformException {
      await HapticFeedback.heavyImpact();
    } on MissingPluginException {
      await HapticFeedback.heavyImpact();
    }
  }
}
