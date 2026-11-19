import 'dart:async';

import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';
import '../widgets/motion.dart';
import '../widgets/ranga_wordmark.dart';
import 'splash_animation.dart';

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

  /// Holds the app's motion while the splash screen covers it, so what's
  /// built under it plays once it can be seen.
  final MotionHold _hold = MotionHold();

  void _releaseIfFinished() {
    if (_isFinished) _hold.release();
  }

  @override
  void initState() {
    super.initState();
    _minimumTimer = Timer(widget.minimum, () {
      setState(() => _isMinimumOver = true);
      _releaseIfFinished();
    });
    // A failure shows its own screen, which the splash screen shouldn't hide.
    widget.ready.then<void>((_) {}, onError: (Object _) {}).whenComplete(() {
      if (!mounted) return;
      setState(() => _isReady = true);
      _releaseIfFinished();
    });
  }

  @override
  void dispose() {
    _minimumTimer?.cancel();
    _hold.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: !_isFinished,
          child: MotionHoldScope(hold: _hold, child: widget.child),
        ),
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

/// Plays the splash animation once, then holds the wordmark, with dots
/// under it until the app is ready.
class _AnimatedSplash extends StatefulWidget {
  const _AnimatedSplash();

  @override
  State<_AnimatedSplash> createState() => _AnimatedSplashState();
}

class _AnimatedSplashState extends State<_AnimatedSplash> {
  bool _isDone = false;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        RangaSplashAnimation(onDone: () => setState(() => _isDone = true)),
        if (_isDone)
          const Align(
            alignment: Alignment(0, 0.72),
            child: ExcludeSemantics(child: _LoadingDots()),
          ),
      ],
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
