import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/ranga_theme.dart';
import '../widgets/ranga_wordmark.dart';

/// Shows the splash screen over [child] until [ready] has finished and at least
/// [minimum] has passed, then fades it away. [child] starts behind it, so the
/// app is already there when the splash screen goes.
class SplashGate extends StatefulWidget {
  const SplashGate({
    super.key,
    required this.ready,
    required this.child,
    this.minimum = const Duration(milliseconds: 1600),
  });

  final Future<void> ready;
  final Duration minimum;
  final Widget child;

  @override
  State<SplashGate> createState() => _SplashGateState();
}

class _SplashGateState extends State<SplashGate> {
  static const Duration _fade = Duration(milliseconds: 250);

  Timer? _minimumTimer;
  bool _isMinimumOver = false;
  bool _isReady = false;
  bool _isGone = false;

  bool get _isFinished => _isMinimumOver && _isReady;

  @override
  void initState() {
    super.initState();
    _minimumTimer = Timer(widget.minimum, () {
      setState(() => _isMinimumOver = true);
    });
    // A failure shows its own screen, which the splash screen shouldn't hide.
    widget.ready.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (mounted) setState(() => _isReady = true);
    });
  }

  @override
  void dispose() {
    _minimumTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(excluding: !_isFinished, child: widget.child),
        if (!_isGone && !(_isFinished && reduceMotion))
          IgnorePointer(
            ignoring: _isFinished,
            child: AnimatedOpacity(
              opacity: _isFinished ? 0 : 1,
              duration: _fade,
              onEnd: () => setState(() => _isGone = true),
              child: const SplashScreen(),
            ),
          ),
      ],
    );
  }
}

/// The splash animation in the light theme, played once. In the dark theme,
/// or with animations turned off, the wordmark stays still on the app's own
/// background instead, so nothing flashes bright.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (!RangaColors.isDark && !MediaQuery.disableAnimationsOf(context)) {
      return const _AnimatedSplash();
    }
    return const _StillSplash();
  }
}

/// The animation's own cream, which the native splash's background is close
/// enough to that one follows the other without a jump.
const Color _splashCream = Color(0xFFFBF7ED);

const String _splashAsset = 'assets/splash/ranga_splash.webp';

/// Plays the splash animation once at its own frame timing, then holds the
/// last frame, the wordmark, with dots under it until the app is ready.
class _AnimatedSplash extends StatefulWidget {
  const _AnimatedSplash();

  @override
  State<_AnimatedSplash> createState() => _AnimatedSplashState();
}

class _AnimatedSplashState extends State<_AnimatedSplash> {
  ui.Codec? _codec;
  ui.Image? _frame;
  Timer? _next;
  bool _isDone = false;
  bool _hasFailed = false;
  bool _isDisposed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      final data = await rootBundle.load(_splashAsset);
      final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
      if (_isDisposed) {
        codec.dispose();
        return;
      }
      _codec = codec;
      await _show(0);
    } on Object {
      if (!_isDisposed) setState(() => _hasFailed = true);
    }
  }

  Future<void> _show(int index) async {
    final codec = _codec;
    if (codec == null || _isDisposed) return;
    final frame = await codec.getNextFrame();
    if (_isDisposed) {
      frame.image.dispose();
      return;
    }
    final last = index >= codec.frameCount - 1;
    setState(() {
      _frame?.dispose();
      _frame = frame.image;
      _isDone = last;
    });
    if (last) return;
    _next = Timer(frame.duration, () => unawaited(_show(index + 1)));
  }

  @override
  void dispose() {
    _isDisposed = true;
    _next?.cancel();
    _frame?.dispose();
    _codec?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_hasFailed) return const _StillSplash();
    final frame = _frame;
    return ColoredBox(
      color: _splashCream,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (frame != null)
            ExcludeSemantics(
              child: RawImage(image: frame, fit: BoxFit.contain),
            ),
          if (_isDone)
            const Align(
              alignment: Alignment(0, 0.72),
              child: ExcludeSemantics(child: _LoadingDots()),
            ),
        ],
      ),
    );
  }
}

/// The wordmark in the middle, with dots along the bottom while the app starts.
class _StillSplash extends StatelessWidget {
  const _StillSplash();

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: RangaColors.background,
      child: Stack(
        children: [
          Center(child: RangaWordmark(width: 190)),
          const Align(
            alignment: Alignment(0, 0.72),
            child: ExcludeSemantics(child: _LoadingDots()),
          ),
        ],
      ),
    );
  }
}

class _LoadingDots extends StatefulWidget {
  const _LoadingDots();

  @override
  State<_LoadingDots> createState() => _LoadingDotsState();
}

class _LoadingDotsState extends State<_LoadingDots>
    with SingleTickerProviderStateMixin {
  static const int _count = 3;

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var dot = 0; dot < _count; dot++)
            Container(
              margin: const EdgeInsets.symmetric(horizontal: RangaSpacing.fine),
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: RangaColors.primary.withValues(alpha: _alpha(dot)),
              ),
            ),
        ],
      ),
    );
  }

  /// Each dot brightens in turn, and rests at a soft green otherwise.
  double _alpha(int dot) {
    if (!_controller.isAnimating) return 1;
    final distance = (_controller.value - dot / _count) % 1;
    final pulse = distance < 0.4 ? 1 - distance / 0.4 : 0.0;
    return 0.3 + 0.7 * pulse;
  }
}
