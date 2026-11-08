import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

/// Ranga's own number pad, so the phone's keyboard never opens on Pay.
class PaymentKeypad extends StatelessWidget {
  const PaymentKeypad({
    super.key,
    required this.onDigit,
    required this.onDelete,
    required this.onNext,
    this.onDecimal,
  });

  final ValueChanged<String> onDigit;

  /// Types the decimal point. Only given for a currency with decimals, such as
  /// USD; RWF has none, so its keypad has no point.
  final VoidCallback? onDecimal;
  final VoidCallback onDelete;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    Widget digit(String value) => _Key(
      keyId: value,
      label: value,
      onTap: () => onDigit(value),
      child: Text(value),
    );
    Widget row(List<Widget> keys) => Padding(
      padding: const EdgeInsets.only(bottom: RangaSpacing.base),
      child: Row(
        children: [
          for (final (index, key) in keys.indexed) ...[
            if (index > 0) const SizedBox(width: RangaSpacing.base),
            Expanded(child: key),
          ],
        ],
      ),
    );
    // The keys stay the same size at large text, so the screen still fits.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          row([digit('1'), digit('2'), digit('3')]),
          row([digit('4'), digit('5'), digit('6')]),
          row([digit('7'), digit('8'), digit('9')]),
          row([
            _Key(
              keyId: 'delete',
              label: 'Delete',
              onTap: onDelete,
              child: const Icon(Icons.backspace_outlined),
            ),
            if (onDecimal case final decimal?)
              _Key(
                keyId: 'decimal',
                label: 'Decimal point',
                onTap: decimal,
                child: const Text('.'),
              ),
            digit('0'),
            _Key(
              keyId: 'next',
              label: 'Next',
              isPrimary: true,
              onTap: onNext,
              child: const Icon(Icons.arrow_forward),
            ),
          ]),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({
    required this.keyId,
    required this.label,
    required this.onTap,
    required this.child,
    this.isPrimary = false,
  });

  final String keyId;
  final String label;
  final VoidCallback onTap;
  final Widget child;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) {
    final color = isPrimary ? Colors.white : RangaColors.text;
    return Semantics(
      button: true,
      label: label,
      excludeSemantics: true,
      child: Material(
        color: isPrimary ? RangaColors.primaryFill : RangaColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
          side: isPrimary
              ? BorderSide.none
              : BorderSide(color: RangaColors.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: ValueKey('keypad-$keyId'),
          onTap: onTap,
          child: SizedBox(
            height: 52,
            child: Center(
              child: IconTheme(
                data: IconThemeData(color: color),
                child: DefaultTextStyle.merge(
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(color: color, fontWeight: FontWeight.w700),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
