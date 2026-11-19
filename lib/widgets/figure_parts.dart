import 'package:flutter/material.dart';

import '../ledger/currency.dart';
import '../theme/ranga_theme.dart';
import 'motion.dart';

/// A screen's main figure: an optional overline, the amount large with its
/// currency small beside it, and an optional line under it.
class HeroFigure extends StatelessWidget {
  const HeroFigure({
    super.key,
    required this.minor,
    required this.currency,
    this.overline,
    this.caption,
  });

  final int minor;
  final String currency;
  final String? overline;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final label = overline;
    final under = caption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label != null)
          Text(
            label.toUpperCase(),
            semanticsLabel: label,
            style: RangaText.overline,
          ),
        Semantics(
          label: formatMoney(minor, currency),
          excludeSemantics: true,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 6),
                  child: Text(currency, style: RangaText.currencyPrefix),
                ),
                CountUp(
                  value: minor,
                  format: (shown) => Text(
                    formatAmount(shown, currency),
                    style: RangaText.hero,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (under != null) ...[
          const SizedBox(height: RangaSpacing.base),
          Text(under, style: RangaText.bodySmall),
        ],
      ],
    );
  }
}

/// A card's fill: white on the light ground, the card colour on the dark one,
/// which is already lighter than its ground.
Color cardFill(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? RangaColors.card
    : Colors.white;

/// A white card with a border and round corners.
class FigureCard extends StatelessWidget {
  const FigureCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(RangaSpacing.screen + 4),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: cardFill(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
        side: BorderSide(color: RangaColors.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// A section's title, with a link or a figure at its end.
class SectionHeading extends StatelessWidget {
  const SectionHeading(this.title, {super.key, this.action, this.trailing});

  final String title;
  final (String, VoidCallback)? action;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: RangaSpacing.base),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: RangaSpacing.base,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: RangaText.sectionTitle),
          ),
          if (action case (final label, final onTap))
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, RangaSpacing.tapTarget),
              ),
              child: Text(label),
            ),
          if (trailing case final text?) Text(text, style: RangaText.bodySmall),
        ],
      ),
    );
  }
}

/// An uppercase label over a group, with a figure at its end.
class OverlineHeading extends StatelessWidget {
  const OverlineHeading(this.title, {super.key, this.trailing});

  final String title;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: RangaSpacing.base + 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: RangaSpacing.base,
        children: [
          Semantics(
            header: true,
            child: Text(
              title.toUpperCase(),
              semanticsLabel: title,
              style: RangaText.overline,
            ),
          ),
          if (trailing case final text?) Text(text, style: RangaText.overline),
        ],
      ),
    );
  }
}

/// A label and its value on one line.
class FactRow extends StatelessWidget {
  const FactRow(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final labelText = Text(
      label,
      style: RangaText.body.copyWith(
        color: RangaColors.secondaryText,
        fontWeight: FontWeight.w400,
      ),
    );
    final valueStyle = RangaText.body.copyWith(fontWeight: FontWeight.w600);
    // At large text, the value goes under its label so neither breaks a word.
    if (MediaQuery.textScalerOf(context).scale(1) > 1.5) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            labelText,
            const SizedBox(height: RangaSpacing.fine),
            Text(value, style: valueStyle),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        // Both halves fixed, so every value ends at the right edge whatever
        // its label's length; a loose label would push its value along.
        children: [
          Expanded(child: labelText),
          const SizedBox(width: RangaSpacing.base),
          Expanded(
            child: Text(value, textAlign: TextAlign.end, style: valueStyle),
          ),
        ],
      ),
    );
  }
}

/// A square tile with an icon, leading a row.
class IconTile extends StatelessWidget {
  const IconTile(this.icon, {super.key});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: RangaColors.raised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: RangaColors.border),
      ),
      child: Icon(icon, size: 20, color: RangaColors.softText),
    );
  }
}

/// The round add button at the end of a screen's title.
class AddButton extends StatelessWidget {
  const AddButton({super.key, required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton.filled(
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        backgroundColor: RangaColors.primaryFill,
        foregroundColor: RangaColors.onPrimaryFill,
        fixedSize: const Size.square(RangaSpacing.tapTarget),
      ),
      icon: const Icon(Icons.add),
    );
  }
}

/// How far off a due date is: `In 11 days`, `Today`, `3 days late`.
String dueIn(DateTime dueOn, DateTime today) {
  final days = dueOn.difference(today).inDays;
  return switch (days) {
    0 => 'Today',
    1 => 'Tomorrow',
    -1 => '1 day late',
    < 0 => '${-days} days late',
    _ => 'In $days days',
  };
}
