import 'package:flutter/services.dart';

/// Where backups are saved and read from.
abstract interface class BackupFiles {
  /// False means the person cancelled the picker.
  Future<bool> save(String filename, Uint8List bytes);

  /// Null means the person cancelled the picker.
  Future<Uint8List?> open();
}

/// The system file picker; no storage permission is needed.
class AndroidBackupFiles implements BackupFiles {
  const AndroidBackupFiles();

  static const _channel = MethodChannel('tech.corecrest.ranga/backup');

  @override
  Future<bool> save(String filename, Uint8List bytes) async =>
      await _channel.invokeMethod<bool>('save', {
        'filename': filename,
        'bytes': bytes,
      }) ??
      false;

  @override
  Future<Uint8List?> open() => _channel.invokeMethod<Uint8List>('open');
}
