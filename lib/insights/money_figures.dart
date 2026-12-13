import '../categories/category_keys.dart';
import '../fx/exchange_rate.dart';
import '../fx/rate_book.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart'
    show
        loanCollectedCategoryId,
        loanLentCategoryId,
        loanReceivedCategoryId,
        loanRepaymentCategoryId;
import '../ledger/ledger_types.dart';
import 'month_bounds.dart';

/// What a counted transaction is, for month figures. See docs/insights-plan.md.
enum MoneyClass {
  /// Income: Received.
  received,

  /// Money a loan paid out: Borrowed.
  borrowed,

  /// Payments, expenses and fees: Spent.
  spent,

  /// Repaying a loan, apart from its fee: Loan payments.
  loanPayment,

  /// Lending someone money, apart from its fee: Lent.
  lent,

  /// A borrower repaying money the person lent: Repaid to you.
  repaidToYou,

  /// Money moved between the person's own accounts. Only its fee counts,
  /// unless the figures are for one account.
  ownTransfer,

  /// Opening balances and adjustments set a balance rather than move money.
  notCounted,
}

/// The figures money is counted in.
enum MoneyFigure { received, borrowed, repaidToYou, spent, loanPayments, lent }

/// Where it went: the key fees count under when they aren't part of a
/// categorised payment, such as a transfer's fee or one read from a text.
const String feeLinesKey = 'fees';
const String feeLinesName = 'Other fees';

/// What [item] is, from its type and what [links] say about it. A refund or a
/// reversal is what the transaction it corrects is.
MoneyClass classify(ActivityItem item, MoneyLinks links) {
  if (item.type == TransactionType.openingBalance ||
      item.type == TransactionType.adjustment) {
    return MoneyClass.notCounted;
  }
  final original = _isCorrection(item) ? links.corrected[item.id] : null;
  final id = original?.id ?? item.id;
  final type = original?.type ?? item.type;
  if (type == TransactionType.openingBalance ||
      type == TransactionType.adjustment) {
    return MoneyClass.notCounted;
  }
  if (type == TransactionType.transfer) {
    if (links.lentTransfers.contains(id)) return MoneyClass.lent;
    return links.loanTransfers.contains(id)
        ? MoneyClass.borrowed
        : MoneyClass.ownTransfer;
  }
  if (links.lendings.contains(id) || item.categoryId == loanLentCategoryId) {
    return MoneyClass.lent;
  }
  if (links.collections.contains(id) ||
      item.categoryId == loanCollectedCategoryId) {
    return MoneyClass.repaidToYou;
  }
  if (links.loanRepayments.contains(id) ||
      item.categoryId == loanRepaymentCategoryId) {
    return MoneyClass.loanPayment;
  }
  if (links.loanPayouts.contains(id) ||
      item.categoryId == loanReceivedCategoryId) {
    return MoneyClass.borrowed;
  }
  return type == TransactionType.income
      ? MoneyClass.received
      : MoneyClass.spent;
}

bool _isCorrection(ActivityItem item) =>
    item.type == TransactionType.refund ||
    item.type == TransactionType.reversal;

/// One ledger line's share of one figure, so every figure can be traced back
/// to the transactions behind it.
class MoneyPart {
  const MoneyPart({
    required this.transactionId,
    required this.figure,
    required this.amount,
    required this.occurredAt,
    required this.isFee,
    required this.feeSubject,
    this.categoryKey,
    this.categoryName,
    this.conversion,
    this.accountId,
    this.accountName,
    this.counterpartyName,
  });

  final String transactionId;

  /// The account the line is on, such as the one a fee came out of.
  final String? accountId;
  final String? accountName;

  /// Who the transaction was with, as recorded.
  final String? counterpartyName;
  final MoneyFigure figure;

  /// Signed so that it adds to [figure]: a refund of spending is negative
  /// Spent.
  final Money amount;
  final DateTime occurredAt;

  /// A fee line. Fees are Spent, and also counted in Fees.
  final bool isFee;

  /// The transaction a fee belongs to: itself, the one a standalone fee is
  /// linked to, or the one a correction corrects.
  final String feeSubject;

  /// For Spent: the category it counts under, [feeLinesKey] for a fee.
  final String? categoryKey;
  final String? categoryName;

  /// The transaction's own conversion between currencies, if it has one.
  final Conversion? conversion;
}

