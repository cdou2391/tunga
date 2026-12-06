import 'package:flutter/services.dart';

/// Vibrations at the moments of a payment that matter. Android vibrates them
/// at full strength, since Flutter's own haptic feedback plays only light
/// touch effects there, and they're felt even while the provider's USSD
/// prompt is over tunga. All of them follow the phone's touch vibration
/// setting: off there, tunga doesn't vibrate.
class Haptics {
  const Haptics();

  static const _channel = MethodChannel('tech.corecrest.tunga/haptics');

  /// One firm pulse as a payment starts.
  Future<void> paymentStarted() => _play('paymentStarted');

  /// One firm pulse as the scanner reads a code.
  Future<void> codeFound() => _play('codeFound');

  /// Two strong pulses the moment tunga recognises the provider's text saying
  /// a payment went through.
  Future<void> messageIdentified() => _play('messageIdentified');

  /// One long buzz the moment the provider's text says a payment failed.
  Future<void> paymentFailed() => _play('paymentFailed');

  /// A light tap for a key the keypad took.
  Future<void> keyTaken() => HapticFeedback.lightImpact();

  /// Two quick buzzes for a key the keypad couldn't take, such as a zero to
  /// start an amount, or a digit past the longest number.
  Future<void> keyRefused() => _play('keyRefused');

  Future<void> _play(String method) async {
    try {
      await _channel.invokeMethod<bool>(method);
    } on PlatformException {
      // Flutter's own feedback, which also follows the phone's setting.
      await HapticFeedback.heavyImpact();
    } on MissingPluginException {
      await HapticFeedback.heavyImpact();
    }
  }
}
