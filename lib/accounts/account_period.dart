import '../ledger/ledger_types.dart';

/// A period the account screen can summarize.
enum AccountPeriod {
  thisMonth('This month', 'this month'),
  lastMonth('Last month', 'last month'),
  lastThreeMonths('Last 3 months', 'last 3 months'),
  allTime('All time', 'all time');

  const AccountPeriod(this.label, this.phrase);

  final String label;

  /// How the period reads after "Money in", such as "last month".
  final String phrase;

  /// When this period starts, or null if it has no start.
  DateTime? from(DateTime now) => switch (this) {
    thisMonth => DateTime(now.year, now.month),
    lastMonth => DateTime(now.year, now.month - 1),
    lastThreeMonths => DateTime(now.year, now.month - 2),
    allTime => null,
  };

  /// When this period ends, or null if it has no end.
  DateTime? until(DateTime now) =>
      this == lastMonth ? DateTime(now.year, now.month) : null;

  /// Whether [occurred] falls in this period, in the phone's time zone.
  bool contains(DateTime occurred, DateTime now) {
    final local = occurred.toLocal();
    final monthStart = DateTime(now.year, now.month);
    return switch (this) {
      thisMonth => !local.isBefore(monthStart),
      lastMonth =>
        !local.isBefore(DateTime(now.year, now.month - 1)) &&
            local.isBefore(monthStart),
      lastThreeMonths => !local.isBefore(DateTime(now.year, now.month - 2)),
      allTime => true,
    };
  }
}

/// How much moved in and out of an account during a period.
class MoneyFlow {
  const MoneyFlow({required this.inMinor, required this.outMinor});

  /// Adds up [activity] in [period]. Opening balances and adjustments set a
  /// balance rather than move money, so they aren't counted.
  factory MoneyFlow.of(
    List<AccountActivity> activity,
    AccountPeriod period,
    DateTime now,
  ) {
    var moneyIn = 0;
    var moneyOut = 0;
    for (final item in activity) {
      if (item.type == TransactionType.openingBalance ||
          item.type == TransactionType.adjustment ||
          !period.contains(item.occurredAt, now)) {
        continue;
      }
      // A correction undoes the original movement instead of being a new one.
      if (item.type == TransactionType.reversal ||
          item.type == TransactionType.refund) {
        if (item.amountMinor > 0) {
          moneyOut -= item.amountMinor;
        } else {
          moneyIn += item.amountMinor;
        }
      } else if (item.amountMinor > 0) {
        moneyIn += item.amountMinor;
      } else {
        moneyOut -= item.amountMinor;
      }
    }
    // A correction can fall in a later period than what it corrects.
    return MoneyFlow(
      inMinor: moneyIn < 0 ? 0 : moneyIn,
      outMinor: moneyOut < 0 ? 0 : moneyOut,
    );
  }

  final int inMinor;
  final int outMinor;
}
