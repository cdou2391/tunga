import '../fx/rate_book.dart';
import '../ledger/currency.dart';
import 'debt_types.dart';

/// [goal] and its loans, with what they owe together and the order to pay them
/// off in. [rateFor] is the newest rate from a currency to the reporting one.
DebtProgress worksOutDebt({
  required DebtGoal goal,
  required List<DebtLoan> links,
  required String reportingCurrency,
  required CachedRate? Function(String currency) rateFor,
  required DateTime now,
}) {
  final loans = [
    for (final link in links)
      if (link.removedAt == null) link,
  ]..sort((a, b) => _byName(a.loan.name, b.loan.name));
  final removed = [
    for (final link in links)
      if (link.removedAt != null) link,
  ]..sort((a, b) => b.removedAt!.compareTo(a.removedAt!));

  /// A rate that can still be used: there is one, and it's not too old.
  CachedRate? usable(String currency) {
    final cached = rateFor(currency);
    if (cached == null) return null;
    final isOld = now.difference(cached.effectiveAt) > debtRateMaxAge;
    return isOld ? null : cached;
  }

  final byCurrency = <String, DebtFigures>{};
  for (final loan in loans) {
    final figures = loan.figures;
    final so = byCurrency[loan.currency];
    byCurrency[loan.currency] = so == null ? figures : so + figures;
  }
  DebtFigures? total;
  DateTime? oldest;
  final missing = <String>[];
  if (byCurrency.length == 1) {
    total = byCurrency.values.single;
  } else {
    for (final MapEntry(key: currency, value: figures) in byCurrency.entries) {
      var here = figures;
      if (currency != reportingCurrency) {
        final cached = usable(currency);
        if (cached == null) {
          missing.add(currency);
          continue;
        }
        here = figures.convertedWith(cached);
        if (oldest == null || cached.effectiveAt.isBefore(oldest)) {
          oldest = cached.effectiveAt;
        }
      }
      total = total == null ? here : total + here;
    }
  }
  return DebtProgress(
    goal: goal,
    loans: loans,
    removed: removed,
    total: missing.isEmpty ? total : null,
    missingRates: missing..sort(),
    ratesAsOf: missing.isEmpty ? oldest : null,
    snowball: _snowball(loans, reportingCurrency, usable),
  );
}

Snowball _snowball(
  List<DebtLoan> loans,
  String reportingCurrency,
  CachedRate? Function(String currency) usable,
) {
  final repaying = [
    for (final loan in loans)
      if (loan.isRepaying) loan,
  ];
  final ranked = [
    for (final loan in repaying)
      if (loan.quality != BalanceQuality.incomplete) loan,
  ];
  final currencies = {for (final loan in ranked) loan.currency};
  final rates = {
    for (final currency in currencies)
      if (currency != reportingCurrency) currency: usable(currency),
  };
  // Compared across currencies only when every one can be.
  final canCompare =
      currencies.length < 2 || rates.values.every((rate) => rate != null);

  int inOne(DebtLoan loan) {
    if (currencies.length < 2 || loan.currency == reportingCurrency) {
      return loan.outstandingMinor;
    }
    final cached = rates[loan.currency];
    return cached == null
        ? loan.outstandingMinor
        : cached.rate
              .convert(Money(loan.outstandingMinor, loan.currency))
              .minor;
  }

  int compare(DebtLoan a, DebtLoan b) {
    final balance = canCompare
        ? inOne(a).compareTo(inOne(b))
        : a.outstandingMinor.compareTo(b.outstandingMinor);
    if (balance != 0) return balance;
    final (dueA, dueB) = (a.loan.maturityOn, b.loan.maturityOn);
    if (dueA != dueB) {
      if (dueA == null) return 1;
      if (dueB == null) return -1;
      return dueA.compareTo(dueB);
    }
    return _byName(a.loan.name, b.loan.name);
  }

  return Snowball(
    orders: [
      if (ranked.isNotEmpty)
        if (canCompare)
          [...ranked]..sort(compare)
        else
          for (final currency in currencies.toList()..sort())
            [
              for (final loan in ranked)
                if (loan.currency == currency) loan,
            ]..sort(compare),
    ],
    unranked: [
      for (final loan in repaying)
        if (loan.quality == BalanceQuality.incomplete) loan,
    ],
    overdue: [
      for (final loan in repaying)
        if (loan.isOverdue) loan,
    ],
  );
}

int _byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
