import 'package:flutter/material.dart';

import '../ledger/currency.dart';
import '../theme/tunga_theme.dart';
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
            style: TungaText.overline,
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
                  child: Text(currency, style: TungaText.currencyPrefix),
                ),
                CountUp(
                  value: minor,
                  format: (shown) => Text(
                    formatAmount(shown, currency),
                    style: TungaText.hero,
                  ),
                ),
              ],
            ),
          ),
        ),
        if (under != null) ...[
          const SizedBox(height: TungaSpacing.base),
          Text(under, style: TungaText.bodySmall),
        ],
      ],
    );
  }
}

/// A card's fill: white on the light ground, the card colour on the dark one,
/// which is already lighter than its ground.
Color cardFill(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? TungaColors.card
    : Colors.white;

/// A white card with a border and round corners.
class FigureCard extends StatelessWidget {
  const FigureCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(TungaSpacing.screen + 4),
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: cardFill(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
        side: BorderSide(color: TungaColors.border),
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
      padding: const EdgeInsets.only(bottom: TungaSpacing.base),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: TungaSpacing.base,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: TungaText.sectionTitle),
          ),
          if (action case (final label, final onTap))
            TextButton(
              onPressed: onTap,
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(0, TungaSpacing.tapTarget),
              ),
              child: Text(label),
            ),
          if (trailing case final text?) Text(text, style: TungaText.bodySmall),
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
      padding: const EdgeInsets.only(bottom: TungaSpacing.base + 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        spacing: TungaSpacing.base,
        children: [
          Semantics(
            header: true,
            child: Text(
              title.toUpperCase(),
              semanticsLabel: title,
              style: TungaText.overline,
            ),
          ),
          if (trailing case final text?) Text(text, style: TungaText.overline),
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
      style: TungaText.body.copyWith(
        color: TungaColors.secondaryText,
        fontWeight: FontWeight.w400,
      ),
    );
    final valueStyle = TungaText.body.copyWith(fontWeight: FontWeight.w600);
    // At large text, the value goes under its label so neither breaks a word.
    if (MediaQuery.textScalerOf(context).scale(1) > 1.5) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            labelText,
            const SizedBox(height: TungaSpacing.fine),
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
          const SizedBox(width: TungaSpacing.base),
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
        color: TungaColors.raised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: TungaColors.border),
      ),
      child: Icon(icon, size: 20, color: TungaColors.softText),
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
        backgroundColor: TungaColors.primaryFill,
        foregroundColor: TungaColors.onPrimaryFill,
        fixedSize: const Size.square(TungaSpacing.tapTarget),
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
