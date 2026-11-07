import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// A form dropdown whose menu expands below its field, leaving the field
/// visible. The menu is the same width as the field, with rounded corners.
///
/// Its motion follows the phone's setting for removing animations.
class RangaDropdownField<T> extends StatefulWidget {
  const RangaDropdownField({
    super.key,
    required this.label,
    required this.entries,
    required this.onSelected,
    this.value,
    this.validator,
    this.menuController,
    this.icons,
    this.logos,
  });

  /// An optional icon per entry, shown in the menu and on the selected value.
  final Map<T, IconData>? icons;

  /// An optional image per entry, used the same way, such as a provider's logo.
  final Map<T, Widget>? logos;

  /// Lets the screen close this menu, such as when Android's back button is
  /// pressed. A menu doesn't handle that itself, so the screen would close.
  final MenuController? menuController;

  final String label;
  final Map<T, String> entries;
  final ValueChanged<T?> onSelected;
  final T? value;
  final FormFieldValidator<T>? validator;

  @override
  State<RangaDropdownField<T>> createState() => _RangaDropdownFieldState<T>();
}

class _RangaDropdownFieldState<T> extends State<RangaDropdownField<T>> {
  MenuController? _ownController;
  bool _isOpen = false;

  final _field = GlobalKey<FormFieldState<T>>();

  MenuController get _controller =>
      widget.menuController ?? (_ownController ??= MenuController());

  /// Shows a value the screen changed itself, such as when another field decides
  /// this one. It waits for the frame because a form can't change while building.
  @override
  void didUpdateWidget(RangaDropdownField<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.value == oldWidget.value) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final field = _field.currentState;
      if (field != null && field.value != widget.value) {
        field.didChange(widget.value);
      }
    });
  }

  void _toggle() {
    if (_controller.isOpen) {
      _controller.close();
    } else {
      // Dismiss the keyboard so it doesn't cover the menu.
      FocusManager.instance.primaryFocus?.unfocus();
      _controller.open();
    }
  }

  MenuStyle _menuStyle(double width) => MenuStyle(
    backgroundColor: WidgetStatePropertyAll(RangaColors.surface),
    surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
    elevation: const WidgetStatePropertyAll(0),
    // The theme's tighter density would make the menu narrower than its field.
    visualDensity: VisualDensity.standard,
    padding: const WidgetStatePropertyAll(
      EdgeInsets.symmetric(vertical: RangaSpacing.base),
    ),
    minimumSize: WidgetStatePropertyAll(Size(width, 0)),
    maximumSize: WidgetStatePropertyAll(Size(width, double.infinity)),
    shape: WidgetStatePropertyAll(
      RoundedRectangleBorder(
        side: BorderSide(color: RangaColors.border),
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return FormField<T>(
      key: _field,
      initialValue: widget.value,
      validator: widget.validator,
      builder: (field) {
        final selected = field.value == null
            ? null
            : widget.entries[field.value as T];
        final selectedIcon = field.value == null
            ? null
            : widget.icons?[field.value as T];
        final selectedLogo = field.value == null
            ? null
            : widget.logos?[field.value as T];
        return LayoutBuilder(
          builder: (context, constraints) => MenuAnchor(
            controller: _controller,
            animated: !reduceMotion,
            crossAxisUnconstrained: false,
            style: _menuStyle(constraints.maxWidth),
            onOpen: () => setState(() => _isOpen = true),
            onClose: () => setState(() => _isOpen = false),
            menuChildren: [
              for (final entry in widget.entries.entries)
                MenuItemButton(
                  style: MenuItemButton.styleFrom(
                    minimumSize: Size(
                      constraints.maxWidth,
                      RangaSpacing.buttonHeight,
                    ),
                    maximumSize: Size(constraints.maxWidth, double.infinity),
                    padding: const EdgeInsets.symmetric(
                      horizontal: RangaSpacing.inset,
                    ),
                    iconColor: RangaColors.primary,
                  ),
                  leadingIcon:
                      widget.logos?[entry.key] ??
                      (widget.icons?[entry.key] == null
                          ? null
                          : Icon(widget.icons![entry.key])),
                  onPressed: () {
                    field.didChange(entry.key);
                    widget.onSelected(entry.key);
                  },
                  child: Text(entry.value),
                ),
            ],
            builder: (context, controller, child) => Semantics(
              button: true,
              label: widget.label,
              value: selected,
              expanded: _isOpen,
              excludeSemantics: true,
              child: InkWell(
                onTap: _toggle,
                borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
                child: InputDecorator(
                  isEmpty: selected == null,
                  isFocused: _isOpen,
                  decoration: InputDecoration(
                    labelText: widget.label,
                    errorText: field.errorText,
                    prefixIcon: selectedLogo != null
                        ? Center(widthFactor: 1, child: selectedLogo)
                        : selectedIcon == null
                        ? null
                        : Icon(selectedIcon, color: RangaColors.primary),
                    prefixIconConstraints: selectedLogo == null
                        ? null
                        : const BoxConstraints(minWidth: 48, minHeight: 48),
                    suffixIcon: AnimatedRotation(
                      turns: _isOpen ? 0.5 : 0,
                      duration: reduceMotion
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                      child: const Icon(Icons.arrow_drop_down),
                    ),
                  ),
                  child: Text(
                    selected ?? '',
                    style: Theme.of(context).textTheme.bodyLarge,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
