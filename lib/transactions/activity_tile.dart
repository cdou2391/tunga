import 'package:flutter/material.dart';

import '../accounts/amount_row.dart';
import '../theme/ranga_theme.dart';
import '../widgets/detail_rows.dart';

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
    this.status,
    this.isWarning = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String amount;
  final bool isPositive;
  final VoidCallback onTap;

  /// Where this came from or how it stands, shown beside the subtitle.
  final String? status;

  /// Whether [status] needs the person's attention.
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: [title, subtitle, ?status, amount].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.all(context.sizes.tile),
          child: AmountRow(
            details: Row(
              children: [
                Container(
                  width: context.sizes.iconBox,
                  height: context.sizes.iconBox,
                  decoration: BoxDecoration(
                    color: RangaColors.iconTint,
                    borderRadius: BorderRadius.circular(
                      RangaSpacing.smallRadius,
                    ),
                  ),
                  child: Icon(icon, color: RangaColors.primary),
                ),
                SizedBox(width: context.sizes.iconGap),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: text.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Wrap(
                        spacing: RangaSpacing.base,
                        runSpacing: RangaSpacing.fine,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            subtitle,
                            style: text.bodyMedium?.copyWith(
                              color: RangaColors.secondaryText,
                            ),
                          ),
                          if (status != null)
                            StatusChip(
                              label: status!,
                              icon: null,
                              isWarning: isWarning,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
            amount: Text(
              amount,
              textAlign: TextAlign.end,
              style: text.bodyLarge?.copyWith(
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
