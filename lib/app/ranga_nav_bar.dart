import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// One place the bar can go.
class RangaNavItem {
  const RangaNavItem(this.label, this.icon, {this.isMain = false});

  final String label;
  final IconData icon;

  /// Whether this is the bar's compact accent pill.
  final bool isMain;
}

/// The app's bottom bar: a floating pill above a fade into the ground. The
/// main item is a filled accent pill, outlined instead while its screen is
/// open; the others show which one is open by their text.
class RangaNavBar extends StatelessWidget {
  const RangaNavBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final List<RangaNavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  @override
  Widget build(BuildContext context) {
    final ground = RangaColors.background;
    return DecoratedBox(
      // Content scrolls under the bar, fading into the ground behind it.
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [ground.withValues(alpha: 0), ground.withValues(alpha: 0.92)],
          stops: const [0, 0.45],
        ),
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: RangaSpacing.navInset),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            RangaSpacing.navInset,
            RangaSpacing.base,
            RangaSpacing.navInset,
            0,
          ),
          child: Container(
            height: RangaSpacing.navHeight,
            decoration: BoxDecoration(
              color: RangaColors.navSurface,
              borderRadius: BorderRadius.circular(RangaSpacing.navHeight / 2),
              border: Border.all(color: RangaColors.border),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(
                    alpha: RangaColors.isDark ? 0.45 : 0.08,
                  ),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            // Each item is as wide as it needs, with the same space between
            // every one and at both ends.
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final (index, item) in items.indexed)
                  Flexible(
                    flex: item.isMain ? 2 : 1,
                    child: _Item(
                      item: item,
                      isSelected: index == selectedIndex,
                      onTap: () => onDestinationSelected(index),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Item extends StatefulWidget {
  const _Item({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  final RangaNavItem item;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  State<_Item> createState() => _ItemState();
}

class _ItemState extends State<_Item> with SingleTickerProviderStateMixin {
  static const double _mainHeight = 48;

  /// A tap squashes the icon, springs it past full size, and settles it.
  late final AnimationController _bounce = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );
  late final Animation<double> _scale = TweenSequence<double>([
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1,
        end: 0.8,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 25,
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 0.8,
        end: 1.15,
      ).chain(CurveTween(curve: Curves.easeOut)),
      weight: 35,
    ),
    TweenSequenceItem(
      tween: Tween<double>(
        begin: 1.15,
        end: 1,
      ).chain(CurveTween(curve: Curves.easeInOut)),
      weight: 40,
    ),
  ]).animate(_bounce);

  RangaNavItem get item => widget.item;
  bool get isSelected => widget.isSelected;

  void onTap() {
    if (!MediaQuery.disableAnimationsOf(context)) {
      _bounce.forward(from: 0);
    }
    widget.onTap();
  }

  @override
  void dispose() {
    _bounce.dispose();
    super.dispose();
  }

  Widget _bouncing(Widget icon) => ScaleTransition(scale: _scale, child: icon);

  @override
  Widget build(BuildContext context) {
    final Widget content;
    if (item.isMain) {
      // Filled everywhere but on its own screen, where it's outlined.
      final foreground = isSelected
          ? RangaColors.text
          : RangaColors.onPrimaryFill;
      final shape = BorderRadius.circular(_mainHeight / 2);
      content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Center(
          widthFactor: 1,
          child: SizedBox(
            height: _mainHeight,
            child: Material(
              color: isSelected ? Colors.transparent : RangaColors.primaryFill,
              shape: RoundedRectangleBorder(
                borderRadius: shape,
                side: isSelected
                    ? BorderSide(color: RangaColors.primary)
                    : BorderSide.none,
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: RangaSpacing.base + 4,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _bouncing(Icon(item.icon, size: 20, color: foreground)),
                        const SizedBox(width: RangaSpacing.base),
                        Text(
                          item.label,
                          maxLines: 1,
                          style: RangaText.body.copyWith(
                            color: foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      final color = isSelected ? RangaColors.text : RangaColors.secondaryText;
      content = InkWell(
        onTap: onTap,
        customBorder: const StadiumBorder(),
        // A padded tap area, the same on every item so the gaps stay even.
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: RangaSpacing.navHeight),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6),
            child: Center(
              widthFactor: 1,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _bouncing(Icon(item.icon, size: 22, color: color)),
                    const SizedBox(height: 2),
                    Text(
                      item.label,
                      maxLines: 1,
                      style: RangaText.caption.copyWith(
                        color: color,
                        fontWeight: isSelected
                            ? FontWeight.w600
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Semantics(
      button: true,
      selected: isSelected,
      label: item.label,
      excludeSemantics: true,
      child: Material(type: MaterialType.transparency, child: content),
    );
  }
}
