import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../ledger/currency.dart';
import '../theme/ranga_theme.dart';

/// Makes Android's back button close an open menu before leaving the screen, so
/// it can't discard a form by accident.
class MenuBackGuard extends StatelessWidget {
  const MenuBackGuard({super.key, required this.menus, required this.child});

  final List<MenuController> menus;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        for (final menu in menus) {
          if (menu.isOpen) {
            menu.close();
            return;
          }
        }
        Navigator.of(context).pop();
      },
      child: child,
    );
  }
}

/// A form field for a date, up to today.
class DateField extends StatelessWidget {
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.now,
    required this.onChanged,
    this.firstDate,
    this.lastDate,
  });

  final String label;
  final DateTime value;
  final DateTime now;
  final ValueChanged<DateTime> onChanged;

  /// The range to choose from: by default, any day up to [now].
  final DateTime? firstDate;
  final DateTime? lastDate;

  Future<void> _pick(BuildContext context) async {
    final first = firstDate ?? DateTime(2000);
    final last = lastDate ?? now;
    final picked = await showDatePicker(
      context: context,
      initialDate: value.isAfter(last)
          ? last
          : value.isBefore(first)
          ? first
          : value,
      firstDate: first,
      lastDate: last,
    );
    if (picked != null) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      value: formatDate(value),
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
        onTap: () => _pick(context),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.calendar_today_outlined),
          ),
          child: Text(
            formatDate(value),
            style: Theme.of(context).textTheme.bodyLarge,
          ),
        ),
      ),
    );
  }
}

/// A form field for an amount above zero.
class AmountField extends StatelessWidget {
  const AmountField({
    super.key,
    required this.label,
    required this.controller,
    required this.currency,
    this.required = true,
    this.onChanged,
    this.helperText,
  });

  final String label;
  final TextEditingController controller;
  final String currency;
  final bool required;
  final ValueChanged<String>? onChanged;

  /// A line under the field, such as the rate two amounts make.
  final String? helperText;

  @override
  Widget build(BuildContext context) {
    return TextFormField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        prefixText: '$currency ',
        helperText: helperText,
      ),
      validator: (value) {
        final text = value?.trim() ?? '';
        if (text.isEmpty) {
          return required ? 'Enter an amount.' : null;
        }
        final amount = parseAmount(text, currency);
        if (amount == null) return 'Enter a valid amount in $currency.';
        if (required && amount == 0) {
          return 'Enter an amount above zero.';
        }
        return null;
      },
    );
  }
}

/// A date the person picked, at the current time of day, so transactions
/// recorded on one day keep their order.
DateTime occurredAtOn(DateTime day, DateTime now) => DateTime(
  day.year,
  day.month,
  day.day,
  now.hour,
  now.minute,
  now.second,
  now.millisecond,
);
