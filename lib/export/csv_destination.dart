import 'package:flutter/services.dart';

abstract interface class CsvDestination {
  /// False means the person cancelled the file picker.
  Future<bool> save(String filename, Uint8List bytes);

  /// Opens the share sheet; it does not claim the file was sent.
  Future<void> share(String filename, Uint8List bytes);
}

class AndroidCsvDestination implements CsvDestination {
  const AndroidCsvDestination();
  static const _channel = MethodChannel('tech.corecrest.tunga/export');

  @override
  Future<bool> save(String filename, Uint8List bytes) async =>
      await _channel.invokeMethod<bool>('save', {
        'filename': filename,
        'bytes': bytes,
      }) ??
      false;

  @override
  Future<void> share(String filename, Uint8List bytes) => _channel
      .invokeMethod<void>('share', {'filename': filename, 'bytes': bytes});
}
