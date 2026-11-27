import 'package:flutter/services.dart';

/// Where tunga's privacy policy is published.
const String privacyPolicyUrl = 'https://tunga.corecrest.tech/privacy-policy/';

/// Opens one of tunga's own pages in the browser.
abstract class WebLinks {
  /// Whether the page opened.
  Future<bool> open(String url);
}

/// Android opens only pages on corecrest.tech and tunga.corecrest.tech, so
/// nothing else can be sent through this.
class AndroidWebLinks implements WebLinks {
  const AndroidWebLinks();

  static const MethodChannel _channel = MethodChannel(
    'tech.corecrest.tunga/links',
  );

  @override
  Future<bool> open(String url) async =>
      await _channel.invokeMethod<bool>('open', {'url': url}) ?? false;
}
