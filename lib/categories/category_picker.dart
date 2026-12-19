import 'package:flutter/material.dart';

import '../ledger/ledger_types.dart';
import '../theme/tunga_theme.dart';
import 'category_icons.dart';

/// Asks which of [categories] to use, with [currentId] marked. Returns the
/// id chosen, or null if the dialog was dismissed.
Future<String?> showCategoryPicker(
  BuildContext context, {
  required List<LedgerCategory> categories,
  String? currentId,
}) => showDialog<String>(
  context: context,
  builder: (context) =>
      CategoryPicker(categories: categories, currentId: currentId),
);

/// A dialog of category pills; tapping one closes it with that id.
class CategoryPicker extends StatelessWidget {
  const CategoryPicker({
    super.key,
    required this.categories,
    required this.currentId,
  });

  final List<LedgerCategory> categories;
  final String? currentId;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: TungaSpacing.screen,
        vertical: 24,
      ),
      child: SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Change category',
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: TungaSpacing.screen),
              Flexible(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final category in categories)
                        _CategoryPill(
                          category: category,
                          isCurrent: category.id == currentId,
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({required this.category, required this.isCurrent});

  final LedgerCategory category;
  final bool isCurrent;

  @override
  Widget build(BuildContext context) {
    final ink = isCurrent ? TungaColors.onPrimaryFill : TungaColors.text;
    return Semantics(
      selected: isCurrent,
      button: true,
      child: Material(
        color: isCurrent ? TungaColors.primaryFill : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: isCurrent ? TungaColors.primaryFill : TungaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.of(context).pop(category.id),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    categoryIcon(category.id, iconKey: category.iconKey),
                    size: 18,
                    color: isCurrent ? ink : TungaColors.primary,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      category.name,
                      style: Theme.of(context).textTheme.bodyMedium
                          ?.copyWith(color: ink, fontWeight: FontWeight.w600),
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
}
