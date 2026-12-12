import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/tunga_theme.dart';

/// How a setup step was left: done, or put off for later.
enum SetupOutcome { done, skipped }

/// One row of [SetupCard].
class SetupItem {
  const SetupItem({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.action,
    required this.doneSubtitle,
    this.busyLabel = 'Working…',
  });

  final IconData icon;
  final String title;
  final String subtitle;

  /// The button's label, such as "Allow".
  final String action;

  /// The button's label while the step runs, such as "Checking…".
  final String busyLabel;

  /// What the row says once done, as it leaves.
  final String doneSubtitle;
}

/// The setup steps as one card: tunga's mark, which fills in as steps are
/// done, how many are done, a dot for each step, and a row for each step
/// still to do, in order. Only the next step's button is live.
///
/// A step that's done shows Done, then its row leaves: the rows below close
/// the gap while its icon drops into its dot. A step put off leaves the same
/// way, to an outlined dot that doesn't count. With every step left, the dots
/// join into a bar with a tick, and the bar opens into [onFinish]'s button.
class SetupCard extends StatefulWidget {
  const SetupCard({
    super.key,
    required this.items,
    required this.outcomes,
    required this.seen,
    required this.onSeen,
    required this.onAction,
    required this.onFinish,
    this.busy,
  });

  final List<SetupItem> items;

  /// How each step that's been left was left, by its index in [items].
  final Map<int, SetupOutcome> outcomes;

  /// The steps already shown leaving. Others in [outcomes] leave once shown,
  /// and are then reported to [onSeen], so a card built again doesn't play a
  /// step twice.
  final Set<int> seen;
  final ValueChanged<int> onSeen;

  /// The step running in its row, if one is.
  final int? busy;
  final ValueChanged<int> onAction;
  final VoidCallback onFinish;

  @override
  State<SetupCard> createState() => _SetupCardState();
}

/// The end, once every step is left: the dots, then the bar, then the button.
enum _End { dots, bar, button }