/// Received, Borrowed, Spent, Loan payments, Net and Fees, per currency, for
/// whatever transactions they're given: a month, a period, or one account.
///
/// Activity and Insights both count with this, so they can't disagree.
class MoneyFigures {
  MoneyFigures._(this.parts);

  /// Counts [items]. With [accountId], only that account's lines count, and a
  /// transfer to or from it counts as money in or out of it.
  factory MoneyFigures.of(
    Iterable<ActivityItem> items,
    MoneyLinks links, {
    String? accountId,
  }) {
    final parts = <MoneyPart>[];
    for (final item in items) {
      // A reversal undoes its transaction, which then counts only for what's
      // left of it, in its own month: one undone in full never happened.
      if (item.type == TransactionType.reversal) continue;
      final reversed = links.reversed[item.id];
      if (reversed != null && reversed.kept <= 0) continue;
      final kind = classify(item, links);
      if (kind == MoneyClass.notCounted) continue;
      final isCorrection = _isCorrection(item);
      final feeSubject =
          item.type == TransactionType.fee && item.relatedTransactionId != null
          ? item.relatedTransactionId!
          : isCorrection
          ? links.corrected[item.id]?.id ?? item.id
          : item.id;
      for (final whole in item.lines) {
        if (accountId != null && whole.accountId != accountId) continue;
        final line = reversed == null
            ? whole
            : ActivityLine(
                accountId: whole.accountId,
                accountName: whole.accountName,
                amountMinor:
                    whole.amountMinor * reversed.kept ~/ reversed.total,
                currency: whole.currency,
                isFee: whole.isFee,
              );
        final MoneyFigure figure;
        final int signed;
        if (line.isFee) {
          figure = MoneyFigure.spent;
          signed = -line.amountMinor;
        } else {
          switch (kind) {
            case MoneyClass.received:
              (figure, signed) = (MoneyFigure.received, line.amountMinor);
            case MoneyClass.borrowed:
              (figure, signed) = (MoneyFigure.borrowed, line.amountMinor);
            case MoneyClass.spent:
              (figure, signed) = (MoneyFigure.spent, -line.amountMinor);
            case MoneyClass.loanPayment:
              (figure, signed) = (MoneyFigure.loanPayments, -line.amountMinor);
            case MoneyClass.lent:
              (figure, signed) = (MoneyFigure.lent, -line.amountMinor);
            case MoneyClass.repaidToYou:
              (figure, signed) = (MoneyFigure.repaidToYou, line.amountMinor);
            case MoneyClass.ownTransfer:
              if (accountId == null) continue;
              // For one account a transfer is money in or out of it, and its
              // correction takes back what it moved.
              final isOut = isCorrection
                  ? line.amountMinor > 0
                  : line.amountMinor < 0;
              (figure, signed) = isOut
                  ? (MoneyFigure.spent, -line.amountMinor)
                  : (MoneyFigure.received, line.amountMinor);
            case MoneyClass.notCounted:
              continue;
          }
        }
        if (signed == 0) continue;
        final isSpent = figure == MoneyFigure.spent;
        // A payment's fee is part of what it cost, so it stays in its
        // category. Other fees, such as on a transfer, have their own.
        final inOwnCategory =
            !line.isFee ||
            (kind == MoneyClass.spent && item.categoryId != null);
        parts.add(
          MoneyPart(
            transactionId: item.id,
            figure: figure,
            amount: Money(signed, line.currency),
            occurredAt: item.occurredAt,
            isFee: line.isFee,
            feeSubject: feeSubject,
            categoryKey: !isSpent
                ? null
                : inOwnCategory
                ? item.categoryId ?? uncategorizedCategoryId(false)
                : feeLinesKey,
            categoryName: !isSpent
                ? null
                : inOwnCategory
                ? item.categoryName ?? 'Uncategorized'
                : feeLinesName,
            conversion: item.conversion,
            accountId: line.accountId,
            accountName: line.accountName,
            counterpartyName: item.counterpartyName,
          ),
        );
      }
    }
    return MoneyFigures._(List.unmodifiable(parts));
  }

  /// Every line counted, and what it counted towards.
  final List<MoneyPart> parts;

  Map<String, int> _sum(bool Function(MoneyPart part) counts) {
    final totals = <String, int>{};
    for (final part in parts) {
      if (!counts(part)) continue;
      final currency = part.amount.currency;
      totals[currency] = (totals[currency] ?? 0) + part.amount.minor;
    }
    return totals;
  }

  /// [figure] per currency. A currency is missing when nothing counted
  /// towards it.
  Map<String, int> total(MoneyFigure figure) =>
      _sum((part) => part.figure == figure);

