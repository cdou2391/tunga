import 'package:flutter/material.dart';

import '../accounts/amount_row.dart';
import '../theme/ranga_theme.dart';
import '../widgets/hidden_amount.dart';

/// One line of history: an icon tile, what it was, when and how it stands,
/// and how much. Flat, so lists separate rows with hairlines.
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
    this.padding = const EdgeInsets.all(12),
    this.leading,
  });

  final IconData icon;

  /// Shown instead of [icon]'s tile, such as a subscription's initial.
  final Widget? leading;
  final String title;
  final String subtitle;
  final String amount;
  final bool isPositive;
  final VoidCallback onTap;

  /// Where this came from or how it stands, shown after the date.
  final String? status;

  /// Whether [status] needs the person's attention.
  final bool isWarning;

  /// Space around the row: none at the sides in a flat list, some in a card.
  final EdgeInsetsGeometry padding;

  /// A confirmed status gets a check in green; one the person recorded gets a
  /// pen; one that needs attention gets a clock. No pill behind any of them.
  (IconData, Color) _statusLook(String status) {
    if (isWarning) return (Icons.schedule, RangaColors.warningText);
    if (status.startsWith('Confirmed')) {
      return (Icons.check, RangaColors.positive);
    }
    return (Icons.edit_outlined, RangaColors.secondaryText);
  }

  @override
  Widget build(BuildContext context) {
    final status = this.status;
    return Semantics(
      button: true,
      label: [title, subtitle, ?status, amount].join(', '),
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: AmountRow(
            details: Row(
              children: [
                leading ??
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: RangaColors.iconTint,
                        border: Border.all(color: RangaColors.border),
                        borderRadius: BorderRadius.circular(
                          RangaSpacing.smallRadius,
                        ),
                      ),
                      child: Icon(icon, size: 20, color: RangaColors.softText),
                    ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RangaText.body,
                      ),
                      const SizedBox(height: 2),
                      Wrap(
                        spacing: RangaSpacing.base,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(subtitle, style: RangaText.caption),
                          if (status != null)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _statusLook(status).$1,
                                  size: 13,
                                  color: _statusLook(status).$2,
                                ),
                                const SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                    status,
                                    style: RangaText.caption.copyWith(
                                      color: _statusLook(status).$2,
                                    ),
                                  ),
                                ),
                              ],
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
              semanticsLabel: spokenAmount(amount),
              textAlign: TextAlign.end,
              style: RangaText.figure.copyWith(
                color: isPositive ? RangaColors.positive : RangaColors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
