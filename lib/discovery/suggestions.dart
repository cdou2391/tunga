import 'package:flutter/material.dart';

import '../beneficiaries/beneficiary_types.dart';
import '../insights/month_bounds.dart';
import '../insights/month_start_setting.dart';
import '../insights/progress.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../planned/due_dates.dart';
import '../theme/tunga_theme.dart';
import '../widgets/hidden_amount.dart';

/// What a suggestion offers to set up.
enum SuggestionKind {
  /// Planned income for money received about the same each month.
  planIncome,

  /// A planned payment for a payment made about the same each month.
  planPayment,

  /// A beneficiary for a number paid often.
  saveRecipient,
}

/// Something tunga noticed in the records that one of its features could
/// help with.
class Suggestion {
  /// A payment made about the same each month that isn't planned yet.
  Suggestion.payment(RecurringCost cost, this.currency)
    : kind = SuggestionKind.planPayment,
      key = 'plan:${cost.payeeKey}',
      name = cost.name,
      amountMinor = cost.monthlyMinor,
      usualDay = cost.usualDay,
      phone = null,
      times = null;

  /// Money received about the same each month without planned income.
  Suggestion.income(RecurringCost cost, this.currency)
    : kind = SuggestionKind.planIncome,
      key = 'income:${cost.payeeKey}',
      name = cost.name,
      amountMinor = cost.monthlyMinor,
      usualDay = cost.usualDay,
      phone = null,
      times = null;

  /// A number sent money [times] times that isn't saved.
  Suggestion.recipient({
    required String this.phone,
    required String? name,
    required int this.times,
  }) : kind = SuggestionKind.saveRecipient,
       key = 'save:$phone',
       name = name ?? formatDestination(phone),
       amountMinor = null,
       usualDay = null,
       currency = null;

  final SuggestionKind kind;

  /// Stays the same from one look to the next, so answers stick to it.
  final String key;

  /// Who it's paid to or comes from.
  final String name;

  /// What it comes to in a month, in [currency], for a plan.
  final int? amountMinor;
  final String? currency;

  /// The day of the month it usually falls on, for a plan.
  final int? usualDay;

  /// The number to save, in its stored form, and how often it was paid.
  final String? phone;
  final int? times;
}

/// What tunga could suggest now, most important first: regular income, as it
/// can set the month to payday; then regular payments, the biggest first;
/// then numbers paid often.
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
    for (final income in spotRegularIncome(
      ledger: ledger,
      now: now,
      currency: currency,
    ))
      Suggestion.income(income, currency),
    for (final cost in progress.recurring)
      if (!cost.isPlanned && cost.payeeKey != null)
        Suggestion.payment(cost, currency),
    for (final often in ledger.beneficiaries.unsavedOftenPaid())
      Suggestion.recipient(
        phone: often.phone,
        name: often.name,
        times: often.times,
      ),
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

/// `1st`, `2nd`, `25th` and so on, for a day of the month.
String ordinalDay(int day) {
  final suffix = day >= 11 && day <= 13
      ? 'th'
      : switch (day % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$day$suffix';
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
    final s = suggestion;
    String amount() => isHidden
        ? '${s.currency} $hiddenAmount'
        : formatMoney(s.amountMinor!, s.currency!);
    final (icon, title, reason, action) = switch (s.kind) {
      SuggestionKind.planIncome => (
        Icons.savings_outlined,
        'Plan around payday',
        'You receive about ${amount()} from ${s.name} around the '
            '${ordinalDay(s.usualDay!)} each month.',
        'Plan this income',
      ),
      SuggestionKind.planPayment => (
        Icons.event_repeat_outlined,
        'Never miss a regular payment',
        'You pay ${s.name} about ${amount()} every month.',
        'Plan this payment',
      ),
      SuggestionKind.saveRecipient => (
        Icons.person_add_alt_outlined,
        'Pay ${s.name} faster next time',
        'You\'ve sent money to ${formatDestination(s.phone!)} '
            '${s.times} times lately.',
        'Save recipient',
      ),
    };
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
            child: Icon(icon, size: 22, color: TungaColors.primary),
          ),
          const SizedBox(width: TungaSpacing.base + 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const SizedBox(height: 2),
                Text(
                  title,
                  style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: TungaSpacing.fine),
                Text(
                  reason,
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
                    child: Text(action),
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

/// The next [day] of the month from [today], both Rwanda calendar days; in a
/// shorter month, its last day.
DateTime nextDayOfMonth(DateTime today, int day) {
  DateTime on(int year, int month) {
    final last = DateTime.utc(year, month + 1, 0).day;
    return calendarDay(year, month, day > last ? last : day);
  }

  final thisMonth = on(today.year, today.month);
  return thisMonth.isBefore(today)
      ? on(today.year, today.month + 1)
      : thisMonth;
}

/// Whether months could start on payday for income usually received on
/// [day]: it then comes at a month's start, not its end.
bool suitsPaydayMonth(int day) => day >= MonthStart.payday.day && day <= 28;

/// Asks whether months should start on payday, once regular income on
/// [day] has been planned. Only changes it if the person says so.
Future<void> offerPaydayMonth(
  BuildContext context,
  MonthStartSetting setting,
  int day,
) async {
  if (setting.start == MonthStart.payday || !suitsPaydayMonth(day)) return;
  final chosen = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Start your months on payday?'),
      content: Text(
        'Your income usually comes around the ${ordinalDay(day)}. Months '
        'would run from the 25th to the 24th, so it counts at the start of '
        'the month it pays for. Nothing you\'ve recorded changes, and you can '
        'switch back in Settings.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Keep the 1st'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Start on the 25th'),
        ),
      ],
    ),
  );
  if (chosen == true) await setting.set(MonthStart.payday);
}