  Map<String, int> get received => total(MoneyFigure.received);
  Map<String, int> get borrowed => total(MoneyFigure.borrowed);
  Map<String, int> get spent => total(MoneyFigure.spent);
  Map<String, int> get loanPayments => total(MoneyFigure.loanPayments);
  Map<String, int> get lent => total(MoneyFigure.lent);
  Map<String, int> get repaidToYou => total(MoneyFigure.repaidToYou);

  /// Fee lines, net of fee corrections. They're also in [spent].
  Map<String, int> get fees => _sum((part) => part.isFee);

  /// Received + Borrowed + Repaid to you − Spent − Loan payments − Lent: how
  /// much the accounts went up or down, apart from transfers between them,
  /// opening balances and corrections. It isn't savings.
  Map<String, int> get net =>
      _sum((part) => true)
          .map((currency, _) => MapEntry(currency, _net(currency)));

  int _net(String currency) {
    var net = 0;
    for (final part in parts) {
      if (part.amount.currency != currency) continue;
      net += switch (part.figure) {
        MoneyFigure.received ||
        MoneyFigure.borrowed ||
        MoneyFigure.repaidToYou => part.amount.minor,
        MoneyFigure.spent ||
        MoneyFigure.loanPayments ||
        MoneyFigure.lent => -part.amount.minor,
      };
    }
    return net;
  }

  /// How many transactions were charged a fee: each counted once, however
  /// many fee lines it has, with a standalone fee linked to a transaction
  /// counted as that transaction's. One whose fee was all given back doesn't
  /// count.
  int get feeTransactionCount {
    final bySubject = <String, Map<String, int>>{};
    for (final part in parts) {
      if (!part.isFee) continue;
      final byCurrency = bySubject[part.feeSubject] ??= {};
      final currency = part.amount.currency;
      byCurrency[currency] = (byCurrency[currency] ?? 0) + part.amount.minor;
    }
    return bySubject.values
        .where((byCurrency) => byCurrency.values.any((fee) => fee > 0))
        .length;
  }

  /// Whether nothing counted.
  bool get isEmpty => parts.isEmpty;
}

/// One amount in the reporting currency, or what kept it from being one.
class ReportedMoney {
  const ReportedMoney(this.total, this.missing);

  /// Null when a rate is [missing].
  final Money? total;

  /// Currencies with no rate for a transaction's day.
  final Set<String> missing;

  bool get isAvailable => total != null;
}

/// What a category took of a month's Spent.
class CategorySpend {
  const CategorySpend({
    required this.key,
    required this.name,
    required this.amount,
  });

  /// A category ID, or [feeLinesKey] for fee lines.
  final String key;
  final String name;
  final Money amount;

  bool get isFees => key == feeLinesKey;
}

/// [MoneyFigures] in one currency. A part in another currency is converted at
/// its own transaction's rate when it has one, else at the rate book's rate
/// for that day. With neither, the figures it's in are unavailable, never
/// partly added up.
class MoneyReport {
  MoneyReport._({
    required this.currency,
    required this.received,
    required this.borrowed,
    required this.repaidToYou,
    required this.spent,
    required this.loanPayments,
    required this.lent,
    required this.fees,
    required this.net,
    required this.categories,
    required this.spentByDay,
    required this.topCategoryByDay,
    required this.feeTransactionCount,
  });

