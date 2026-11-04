import 'package:flutter/material.dart';

import '../accounts/amount_row.dart';
import '../theme/ranga_theme.dart';

/// One line of history: an icon, what it was, when, and how much.
class ActivityTile extends StatelessWidget {
  const ActivityTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.isPositive,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String amount;
  final bool isPositive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: '$title, $subtitle, $amount',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: AmountRow(
            details: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: RangaColors.iconTint,
                    borderRadius: BorderRadius.circular(RangaSpacing.base + 2),
                  ),
                  child: Icon(icon, color: RangaColors.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: text.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: text.bodySmall?.copyWith(
                          color: RangaColors.secondaryText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            amount: Text(
              amount,
              textAlign: TextAlign.end,
              style: text.bodyMedium?.copyWith(
                color: isPositive ? RangaColors.positive : RangaColors.text,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
