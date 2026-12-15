import 'package:flutter/material.dart';

import '../insights/money_figures.dart';
import '../insights/month_bounds.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/tunga_theme.dart';

/// A category's usual spending, from the complete months before this one.
typedef SpottedSpending = ({
  String categoryId,
  String name,
  int monthlyMinor,
  int months,
});

/// Money moved into a savings account lately, more than once.
typedef SpottedSaving = ({
  String accountId,
  String accountName,
  int totalMinor,
  String currency,
  int times,
});

/// The categories spent on most, each averaged over up to [months] complete
/// months before the one [now] is in, in [currency]. Only months the records
/// cover from their first day count, so missing history is never zero.
/// Categories a budget can't hold, such as fees, are left out.
List<SpottedSpending> spotSpending(
  Ledger ledger, {
  required DateTime now,
  required String currency,
  int months = 3,
  int top = 3,
}) {
  final first = ledger.firstTransactionAt()?.toLocal();
  if (first == null) return const [];
  final budgetable = {
    for (final category in ledger.budgets.budgetableCategories())
      category.id: category.name,
  };
  final links = ledger.moneyLinks();
  final current = monthBounds(now).from;
  final totals = <String, int>{};
  var counted = 0;
  for (var back = 1; back <= months; back++) {
    final bounds = monthBounds(shiftMonths(current, -back));
    if (first.isAfter(bounds.from)) break;
    counted++;
    final report = MoneyReport.of(
      MoneyFigures.of(
        ledger.activities(from: bounds.from, until: bounds.until),
        links,
      ),
      currency,
      ledger.rates,
    );
    for (final category in report.categories ?? const <CategorySpend>[]) {
      if (!budgetable.containsKey(category.key)) continue;
      totals[category.key] =
          (totals[category.key] ?? 0) + category.amount.minor;
    }
  }
  if (counted == 0) return const [];
  final found = [
    for (final MapEntry(key: id, value: total) in totals.entries)
      if (total > 0)
        (
          categoryId: id,
          name: budgetable[id]!,
          monthlyMinor: (total / counted).round(),
          months: counted,
        ),
  ]..sort((a, b) => b.monthlyMinor.compareTo(a.monthlyMinor));
  return found.take(top).toList();
}

/// Savings accounts money was moved into at least [times] times in the last
/// [days] days, the most moved first. Transfers reversed since don't count.
List<SpottedSaving> spotSaving(
  Ledger ledger, {
  required DateTime now,
  int times = 2,
  int days = 90,
}) {
  final savings = {
    for (final account in ledger.accounts())
      if (account.type == TrackedAccountType.savings) account.id: account,
  };
  if (savings.isEmpty) return const [];
  final reversed = ledger.moneyLinks().reversed;
  final totals = <String, ({int total, int times})>{};
  for (final item in ledger.activities(
    from: now.subtract(Duration(days: days)),
    until: now,
  )) {
    if (item.type != TransactionType.transfer ||
        reversed.containsKey(item.id)) {
      continue;
    }
    for (final line in item.lines) {
      if (line.amountMinor <= 0 || !savings.containsKey(line.accountId)) {
        continue;
      }
      final so = totals[line.accountId];
      totals[line.accountId] = (
        total: (so?.total ?? 0) + line.amountMinor,
        times: (so?.times ?? 0) + 1,
      );
    }
  }
  final found = [
    for (final MapEntry(key: id, value: moved) in totals.entries)
      if (moved.times >= times)
        (
          accountId: id,
          accountName: savings[id]!.name,
          totalMinor: moved.total,
          currency: savings[id]!.currency,
          times: moved.times,
        ),
  ]..sort((a, b) => b.totalMinor.compareTo(a.totalMinor));
  return found;
}

/// One thing found in the records, and what can be done with it.
class SpottedRow {
  const SpottedRow({
    required this.title,
    required this.detail,
    required this.action,
    required this.onTap,
    this.icon,
  });

  final String title;
  final String detail;
  final String action;
  final VoidCallback onTap;
  final IconData? icon;
}

/// What tunga found in the records that a feature could help with, shown
/// on its empty screen. Nothing is set up until the person acts on a row.
class SpottedCard extends StatelessWidget {
  const SpottedCard({super.key, required this.rows});

  final List<SpottedRow> rows;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('spotted-card'),
      padding: const EdgeInsets.fromLTRB(
        TungaSpacing.screen,
        TungaSpacing.screen,
        TungaSpacing.base,
        TungaSpacing.fine,
      ),
      decoration: BoxDecoration(
        color: TungaColors.card,
        border: Border.all(color: TungaColors.border),
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Found in your records',
            style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
          ),
          for (final (index, row) in rows.indexed) ...[
            if (index > 0) Divider(color: TungaColors.border, height: 1),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: TungaSpacing.fine),
              child: Row(
                children: [
                  if (row.icon case final icon?) ...[
                    Icon(icon, size: 20, color: TungaColors.primary),
                    const SizedBox(width: TungaSpacing.base + 4),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(row.title, style: TungaText.body),
                        const SizedBox(height: 2),
                        Text(
                          row.detail,
                          style: TungaText.bodySmall.copyWith(
                            color: TungaColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(onPressed: row.onTap, child: Text(row.action)),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
