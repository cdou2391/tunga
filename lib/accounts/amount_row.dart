import 'package:flutter/material.dart';

/// Above this text scale, a row is too narrow to hold details and an amount
/// without breaking words, so the amount moves onto its own line.
const double _stackAboveTextScale = 1.5;

/// A row with details on the left and an amount on the right edge. The amount
/// can take up to half the row, then wraps rather than being cut off.
class AmountRow extends StatelessWidget {
  const AmountRow({super.key, required this.details, required this.amount});

  final Widget details;
  final Widget amount;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.textScalerOf(context).scale(1) > _stackAboveTextScale) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [details, const SizedBox(height: 8), amount],
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) => Row(
        children: [
          Expanded(child: details),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: BoxConstraints(maxWidth: constraints.maxWidth / 2),
            child: amount,
          ),
        ],
      ),
    );
  }
}
