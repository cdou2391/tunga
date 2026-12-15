import 'package:flutter/material.dart';

import '../brands/brand_icon.dart';
import '../brands/brand_resolver.dart';
import '../brands/brands.dart';
import '../beneficiaries/beneficiary_form_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../insights/month_bounds.dart';
import '../insights/month_start_setting.dart';
import '../insights/progress.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../ledger/wallet_funding.dart';
import '../planned/due_dates.dart';
import '../planned/plan_form_screen.dart';
import '../planned/planned_types.dart';
import '../theme/tunga_theme.dart';
import '../widgets/hidden_amount.dart';

/// What a suggestion offers to set up.
enum SuggestionKind {
  /// Planned income for money received about the same each month.
  planIncome,

  /// A planned payment for a payment made about the same each month.
  planPayment,

  /// A beneficiary for a number or merchant code paid often.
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
      identifier = null,
      destinationKind = null,
      times = null;

  /// Money received about the same each month without planned income.
  Suggestion.income(RecurringCost cost, this.currency)
    : kind = SuggestionKind.planIncome,
      key = 'income:${cost.payeeKey}',
      name = cost.name,
      amountMinor = cost.monthlyMinor,
      usualDay = cost.usualDay,
      identifier = null,
      destinationKind = null,
      times = null;

  /// A number or merchant code paid [times] times that isn't saved.
  Suggestion.recipient({
    required String this.identifier,
    required String? name,
    required int this.times,
    DestinationKind this.destinationKind = DestinationKind.phone,
  }) : kind = SuggestionKind.saveRecipient,
       key = destinationKind == DestinationKind.merchantCode
           ? 'save:merchant:$identifier'
           : 'save:$identifier',
       name = name ?? formatDestination(identifier),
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

  /// The number or merchant code to save, in its stored form, which of the
  /// two it is, and how often it was paid.
  final String? identifier;
  final DestinationKind? destinationKind;
  final int? times;