class _SetupCardState extends State<SetupCard>
    with SingleTickerProviderStateMixin {
  /// How long Done shows before the row leaves.
  static const Duration _hold = Duration(milliseconds: 450);

  late final AnimationController _move = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _eased = CurvedAnimation(
    parent: _move,
    curve: Curves.easeInOutCubic,
  );

  final GlobalKey _stack = GlobalKey();
  late final List<GlobalKey> _icons = [
    for (final _ in widget.items) GlobalKey(),
  ];
  late final List<GlobalKey> _slots = [
    for (final _ in widget.items) GlobalKey(),
  ];

  /// The step leaving, its row closing and its icon on the way to its dot.
  int? _leaving;
  (Rect, Rect)? _flight;
  Timer? _timer;
  bool _isPlaying = false;
  _End _end = _End.dots;

  bool get _isStill => MediaQuery.disableAnimationsOf(context);

  bool get _allSeen => widget.seen.length == widget.items.length;

  @override
  void initState() {
    super.initState();
    // Setup reopened with every step left: straight to the button.
    if (widget.seen.length == widget.items.length) _end = _End.button;
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  void didUpdateWidget(SetupCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    WidgetsBinding.instance.addPostFrameCallback((_) => _next());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _move.dispose();
    super.dispose();
  }

  /// Plays the next step waiting to leave, one at a time, then the end.
  void _next() {
    if (!mounted || _isPlaying) return;
    final waiting = [
      for (final index in widget.outcomes.keys)
        if (!widget.seen.contains(index)) index,
    ]..sort();
    if (waiting.isEmpty) {
      if (_allSeen && _end == _End.dots) _playEnd();
      return;
    }
    final index = waiting.first;
    if (_isStill) {
      widget.onSeen(index);
      return;
    }
    _isPlaying = true;
    final isDone = widget.outcomes[index] == SetupOutcome.done;
    _timer = Timer(isDone ? _hold : Duration.zero, () => _leave(index));
  }

  void _leave(int index) {
    if (!mounted) return;
    // Its dot makes room first, so the icon knows where it lands.
    setState(() => _leaving = index);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final from = _rectOf(_icons[index]);
      final to = _rectOf(_slots[index]);
      setState(() => _flight = from == null || to == null ? null : (from, to));
      _move.forward(from: 0).whenComplete(() {
        if (!mounted) return;
        setState(() {
          _leaving = null;
          _flight = null;
          _isPlaying = false;
        });
        widget.onSeen(index);
      });
    });
  }

  void _playEnd() {
    if (_isStill) {
      setState(() => _end = _End.button);
      return;
    }
    _timer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      setState(() => _end = _End.bar);
      _timer = Timer(const Duration(milliseconds: 900), () {
        if (mounted) setState(() => _end = _End.button);
      });
    });
  }

  Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    final stack = _stack.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || stack == null || !box.hasSize) return null;
    return box.localToGlobal(Offset.zero, ancestor: stack) & box.size;
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    final seen = widget.seen;
    final done = [
      for (final index in seen)
        if (widget.outcomes[index] == SetupOutcome.done) index,
    ].length;
    final active = [
      for (var index = 0; index < items.length; index++)
        if (!widget.outcomes.containsKey(index)) index,
    ].firstOrNull;
    final allDone = done == items.length;
    final title = _end == _End.dots
        ? 'Set up tunga'
        : allDone
        ? 'You\'re all set'
        : 'You\'re ready to start';
    final flight = _flight;
    return Container(
      decoration: BoxDecoration(
        color: TungaColors.card,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: TungaColors.border),
      ),
      padding: const EdgeInsets.fromLTRB(16, 28, 16, 16),
      child: Stack(
        key: _stack,
        clipBehavior: Clip.none,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: _Mark(filled: done / items.length)),
              const SizedBox(height: 18),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                child: Text(
                  title,
                  key: ValueKey(title),
                  textAlign: TextAlign.center,
                  style: TungaText.screenTitle.copyWith(
                    fontSize: 24,
                    letterSpacing: -0.4,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Semantics(
                liveRegion: true,
                child: Text(
                  '$done of ${items.length} steps done',
                  textAlign: TextAlign.center,
                  style: TungaText.bodySmall.copyWith(
                    color: TungaColors.secondaryText,
                  ),
                ),
              ),
              const SizedBox(height: 18),
              LayoutBuilder(
                builder: (context, constraints) =>
                    _progress(constraints.maxWidth),
              ),
              for (var index = 0; index < items.length; index++)
                if (!seen.contains(index)) _row(index, active),
            ],
          ),
          if (flight != null)
            AnimatedBuilder(
              animation: _eased,
              builder: (context, _) {
                final t = _eased.value;
                final rect = Rect.lerp(flight.$1, flight.$2, t)!;
                final index = _leaving!;
                final isDone = widget.outcomes[index] == SetupOutcome.done;
                return Positioned.fromRect(
                  rect: rect,
                  child: IgnorePointer(
                    child: _Disc(
                      icon: items[index].icon,
                      isDone: isDone,
                      size: rect.shortestSide,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  /// A dot per step, an icon on those left, joined by a line; then the bar,
  /// then the button.
  Widget _progress(double width) {
    const disc = 28.0;
    const line = 12.0;
    final items = widget.items;
    final slotsWidth = items.length * disc + (items.length - 1) * line;
    final isButton = _end == _End.button;
    return Padding(
      padding: EdgeInsets.only(bottom: isButton ? 0 : 14),
      child: Center(
        child: AnimatedContainer(
          duration: Duration(milliseconds: _isStill ? 0 : 380),
          curve: Curves.easeOutCubic,
          width: isButton ? width : slotsWidth,
          height: isButton ? 52 : disc,
          decoration: BoxDecoration(
            color: _end == _End.dots
                ? Colors.transparent
                : TungaColors.primaryFill,
            borderRadius: BorderRadius.circular(26),
          ),
          clipBehavior: Clip.antiAlias,
          child: switch (_end) {
            _End.dots => Row(
              children: [
                for (var index = 0; index < items.length; index++) ...[
                  if (index > 0)
                    Container(
                      width: line,
                      height: 2,
                      color: _joined(index - 1) && _joined(index)
                          ? TungaColors.primaryFill
                          : Colors.transparent,
                    ),
                  SizedBox(
                    key: _slots[index],
                    width: disc,
                    height: disc,
                    child: _slot(index),
                  ),
                ],
              ],
            ),
            _End.bar => Center(
              child: Icon(
                Icons.check,
                size: 18,
                color: TungaColors.onPrimaryFill,
                semanticLabel: 'Setup finished',
              ),
            ),
            _End.button => Material(
              type: MaterialType.transparency,
              child: InkWell(
                onTap: widget.onFinish,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Open tunga',
                          style: TungaText.body.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: TungaColors.onPrimaryFill,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Icon(
                          Icons.arrow_forward,
                          size: 20,
                          color: TungaColors.onPrimaryFill,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          },
        ),
      ),
    );
  }

  /// Whether a step's icon sits in its dot.
  bool _joined(int index) => widget.seen.contains(index);

  Widget _slot(int index) {
    if (_joined(index)) {
      return _Disc(
        icon: widget.items[index].icon,
        isDone: widget.outcomes[index] == SetupOutcome.done,
        size: 28,
      );
    }
    // Waiting for the icon on its way.
    if (_leaving == index) return const SizedBox.shrink();
    return Center(
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: TungaColors.border,
          shape: BoxShape.circle,
        ),
      ),
    );
  }

  Widget _row(int index, int? active) {
    final item = widget.items[index];
    final outcome = widget.outcomes[index];
    final isDone = outcome == SetupOutcome.done;
    final isBusy = widget.busy == index;
    final isLeaving = _leaving == index;
    final row = Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 10, 10),
        decoration: BoxDecoration(
          color: TungaColors.raised,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Opacity(
              opacity: isLeaving && _flight != null ? 0 : 1,
              child: SizedBox(
                key: _icons[index],
                width: 36,
                height: 36,
                child: _Disc(icon: item.icon, isDone: isDone, size: 36),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.title,
                    style: TungaText.body.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isDone ? item.doneSubtitle : item.subtitle,
                    style: TungaText.bodySmall.copyWith(fontSize: 13),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 104),
              child: _RowButton(
                label: switch (outcome) {
                  SetupOutcome.done => 'Done',
                  SetupOutcome.skipped => 'Later',
                  null when isBusy => item.busyLabel,
                  null => item.action,
                },
                isLive: outcome == null && index == active,
                isBusy: isBusy,
                isLeft: outcome != null,
                onPressed: () => widget.onAction(index),
              ),
            ),
          ],
        ),
      ),
    );
    if (!isLeaving) return row;
    final closing = ReverseAnimation(_eased);
    return SizeTransition(
      sizeFactor: closing,
      alignment: Alignment.topCenter,
      child: FadeTransition(opacity: closing, child: row),
    );
  }
}

/// A step's icon in a circle: dark once done, outlined when put off.
class _Disc extends StatelessWidget {
  const _Disc({required this.icon, required this.isDone, required this.size});

  final IconData icon;
  final bool isDone;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: isDone ? TungaColors.primaryFill : TungaColors.card,
        shape: BoxShape.circle,
        border: isDone ? null : Border.all(color: TungaColors.border),
      ),
      child: Icon(
        icon,
        size: size * 0.5,
        color: isDone ? TungaColors.onPrimaryFill : TungaColors.softText,
      ),
    );
  }
}

