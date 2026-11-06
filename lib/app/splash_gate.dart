import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/ranga_theme.dart';

/// Shows the splash screen over [child] until [ready] has finished and at least
/// [minimum] has passed, then fades it away. [child] starts behind it, so the
/// app is already there when the splash screen goes.
class SplashGate extends StatefulWidget {
  const SplashGate({
    super.key,
    required this.ready,
    required this.child,
    this.minimum = const Duration(milliseconds: 1200),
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

/// The wordmark in the middle, with dots along the bottom while the app starts.
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: RangaColors.background,
      child: Stack(
        children: [
          Center(
            child: SvgPicture.asset(
              'assets/brand/ranga-wordmark.svg',
              width: 190,
              semanticsLabel: 'Ranga',
            ),
          ),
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
