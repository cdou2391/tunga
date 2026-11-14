import 'package:flutter/services.dart';

import '../payments/account_finder.dart';

/// Phone notifications for what texts bring: accounts found and MoMo notices.
/// Android shows notices itself, even while Ranga is closed; none show while
/// Ranga is on screen.
abstract class PhoneNotices {
  Future<bool> isEnabled();
  Future<void> setEnabled(bool enabled);

  /// Tells the person about an account a text was about that Ranga doesn't
  /// track.
  Future<void> accountFound(FoundAccount found);
}

/// How a found account is named: `Bank of Kigali ••1234` or `MTN MoMo`.
String foundAccountName(FoundAccount found) => found.digits == null
    ? found.provider
    : '${found.provider} ••${found.digits}';

class AndroidPhoneNotices implements PhoneNotices {
  const AndroidPhoneNotices();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.ranga/reminders',
  );

  @override
  Future<bool> isEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('noticesEnabled') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<void> setEnabled(bool enabled) =>
      _channel.invokeMethod<void>('setNoticesEnabled', {'enabled': enabled});

  @override
  Future<void> accountFound(FoundAccount found) async {
    try {
      await _channel.invokeMethod<void>('accountFound', {
        'key': found.key,
        'name': foundAccountName(found),
      });
    } on PlatformException {
      // It still shows in Notifications.
    } on MissingPluginException {
      // Not on Android.
    }
  }
}
