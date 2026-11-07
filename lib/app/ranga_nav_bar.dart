import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// One place the bar can go.
class RangaNavItem {
  const RangaNavItem(this.label, this.icon, {this.isMain = false});

  final String label;
  final IconData icon;

  /// Whether this is the bar's wider, always-green button.
  final bool isMain;
}

/// The app's bottom bar. The main item is a wider pill that stands out on every
/// screen, and the others show which one is open with a soft pill of their own.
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

  static const double _height = 64;
  static const Duration _change = Duration(milliseconds: 150);

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: RangaColors.background,
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: _height,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: RangaSpacing.fine,
              vertical: RangaSpacing.fine,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, item) in items.indexed)
                  Expanded(
                    flex: item.isMain ? 2 : 1,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: _Item(
                        item: item,
                        isSelected: index == selectedIndex,
                        onTap: () => onDestinationSelected(index),
                      ),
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

class _Item extends StatelessWidget {
  const _Item({
    required this.item,
    required this.isSelected,
    required this.onTap,
  });

  final RangaNavItem item;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final Color background;
    final Color foreground;
    if (item.isMain) {
      background = isSelected
          ? RangaColors.mainActionSelected
          : RangaColors.primaryFill;
      foreground = isSelected ? RangaColors.mainActionInk : Colors.white;
    } else {
      background = isSelected
          ? RangaColors.primary.withValues(alpha: 0.14)
          : Colors.transparent;
      foreground = isSelected ? RangaColors.primary : RangaColors.secondaryText;
    }
    final style = (item.isMain ? text.titleMedium : text.labelMedium)?.copyWith(
      color: foreground,
      fontWeight: item.isMain || isSelected ? FontWeight.w700 : FontWeight.w500,
    );
    final icon = Icon(item.icon, color: foreground);
    final label = Text(item.label, maxLines: 1, style: style);
    final shape = BorderRadius.circular(RangaSpacing.cardRadius + 8);
    return Semantics(
      button: true,
      selected: isSelected,
      label: item.label,
      excludeSemantics: true,
      child: AnimatedContainer(
        duration: RangaNavBar._change,
        decoration: BoxDecoration(color: background, borderRadius: shape),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: shape,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: RangaSpacing.fine,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: item.isMain
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          icon,
                          const SizedBox(width: RangaSpacing.base),
                          label,
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [icon, label],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
