import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../widgets/haptics.dart';
import '../theme/tunga_theme.dart';

/// The camera inside the screen, and how to turn its torch on and off.
typedef QrCameraBuilder = Widget Function(
  BuildContext context,
  ValueChanged<String> onScanned,
  ValueSetter<ValueSetter<bool>> onTorch,
);

/// Scans a merchant's QR code inside tunga, with its header above and a panel
/// below, rather than a camera taking the whole screen. Closes with what the
/// code says, or nothing if the person goes back.
class QrScanScreen extends StatefulWidget {
  const QrScanScreen({super.key, this.camera = androidQrCamera});

  final QrCameraBuilder camera;

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  ValueSetter<bool>? _setTorch;
  bool _torchOn = false;
  bool _isDone = false;

  void _scanned(String text) {
    if (_isDone || !mounted) return;
    _isDone = true;
    const Haptics().codeFound();
    Navigator.of(context).pop(text);
  }

  void _toggleTorch() {
    final setTorch = _setTorch;
    if (setTorch == null) return;
    setState(() => _torchOn = !_torchOn);
    setTorch(_torchOn);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scan QR')),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.base,
            TungaSpacing.gutter,
            TungaSpacing.screen,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Colors.black),
                      widget.camera(
                        context,
                        _scanned,
                        (setTorch) => _setTorch = setTorch,
                      ),
                      // A frame to aim with, the rest dimmed.
                      const IgnorePointer(
                        child: CustomPaint(painter: _FramePainter()),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: TungaSpacing.screen),
              Text(
                "Point at the merchant's QR code",
                textAlign: TextAlign.center,
                style: TungaText.body.copyWith(
                  color: TungaColors.secondaryText,
                ),
              ),
              const SizedBox(height: TungaSpacing.screen),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: TungaSpacing.base,
                runSpacing: TungaSpacing.base,
                children: [
                  OutlinedButton.icon(
                    // The theme's buttons fill the width; these sit side by
                    // side.
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, TungaSpacing.tapTarget),
                    ),
                    onPressed: _toggleTorch,
                    icon: Icon(
                      _torchOn ? Icons.flashlight_off : Icons.flashlight_on,
                    ),
                    label: Text(_torchOn ? 'Torch off' : 'Torch'),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(
                      minimumSize: const Size(0, TungaSpacing.tapTarget),
                    ),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Enter code instead'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dims everything but a rounded square in the middle, and marks its corners.
class _FramePainter extends CustomPainter {
  const _FramePainter();

  @override
  void paint(Canvas canvas, Size size) {
    // The camera reads only inside this square: keep it in step with
    // FramedBarcodeView in QrScanner.kt.
    final side = (size.shortestSide * 0.68).clamp(0.0, 320.0);
    final frame = RRect.fromRectAndRadius(
      Rect.fromCenter(
        center: size.center(Offset.zero),
        width: side,
        height: side,
      ),
      const Radius.circular(20),
    );
    canvas.drawPath(
      Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        Path()..addRRect(frame),
      ),
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );
    final corner = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    final rect = frame.outerRect;
    final arm = side * 0.14;
    for (final (x, y, dx, dy) in [
      (rect.left, rect.top, 1.0, 1.0),
      (rect.right, rect.top, -1.0, 1.0),
      (rect.left, rect.bottom, 1.0, -1.0),
      (rect.right, rect.bottom, -1.0, -1.0),
    ]) {
      canvas.drawPath(
        Path()
          ..moveTo(x, y + dy * arm)
          ..lineTo(x, y + dy * 10)
          ..quadraticBezierTo(x, y, x + dx * 10, y)
          ..lineTo(x + dx * arm, y),
        corner,
      );
    }
  }

  @override
  bool shouldRepaint(_FramePainter old) => false;
}

/// The phone's camera, from Android, reading QR codes on the phone.
Widget androidQrCamera(
  BuildContext context,
  ValueChanged<String> onScanned,
  ValueSetter<ValueSetter<bool>> onTorch,
) {
  if (defaultTargetPlatform != TargetPlatform.android) {
    return const SizedBox.shrink();
  }
  return AndroidView(
    viewType: 'tech.corecrest.tunga/qr_camera',
    creationParamsCodec: const StandardMessageCodec(),
    onPlatformViewCreated: (id) {
      final channel = MethodChannel('tech.corecrest.tunga/qr_camera_$id');
      channel.setMethodCallHandler((call) async {
        if (call.method == 'scanned' && call.arguments is String) {
          onScanned(call.arguments as String);
        }
      });
      onTorch((on) => channel.invokeMethod<void>('torch', on));
    },
  );
}
