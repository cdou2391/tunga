import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// A form dropdown whose menu opens below its field, leaving the field visible.
/// The menu is the same width as the field, with rounded corners.
class RangaDropdownField<T> extends StatelessWidget {
  const RangaDropdownField({
    super.key,
    required this.label,
    required this.entries,
    required this.onSelected,
    this.value,
    this.validator,
    this.menuController,
  });

  /// Lets the screen close this menu, such as when Android's back button is
  /// pressed. A menu doesn't handle that itself, so the screen would close.
  final MenuController? menuController;

  final String label;
  final Map<T, String> entries;
  final ValueChanged<T?> onSelected;
  final T? value;
  final FormFieldValidator<T>? validator;

  @override
  Widget build(BuildContext context) {
    return DropdownMenuFormField<T>(
      label: Text(label),
      menuController: menuController,
      inputDecorationTheme: Theme.of(context).inputDecorationTheme,
      initialSelection: value,
      expandedInsets: EdgeInsets.zero,
      requestFocusOnTap: false,
      enableFilter: false,
      enableSearch: false,
      onSelected: onSelected,
      validator: validator,
      menuStyle: MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(RangaColors.surface),
        surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        elevation: const WidgetStatePropertyAll(3),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(vertical: RangaSpacing.base),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
          ),
        ),
      ),
      dropdownMenuEntries: [
        for (final entry in entries.entries)
          DropdownMenuEntry<T>(value: entry.key, label: entry.value),
      ],
    );
  }
}
