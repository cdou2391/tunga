import 'package:flutter/services.dart';

/// Vibrations at the moments of a payment that matter. Android vibrates them
/// at full strength, since Flutter's own haptic feedback plays only light
/// touch effects there, and they're felt even while the provider's USSD
/// prompt is over tunga.
class Haptics {
  const Haptics();

  static const _channel = MethodChannel('tech.corecrest.tunga/haptics');

  /// One firm pulse as a payment starts.
  Future<void> paymentStarted() => _play('paymentStarted');

  /// Two strong pulses the moment tunga recognises the provider's text about
  /// a payment.
  Future<void> messageIdentified() => _play('messageIdentified');

  Future<void> _play(String method) async {
    try {
      await _channel.invokeMethod<bool>(method);
    } on PlatformException {
      await HapticFeedback.heavyImpact();
    } on MissingPluginException {
      await HapticFeedback.heavyImpact();
    }
  }
}
