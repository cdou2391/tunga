import '../ledger/ledger.dart';
import 'money_figures.dart';
import 'month_bounds.dart';

/// How many months Trends looks back over by default, this one included.
const int trendMonths = 6;

/// The spans Trends and Progress can show, in months.
const List<int> insightSpans = [3, 6, 9, 12];

/// One month's money in and out, in the reporting currency.
class TrendMonth {
  const TrendMonth({
    required this.month,
    required this.moneyIn,
    required this.moneyOut,
    required this.isWhole,
    required this.isCurrent,
  });

  /// The month's first day.
  final DateTime month;

  /// Received, borrowed and repaid to the person. Null when a rate is
  /// missing.
  final int? moneyIn;

  /// Spent and loan payments. Null when a rate is missing.
  final int? moneyOut;

  /// Whether the person's history covers the month from its first day to its
  /// last, so it can be averaged and compared.
  final bool isWhole;
  final bool isCurrent;
}

/// A category's spending in [Trends.comparedMonth] against its average over
/// the whole months before it.
class CategoryChange {
  const CategoryChange({
    required this.name,
    required this.amount,
    required this.usual,
  });

  final String name;
  final int amount;
  final int usual;

  int get difference => amount - usual;

  /// The change against the usual amount, in percent. Null when there was
  /// nothing usual to compare with.
  int? get percent => usual == 0 ? null : (difference * 100 / usual).round();
}

/// Who money went to over the months: a saved beneficiary, or else the name
/// exactly as recorded.
class PayeeTotal {
  const PayeeTotal({
    required this.name,
    required this.amount,
    required this.payments,
  });

  final String name;
  final int amount;
  final int payments;
}

/// The fees one account was charged over the months.
class AccountFees {
  const AccountFees({
    required this.name,
    required this.amount,
    required this.charged,
  });

  final String name;
  final int amount;

  /// How many transactions were charged.
  final int charged;
}

/// The last [trendMonths] months side by side, counted the same way as the
/// month figures.
class Trends {
  const Trends({
    required this.currency,
    required this.months,
    required this.comparedMonth,
    required this.changes,
    required this.payees,
    required this.feesByAccount,
    required this.missing,
  });

  final String currency;

  /// Oldest first, from the first month with history, ending with this one.
  final List<TrendMonth> months;

  /// The last whole month, which [changes] compare, or null when there isn't
  /// one with whole months before it.
  final DateTime? comparedMonth;

  /// The biggest changes, biggest first.
  final List<CategoryChange> changes;

  /// Biggest first.
  final List<PayeeTotal> payees;

  /// Biggest first.
  final List<AccountFees> feesByAccount;

  /// Currencies with no rate for a transaction's day. Their amounts are left
  /// out of payees and fees, and the months they're in show no totals.
  final Set<String> missing;

  /// The whole months, which averages are taken over.
  List<TrendMonth> get wholeMonths => [
    for (final month in months)
      if (month.isWhole &&
          !month.isCurrent &&
          month.moneyIn != null &&
          month.moneyOut != null)
        month,
  ];

  int? get averageIn => _average((month) => month.moneyIn!);
  int? get averageOut => _average((month) => month.moneyOut!);

  int? _average(int Function(TrendMonth month) of) {
    final whole = wholeMonths;
    if (whole.isEmpty) return null;
    return (whole.fold<int>(0, (sum, month) => sum + of(month)) / whole.length)
        .round();
  }

  int get feeTotal =>
      feesByAccount.fold<int>(0, (sum, account) => sum + account.amount);

  bool get isEmpty => months.every(
    (month) => (month.moneyIn ?? 0) == 0 && (month.moneyOut ?? 0) == 0,
  );
}

/// A category's change counts when it's at least this share of the usual
/// month's spending, so a small one doubling isn't news.
const double _changeFloor = 0.03;

