import 'package:flutter/material.dart';

import '../theme/tunga_theme.dart';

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
        color: TungaColors.iconTint,
        borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
      ),
      child: Icon(icon, color: TungaColors.primary, size: size * 0.55),
    );
  }
}

/// A small rounded label for something's status or source.
class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.icon = Icons.check_circle_outline,
    this.isWarning = false,
  });

  final String label;
  final IconData? icon;

  /// Whether this needs the person's attention.
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final color = isWarning ? TungaColors.warningText : TungaColors.primary;
    final icon = this.icon;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 10,
        vertical: TungaSpacing.fine,
      ),
      decoration: BoxDecoration(
        color: isWarning ? TungaColors.warningSurface : TungaColors.iconTint,
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 16, color: color),
            const SizedBox(width: TungaSpacing.fine),
          ],
          Flexible(
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium
                  ?.copyWith(color: color),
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
    this.logo,
  });

  final IconData icon;
  final String label;
  final String value;

  /// Shown in place of the icon, such as a provider's logo.
  final Widget? logo;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final labelText = Text(
      label,
      style: text.bodyMedium?.copyWith(color: TungaColors.secondaryText),
    );
    final valueStyle = text.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    final leading = logo ?? RowIcon(icon: icon);
    // Two columns can't hold a whole word at large text, so stack them.
    final isStacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: TungaSpacing.fine + 2),
      child: isStacked
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                leading,
                const SizedBox(height: TungaSpacing.fine),
                labelText,
                Text(value, style: valueStyle),
              ],
            )
          : Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(child: labelText),
                const SizedBox(width: TungaSpacing.base),
                Expanded(
                  child: Text(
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
