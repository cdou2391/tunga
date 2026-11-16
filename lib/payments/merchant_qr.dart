import 'package:flutter/services.dart';

/// Why a scan couldn't start.
enum ScanProblem {
  /// The camera was refused this time.
  cameraDenied,

  /// The camera was refused for good; only the phone's settings can allow it.
  cameraBlocked,

  /// Anything else, such as no camera.
  unavailable,
}

class ScanException implements Exception {
  const ScanException(this.problem);

  final ScanProblem problem;

  @override
  String toString() => 'ScanException: ${problem.name}';
}

/// Scans one QR code with the camera.
abstract interface class QrScanner {
  /// What the code says, or null if the person backed out.
  Future<String?> scan();
}

/// ZXing, on the phone: the picture never leaves it, and only what the code
/// says comes back.
class AndroidQrScanner implements QrScanner {
  const AndroidQrScanner();

  static const _channel = MethodChannel('tech.corecrest.ranga/scanner');

  @override
  Future<String?> scan() async {
    try {
      return await _channel.invokeMethod<String>('scan');
    } on PlatformException catch (error) {
      throw ScanException(switch (error.code) {
        'camera_denied' => ScanProblem.cameraDenied,
        'camera_blocked' => ScanProblem.cameraBlocked,
        _ => ScanProblem.unavailable,
      });
    }
  }
}

final RegExp _momoPay = RegExp(r'^(\d{1,30})@momopay$', caseSensitive: false);

/// The merchant code in a MoMo Pay QR code, which reads `<code>@momopay`, or
/// null for any other code.
String? merchantCodeFromQr(String scanned) =>
    _momoPay.firstMatch(scanned.trim())?.group(1);
