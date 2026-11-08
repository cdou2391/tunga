import '../accounts/account_labels.dart';
import '../accounts/account_period.dart';
import '../ledger/ledger_types.dart';

/// How much moved in and out across [items], for each currency.
///
/// Opening balances and adjustments set a balance rather than move money, so
/// they aren't counted. Neither is a transfer across all accounts, because it
/// only moves the person's own money. For one [accountId], a transfer really
/// does move money in or out of it.
Map<String, MoneyFlow> summarizeActivity(
  Iterable<ActivityItem> items, {
  String? accountId,
}) {
  final inMinor = <String, int>{};
  final outMinor = <String, int>{};
  for (final item in items) {
    if (item.type == TransactionType.openingBalance ||
        item.type == TransactionType.adjustment ||
        (accountId == null && item.type == TransactionType.transfer)) {
      continue;
    }
    final isCorrection =
        item.type == TransactionType.reversal ||
        item.type == TransactionType.refund;
    final byCurrency = <String, int>{};
    for (final line in item.lines) {
      if (accountId != null && line.accountId != accountId) continue;
      byCurrency[line.currency] =
          (byCurrency[line.currency] ?? 0) + line.amountMinor;
    }
    byCurrency.forEach((currency, amount) {
      // Signed fee corrections and their reversals change spending, never
      // income, whichever direction the correction moves the money.
      if (item.lines.every((line) => line.isFee)) {
        outMinor[currency] = (outMinor[currency] ?? 0) - amount;
      } else if (isCorrection) {
        if (amount > 0) {
          outMinor[currency] = (outMinor[currency] ?? 0) - amount;
        } else {
          inMinor[currency] = (inMinor[currency] ?? 0) + amount;
        }
      } else if (amount > 0) {
        inMinor[currency] = (inMinor[currency] ?? 0) + amount;
      } else {
        outMinor[currency] = (outMinor[currency] ?? 0) - amount;
      }
    });
  }
  // A correction can fall in a later period than what it corrects.
  int floor(int? value) => value == null || value < 0 ? 0 : value;
  return {
    for (final currency in {...inMinor.keys, ...outMinor.keys})
      currency: MoneyFlow(
        inMinor: floor(inMinor[currency]),
        outMinor: floor(outMinor[currency]),
      ),
  };
}

/// Which day group a date belongs to.
enum ActivityDay {
  today('Today'),
  yesterday('Yesterday'),
  earlier('Earlier');

  const ActivityDay(this.label);

  final String label;

  static ActivityDay of(DateTime occurred, DateTime now) {
    final local = occurred.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final start = DateTime(now.year, now.month, now.day);
    if (!day.isBefore(start)) return ActivityDay.today;
    return day == DateTime(now.year, now.month, now.day - 1)
        ? ActivityDay.yesterday
        : ActivityDay.earlier;
  }
}

/// When something happened, at a glance: the time today, and otherwise the date,
/// with the year only if it isn't this year.
String formatActivityWhen(DateTime occurred, DateTime now) {
  final local = occurred.toLocal();
  if (ActivityDay.of(occurred, now) == ActivityDay.today) {
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '$hour:$minute';
  }
  final date = formatDate(local);
  return local.year == now.year
      ? date.substring(0, date.lastIndexOf(' '))
      : date;
}
