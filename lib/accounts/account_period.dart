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
      if (item.amountMinor > 0) {
        moneyIn += item.amountMinor;
      } else {
        moneyOut -= item.amountMinor;
      }
    }
    return MoneyFlow(inMinor: moneyIn, outMinor: moneyOut);
  }

  final int inMinor;
  final int outMinor;
}