  bool get isMerchant => destinationKind == DestinationKind.merchantCode;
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
        identifier: often.identifier,
        name: often.name,
        times: often.times,
        destinationKind: often.kind,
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
      SuggestionKind.saveRecipient when s.isMerchant => (
        Icons.storefront_outlined,
        'Pay ${s.name} faster next time',
        'You\'ve paid merchant code ${s.identifier} ${s.times} times lately.',
        'Save merchant',
      ),
      SuggestionKind.saveRecipient => (
        Icons.person_add_alt_outlined,
        'Pay ${s.name} faster next time',
        'You\'ve sent money to ${formatDestination(s.identifier!)} '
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
          // A regular payment to a brand tunga knows shows the brand's mark.
          if (_brand(s) case final brand?)
            BrandIcon(brand: brand)
          else
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: TungaColors.raised,
                shape: BoxShape.circle,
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

/// The suggestion about [item], if one is open: saving who it went to, or
/// planning the regular payment or income it's part of. Home's one-a-day
/// limit doesn't apply, since the person opened it themselves.
Suggestion? suggestionFor(
  Ledger ledger,
  ActivityItem item, {
  required DateTime now,
  required String currency,
}) {
  final isOut =
      item.type == TransactionType.expense ||
      item.type == TransactionType.payment;
  final isIn = item.type == TransactionType.income;
  if (!(isOut || isIn) || item.reversesTransactionId != null) return null;
  if (!ledger.discovery.isOn) return null;
  final payees = [
    if (item.counterpartyName?.trim() case final name? when name.isNotEmpty)
      'name:$name',
    if (ledger.beneficiariesBetween(
          item.occurredAt,
          item.occurredAt.add(const Duration(microseconds: 1)),
        )[item.id]
        case final saved?)
      'beneficiary:${saved.id}',
  ];
  final phone = item.counterpartyIdentifier == null
      ? null
      : normalizeRwandaPhone(item.counterpartyIdentifier!);
  final keys = {
    for (final payee in payees) isIn ? 'income:$payee' : 'plan:$payee',
    if (isOut && phone != null) 'save:$phone',
  };
  if (keys.isEmpty) return null;
  return findSuggestions(ledger, now: now, currency: currency)
      .where((s) => keys.contains(s.key) && ledger.discovery.isOpen(s.key))
      .firstOrNull;
}

/// The most important open suggestion to plan a regular payment or income,
/// for where plans are made.
Suggestion? planSuggestion(
  Ledger ledger, {
  required DateTime now,
  required String currency,
}) {
  if (!ledger.discovery.isOn) return null;
  return findSuggestions(ledger, now: now, currency: currency)
      .where(
        (s) =>
            s.kind != SuggestionKind.saveRecipient &&
            ledger.discovery.isOpen(s.key),
      )
      .firstOrNull;
}

/// Adds what [suggestion] offers straight from the records, as approved
/// during setup: a monthly plan from its next usual day, or a saved
/// recipient with their past payments linked. Settles the suggestion.
void addSuggestion(
  Ledger ledger,
  Suggestion suggestion, {
  DateTime Function() now = DateTime.now,
}) {
  final s = suggestion;
  switch (s.kind) {
    case SuggestionKind.planIncome || SuggestionKind.planPayment:
      final today = rwandaToday(now());
      const payee = 'plan:beneficiary:';
      ledger.plans.add(
        title: s.name,
        amountMinor: s.amountMinor!,
        currency: s.currency!,
        firstDueOn: s.usualDay == null
            ? today
            : nextDayOfMonth(today, s.usualDay!),
        repeat: Repeat.monthly,
        direction: s.kind == SuggestionKind.planIncome
            ? PlanDirection.income
            : PlanDirection.payment,
        beneficiaryId: s.key.startsWith(payee)
            ? s.key.substring(payee.length)
            : null,
      );
    case SuggestionKind.saveRecipient:
      final book = ledger.beneficiaries;
      final id = book.add(
        name: s.name,
        partyType: s.isMerchant ? PartyType.business : PartyType.person,
        kind: s.destinationKind!,
        provider: s.isMerchant
            ? supportedPaymentProvider
            : providerForPhone(s.identifier!) ?? supportedPaymentProvider,
        identifier: s.identifier!,
      );
      book.linkTransactions(id);
  }
  ledger.discovery.resolve(s.key);
}

/// Opens what [suggestion] offers, filled in from the records. Saving it
/// settles the suggestion and returns true; planned income then offers
/// payday months, when [monthStart] can be changed.
Future<bool> openSuggestion(
  BuildContext context,
  Ledger ledger,
  Suggestion suggestion, {
  MonthStartSetting? monthStart,
  DateTime Function() now = DateTime.now,
}) async {
  final s = suggestion;
  final Widget form = switch (s.kind) {
    SuggestionKind.planIncome || SuggestionKind.planPayment => PlanFormScreen(
      ledger: ledger,
      now: now,
      initialTitle: s.name,
      initialAmountMinor: s.amountMinor,
      initialCurrency: s.currency,
      initialDirection: s.kind == SuggestionKind.planIncome
          ? PlanDirection.income
          : PlanDirection.payment,
      initialDueOn: s.kind == SuggestionKind.planIncome
          ? nextDayOfMonth(rwandaToday(now()), s.usualDay!)
          : null,
    ),
    SuggestionKind.saveRecipient => BeneficiaryFormScreen(
      ledger: ledger,
      // Without a name from the texts, it's named by its number.
      startName: s.name == formatDestination(s.identifier!) ? null : s.name,
      startPhone: s.isMerchant ? null : s.identifier,
      startMerchantCode: s.isMerchant ? s.identifier : null,
    ),
  };
  final saved = await Navigator.of(context)
      .push<bool>(MaterialPageRoute(builder: (_) => form));
  if (saved != true) return false;
  ledger.discovery.resolve(s.key);
  if (s.kind == SuggestionKind.planIncome &&
      monthStart != null &&
      context.mounted) {
    await offerPaydayMonth(context, monthStart, s.usualDay!);
  }
  return true;
}

/// The brand a payment suggestion is for, if it has a look of its own.
Brand? _brand(Suggestion suggestion) {
  if (suggestion.kind != SuggestionKind.planPayment) return null;
  final brand = BrandResolver.forCounterparty(suggestion.name);
  return brand != null && brand.hasMark ? brand : null;
}