class _RowButton extends StatelessWidget {
  const _RowButton({
    required this.label,
    required this.isLive,
    required this.isBusy,
    required this.isLeft,
    required this.onPressed,
  });

  final String label;

  /// The next step's button, the only one that can be pressed.
  final bool isLive;
  final bool isBusy;

  /// The step is done or put off.
  final bool isLeft;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final style = TungaText.body.copyWith(
      fontSize: 14,
      fontWeight: FontWeight.w600,
    );
    if (isLeft) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(label, style: style.copyWith(color: TungaColors.text)),
        ),
      );
    }
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: ShapeDecoration(
        color: isLive && !isBusy ? TungaColors.primaryFill : TungaColors.card,
        shape: const StadiumBorder(),
      ),
      child: Material(
        type: MaterialType.transparency,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: isLive && !isBusy ? onPressed : null,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: 72,
              minHeight: TungaSpacing.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Center(
                widthFactor: 1,
                // At large text the label shrinks rather than crowding the
                // title; the button keeps its size.
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    label,
                    style: style.copyWith(
                      color: isLive && !isBusy
                          ? TungaColors.onPrimaryFill
                          : TungaColors.tertiaryText,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// tunga's mark on its green tile, faint, filling in clockwise from the top
/// as [filled] goes from 0 to 1.
class _Mark extends StatelessWidget {
  const _Mark({required this.filled});

  final double filled;

  /// The app icon's green.
  static const Color _tile = Color(0xFF076D1C);
  static const Color _ink = Color(0xFFFAF8F3);

  @override
  Widget build(BuildContext context) {
    Widget mark(Color color) => SvgPicture.asset(
      'assets/brand/tunga-mark.svg',
      width: 46,
      colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
    );
    return ExcludeSemantics(
      child: Container(
        width: 84,
        height: 84,
        decoration: BoxDecoration(
          color: _tile,
          borderRadius: BorderRadius.circular(24),
        ),
        alignment: Alignment.center,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: filled),
          duration: Duration(
            milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 600,
          ),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) => Stack(
            alignment: Alignment.center,
            children: [
              mark(_ink.withValues(alpha: 0.22)),
              ShaderMask(
                blendMode: BlendMode.dstIn,
                shaderCallback: (bounds) => SweepGradient(
                  transform: const GradientRotation(-math.pi / 2),
                  colors: const [
                    Colors.white,
                    Colors.white,
                    Colors.transparent,
                    Colors.transparent,
                  ],
                  stops: [0, value, value, 1],
                ).createShader(bounds),
                child: mark(_ink),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