/// Works out the last [months] months from [ledger], up to the one [now] is
/// in.
Trends loadTrends({
  required Ledger ledger,
  required DateTime now,
  required String currency,
  required DateTime? firstTransactionAt,
  int months = trendMonths,
}) {
  final span = months;
  final current = monthBounds(now).from;
  final first = firstTransactionAt?.toLocal();
  final firstMonth = first == null ? current : monthBounds(first).from;
  var start = shiftMonths(current, -(span - 1));
  if (start.isBefore(firstMonth)) start = firstMonth;
  final links = ledger.moneyLinks();
  final rates = ledger.rates;

  // One read for every month, split below, rather than one read a month.
  final all = ledger.activities(
    from: monthBounds(start).from,
    until: monthBounds(current).until,
  );

  final found = <TrendMonth>[];
  final categoriesByMonth = <DateTime, Map<String, int>?>{};
  final categoryNames = <String, String>{};
  for (
    var month = start;
    !month.isAfter(current);
    month = shiftMonths(month, 1)
  ) {
    final bounds = monthBounds(month);
    final report = MoneyReport.of(
      MoneyFigures.of([
        for (final item in all)
          if (!item.occurredAt.isBefore(bounds.from) &&
              item.occurredAt.isBefore(bounds.until))
            item,
      ], links),
      currency,
      rates,
    );
    int? sum(List<ReportedMoney> parts) => parts.any((p) => !p.isAvailable)
        ? null
        : parts.fold<int>(0, (total, p) => total + p.total!.minor);
    found.add(
      TrendMonth(
        month: month,
        moneyIn: sum([report.received, report.borrowed, report.repaidToYou]),
        moneyOut: sum([report.spent, report.loanPayments, report.lent]),
        isWhole: first != null && !first.isAfter(bounds.from),
        isCurrent: month == current,
      ),
    );
    final categories = report.categories;
    categoriesByMonth[month] = categories == null
        ? null
        : {
            for (final category in categories)
              if (!category.isFees) category.key: category.amount.minor,
          };
    for (final category in categories ?? const <CategorySpend>[]) {
      categoryNames[category.key] = category.name;
    }
  }

  // The last whole month, against the whole months before it.
  final whole = [
    for (final month in found)
      if (month.isWhole && !month.isCurrent) month.month,
  ];
  final compared = whole.length >= 2 ? whole.last : null;
  final changes = <CategoryChange>[];
  if (compared != null && categoriesByMonth[compared] != null) {
    final before = [
      for (final month in whole)
        if (month != compared && categoriesByMonth[month] != null)
          categoriesByMonth[month]!,
    ];
    if (before.isNotEmpty) {
      final now = categoriesByMonth[compared]!;
      final keys = {...now.keys, for (final month in before) ...month.keys};
      final usualTotal =
          before.fold<int>(
            0,
            (sum, month) => sum + month.values.fold<int>(0, (a, b) => a + b),
          ) /
          before.length;
      for (final key in keys) {
        final amount = now[key] ?? 0;
        final usual =
            (before.fold<int>(0, (sum, month) => sum + (month[key] ?? 0)) /
                    before.length)
                .round();
        final change = CategoryChange(
          name: categoryNames[key] ?? key,
          amount: amount,
          usual: usual,
        );
        final big =
            (amount > usual ? amount : usual) >= usualTotal * _changeFloor;
        final moved = usual == 0 || change.difference.abs() * 5 >= usual;
        if (big && moved && change.difference != 0) changes.add(change);
      }
      changes.sort((a, b) => b.difference.abs().compareTo(a.difference.abs()));
    }
  }

  // Payees and fees over the whole span.
  final until = monthBounds(current).until;
  final figures = MoneyFigures.of(
    ledger.activities(from: start, until: until),
    links,
  );
  final beneficiaries = ledger.beneficiariesBetween(start, until);
  final payeeAmounts = <String, int>{};
  final payeeNames = <String, String>{};
  final payeePayments = <String, Set<String>>{};
  final feeAmounts = <String, int>{};
  final feeNames = <String, String>{};
  final feeSubjects = <String, Map<String, int>>{};
  final missing = <String>{};
  for (final part in figures.parts) {
    if (part.figure != MoneyFigure.spent) continue;
    final value = partInCurrency(part, currency, rates);
    if (value == null) {
      missing.add(part.amount.currency);
      continue;
    }
    if (part.isFee) {
      final account = part.accountId;
      if (account == null) continue;
      feeAmounts[account] = (feeAmounts[account] ?? 0) + value;
      feeNames[account] = part.accountName ?? '';
      final subjects = feeSubjects[account] ??= {};
      subjects[part.feeSubject] = (subjects[part.feeSubject] ?? 0) + value;
      continue;
    }
    final saved = beneficiaries[part.transactionId];
    final name = part.counterpartyName?.trim();
    final key = saved != null
        ? 'beneficiary:${saved.id}'
        : name == null || name.isEmpty
        ? null
        : 'name:$name';
    if (key == null) continue;
    payeeAmounts[key] = (payeeAmounts[key] ?? 0) + value;
    payeeNames[key] = saved?.name ?? name!;
    (payeePayments[key] ??= {}).add(part.feeSubject);
  }
  final payees = [
    for (final MapEntry(:key, :value) in payeeAmounts.entries)
      if (value > 0)
        PayeeTotal(
          name: payeeNames[key]!,
          amount: value,
          payments: payeePayments[key]!.length,
        ),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
  final feesByAccount = [
    for (final MapEntry(:key, :value) in feeAmounts.entries)
      if (value > 0)
        AccountFees(
          name: feeNames[key]!,
          amount: value,
          charged: feeSubjects[key]!.values.where((fee) => fee > 0).length,
        ),
  ]..sort((a, b) => b.amount.compareTo(a.amount));

  return Trends(
    currency: currency,
    months: found,
    comparedMonth: changes.isEmpty && compared == null ? null : compared,
    changes: changes,
    payees: payees,
    feesByAccount: feesByAccount,
    missing: missing,
  );
}
