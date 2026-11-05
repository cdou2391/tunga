import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// An icon on a tinted square, as used beside details.
class RowIcon extends StatelessWidget {
  const RowIcon({super.key, required this.icon, this.size = 36});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: RangaColors.iconTint,
        borderRadius: BorderRadius.circular(RangaSpacing.base + 2),
      ),
      child: Icon(icon, color: RangaColors.primary, size: size * 0.55),
    );
  }
}

/// A small rounded label for something's status or source.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.icon = Icons.check_circle_outline,
  });

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: RangaSpacing.fine,
      ),
      decoration: BoxDecoration(
        color: RangaColors.iconTint,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: RangaColors.primary),
          const SizedBox(width: RangaSpacing.fine),
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: RangaColors.primary),
            ),
          ),
        ],
      ),
    );
  }
}

/// An icon, a label, and its value on the right.
class DetailRow extends StatelessWidget {
  const DetailRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.isLong = false,
  });

  final IconData icon;
  final String label;
  final String value;

  /// Keeps a long value on one line, shrinking it a little if it must.
  final bool isLong;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final labelText = Text(
      label,
      style: text.bodyMedium?.copyWith(color: RangaColors.secondaryText),
    );
    final valueStyle = text.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    // Two columns can't hold a whole word at large text, so stack them.
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final oneLineValue = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: isStacked ? Alignment.centerLeft : Alignment.centerRight,
      child: Text(value, maxLines: 1, style: valueStyle),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: RangaSpacing.fine + 2),
      child: isStacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RowIcon(icon: icon),
                const SizedBox(height: RangaSpacing.fine),
                labelText,
                if (isLong) oneLineValue else Text(value, style: valueStyle),
              ],
            )
          : Row(
              children: [
                RowIcon(icon: icon),
                const SizedBox(width: 12),
                if (isLong) labelText else Expanded(child: labelText),
                const SizedBox(width: RangaSpacing.base),
                Expanded(
                  child: isLong
                      ? oneLineValue
                      : Text(
                          value,
                          textAlign: TextAlign.end,
                          style: valueStyle,
                        ),
                ),
              ],
            ),
    );
  }
}
