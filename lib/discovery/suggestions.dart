import 'package:flutter/material.dart';

import '../insights/progress.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../theme/tunga_theme.dart';
import '../widgets/hidden_amount.dart';

/// Something tunga noticed in the records that one of its features could
/// help with. For now, a payment made about the same each month that isn't
/// planned yet.
class Suggestion {
  Suggestion.plan(this.cost, this.currency) : key = 'plan:${cost.payeeKey}';

  /// Stays the same from one look to the next, so answers stick to it.
  final String key;
  final RecurringCost cost;

  /// The currency [cost] is in.
  final String currency;
}

/// What tunga could suggest now, most important first: the biggest monthly
/// cost first.
List<Suggestion> findSuggestions(
  Ledger ledger, {
  required DateTime now,
  required String currency,
}) {
  final progress = loadProgress(
    ledger: ledger,
    now: now,
    currency: currency,
    firstTransactionAt: ledger.firstTransactionAt(),
    // Only the recurring costs are needed, not net worth over the months.
    months: 1,
  );
  return [
    for (final cost in progress.recurring)
      if (!cost.isPlanned && cost.payeeKey != null)
        Suggestion.plan(cost, currency),
  ];
}

/// The one suggestion Home shows, if any. See [DiscoveryBook.pick].
Suggestion? homeSuggestion(
  Ledger ledger, {
  required DateTime now,
  required String currency,
}) {
  if (!ledger.discovery.isOn) return null;
  final found = findSuggestions(ledger, now: now, currency: currency);
  final key = ledger.discovery.pick([for (final s in found) s.key]);
  return key == null ? null : found.firstWhere((s) => s.key == key);
}

/// A suggestion on Home: what it's for, why, and one way to act on it. The
/// close button offers putting it off or turning it down.
class SuggestionBanner extends StatelessWidget {
  const SuggestionBanner({
    super.key,
    required this.suggestion,
    required this.isHidden,
    required this.onAct,
    required this.onSnooze,
    required this.onDismiss,
  });

  final Suggestion suggestion;
  final bool isHidden;
  final VoidCallback onAct;
  final VoidCallback onSnooze;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final cost = suggestion.cost;
    final amount = isHidden
        ? '${suggestion.currency} $hiddenAmount'
        : formatMoney(cost.monthlyMinor, suggestion.currency);
    return Container(
      key: const ValueKey('suggestion-banner'),
      padding: const EdgeInsets.fromLTRB(
        TungaSpacing.screen,
        TungaSpacing.screen,
        TungaSpacing.fine,
        TungaSpacing.base,
      ),
      decoration: BoxDecoration(
        color: TungaColors.card,
        border: Border.all(color: TungaColors.border),
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: TungaColors.raised,
              borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
            ),
            child: Icon(
              Icons.event_repeat_outlined,
              size: 22,
              color: TungaColors.primary,
            ),
          ),
          const SizedBox(width: TungaSpacing.base + 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(
                  'Never miss a regular payment',
                  style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: TungaSpacing.fine),
                Text(
                  'You pay ${cost.name} about $amount every month.',
                  style: TungaText.bodySmall.copyWith(
                    color: TungaColors.secondaryText,
                  ),
                ),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: onAct,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      minimumSize: const Size(0, TungaSpacing.tapTarget),
                    ),
                    child: const Text('Plan this payment'),
                  ),
                ),
              ],
            ),
          ),
          PopupMenuButton<bool>(
            tooltip: 'Hide suggestion',
            icon: Icon(Icons.close, size: 20, color: TungaColors.secondaryText),
            onSelected: (forGood) => forGood ? onDismiss() : onSnooze(),
            itemBuilder: (context) => const [
              PopupMenuItem(value: false, child: Text('Remind me later')),
              PopupMenuItem(value: true, child: Text('Don\'t suggest this')),
            ],
          ),
        ],
      ),
    );
  }
}
