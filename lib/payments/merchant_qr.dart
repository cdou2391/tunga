import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'qr_scan_screen.dart';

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
  /// What the code says, or null if the person backed out. With [context],
  /// it scans inside Ranga's own screen; without, in the scanner's own.
  Future<String?> scan([BuildContext? context]);
}

/// ZXing, on the phone: the picture never leaves it, and only what the code
/// says comes back.
class AndroidQrScanner implements QrScanner {
  const AndroidQrScanner({this.camera = androidQrCamera});

  /// The camera inside Ranga's scan screen.
  final QrCameraBuilder camera;

  static const _channel = MethodChannel('tech.corecrest.ranga/scanner');

  @override
  Future<String?> scan([BuildContext? context]) async {
    try {
      if (context == null) {
        return await _channel.invokeMethod<String>('scan');
      }
      // The camera is asked for first, so a refusal is answered here.
      await _channel.invokeMethod<bool>('camera');
    } on PlatformException catch (error) {
      throw ScanException(switch (error.code) {
        'camera_denied' => ScanProblem.cameraDenied,
        'camera_blocked' => ScanProblem.cameraBlocked,
        _ => ScanProblem.unavailable,
      });
    }
    if (!context.mounted) return null;
    return Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => QrScanScreen(camera: camera)),
    );
  }
}

final RegExp _momoPay = RegExp(r'^(\d{1,30})@momopay$', caseSensitive: false);

/// The merchant code in a MoMo Pay QR code, which reads `<code>@momopay`, or
/// null for any other code.
String? merchantCodeFromQr(String scanned) =>
    _momoPay.firstMatch(scanned.trim())?.group(1);