  factory MoneyReport.of(
    MoneyFigures figures,
    String currency,
    RateBook rates, {
    DateTime? monthFrom,
  }) {
    final sums = {for (final figure in MoneyFigure.values) figure: 0};
    final missing = {
      for (final figure in MoneyFigure.values) figure: <String>{},
    };
    var fees = 0;
    final feesMissing = <String>{};
    final byCategory = <String, int>{};
    final names = <String, String>{};
    final byDay = <int, int>{};
    final byDayCategory = <int, Map<String, int>>{};
    for (final part in figures.parts) {
      final value = _inCurrency(part, currency, rates);
      if (value == null) {
        missing[part.figure]!.add(part.amount.currency);
        if (part.isFee) feesMissing.add(part.amount.currency);
        continue;
      }
      sums[part.figure] = sums[part.figure]! + value;
      if (part.isFee) fees += value;
      if (part.figure == MoneyFigure.spent) {
        final key = part.categoryKey!;
        byCategory[key] = (byCategory[key] ?? 0) + value;
        names[key] = part.categoryName!;
        final local = part.occurredAt.toLocal();
        final day = monthFrom == null
            ? local.day
            : dayOfMonth(monthFrom, local);
        byDay[day] = (byDay[day] ?? 0) + value;
        final onDay = byDayCategory[day] ??= {};
        onDay[key] = (onDay[key] ?? 0) + value;
      }
    }
    ReportedMoney reported(MoneyFigure figure) => ReportedMoney(
      missing[figure]!.isEmpty ? Money(sums[figure]!, currency) : null,
      missing[figure]!,
    );
    final netMissing = {for (final set in missing.values) ...set};
    final spentAvailable = missing[MoneyFigure.spent]!.isEmpty;
    return MoneyReport._(
      currency: currency,
      received: reported(MoneyFigure.received),
      borrowed: reported(MoneyFigure.borrowed),
      repaidToYou: reported(MoneyFigure.repaidToYou),
      spent: reported(MoneyFigure.spent),
      loanPayments: reported(MoneyFigure.loanPayments),
      lent: reported(MoneyFigure.lent),
      fees: ReportedMoney(
        feesMissing.isEmpty ? Money(fees, currency) : null,
        feesMissing,
      ),
      net: ReportedMoney(
        netMissing.isEmpty
            ? Money(
                sums[MoneyFigure.received]! +
                    sums[MoneyFigure.borrowed]! +
                    sums[MoneyFigure.repaidToYou]! -
                    sums[MoneyFigure.spent]! -
                    sums[MoneyFigure.loanPayments]! -
                    sums[MoneyFigure.lent]!,
                currency,
              )
            : null,
        netMissing,
      ),
      categories: spentAvailable
          ? ([
              for (final MapEntry(:key, :value) in byCategory.entries)
                if (value != 0)
                  CategorySpend(
                    key: key,
                    name: names[key]!,
                    amount: Money(value, currency),
                  ),
            ]..sort((a, b) {
              final byAmount = b.amount.minor.compareTo(a.amount.minor);
              return byAmount != 0 ? byAmount : a.name.compareTo(b.name);
            }))
          : null,
      spentByDay: spentAvailable ? byDay : null,
      topCategoryByDay: {
        for (final MapEntry(key: day, value: onDay) in byDayCategory.entries)
          day:
              names[onDay.entries
                  .reduce((a, b) => b.value > a.value ? b : a)
                  .key]!,
      },
      feeTransactionCount: figures.feeTransactionCount,
    );
  }

  final String currency;
  final ReportedMoney received;
  final ReportedMoney borrowed;
  final ReportedMoney repaidToYou;
  final ReportedMoney spent;
  final ReportedMoney loanPayments;
  final ReportedMoney lent;
  final ReportedMoney fees;
  final ReportedMoney net;

  /// Spent by category, biggest first. Null when Spent is unavailable.
  final List<CategorySpend>? categories;

  /// Spent on each day of the month, by the phone's calendar. Null when Spent
  /// is unavailable.
  final Map<int, int>? spentByDay;

  /// For each day with spending, the category most of it went to.
  final Map<int, String> topCategoryByDay;
  final int feeTransactionCount;

  /// Spent from the 1st to the end of [day]. Null when Spent is unavailable.
  int? spentThrough(int day) {
    final days = spentByDay;
    if (days == null) return null;
    var total = 0;
    for (final MapEntry(key: on, value: amount) in days.entries) {
      if (on <= day) total += amount;
    }
    return total;
  }
}

/// [part] in [currency], or null without a rate: at its own transaction's
/// rate, else the rate book's for its day.
int? partInCurrency(MoneyPart part, String currency, RateBook rates) =>
    _inCurrency(part, currency, rates);

/// [part] in [currency], or null without a rate.
int? _inCurrency(MoneyPart part, String currency, RateBook rates) {
  final amount = part.amount;
  if (amount.currency == currency) return amount.minor;
  final conversion = part.conversion;
  if (conversion != null) {
    final rate = conversion.rate;
    if (rate.base == amount.currency && rate.quote == currency) {
      return rate.convert(amount).minor;
    }
    if (rate.quote == amount.currency && rate.base == currency) {
      return rate.inverse.convert(amount).minor;
    }
  }
  final local = part.occurredAt.toLocal();
  final endOfDay = DateTime(local.year, local.month, local.day + 1);
  final cached = rates.asOf(amount.currency, currency, endOfDay);
  return cached?.rate.convert(amount).minor;
}
