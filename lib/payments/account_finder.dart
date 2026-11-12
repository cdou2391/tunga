import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import 'message_capture.dart';
import 'provider_messages.dart';
import 'rails/mtn_messages.dart';

/// An account the person's texts are about that Ranga doesn't track yet.
class FoundAccount {
  const FoundAccount({
    required this.key,
    required this.provider,
    required this.type,
    required this.currency,
    required this.texts,
    required this.isTrusted,
    this.digits,
    this.balanceMinor,
    this.asOf,
  });

  /// Which account it is, such as `momo` or `bk:6359`, to remember it by.
  final String key;
  final String provider;
  final TrackedAccountType type;
  final String currency;

  /// The account number's last four digits, for a bank account.
  final String? digits;

  /// The balance the latest text gave, and when.
  final int? balanceMinor;
  final DateTime? asOf;

  /// How many texts are about it.
  final int texts;

  /// Whether its texts follow on from each other, balance to balance, as a
  /// faked text wouldn't.
  final bool isTrusted;

  String get suggestedName => digits == null ? 'MoMo' : 'BK $digits';

  /// Adds it to [ledger] as [name], at its latest balance. Importing its texts
  /// then moves its start back to the oldest.
  String addTo(Ledger ledger, String name) => ledger.createAccount(
    name: name,
    type: type,
    currency: currency,
    openingBalanceMinor: balanceMinor ?? 0,
    institution: provider,
    fundingProvider: digits == null ? provider : null,
    maskedIdentifier: digits,
  );
}

const String _momo = 'MTN MoMo';
const String _bk = 'Bank of Kigali';

/// The accounts [texts] are about that [ledger] doesn't track, MoMo first,
/// leaving out those in [skipped].
List<FoundAccount> accountsInTexts(
  List<SmsText> texts,
  Ledger ledger, {
  Set<String> skipped = const {},
}) {
  final capture = MessageCapture(ledger);
  final accounts = ledger.accounts(includeArchived: true);
  final hasWallet = accounts.any(
    (a) => a.fundingProvider == _momo || a.institution == _momo,
  );

  // Each movement, in the order the money moved.
  final movements = <(MoneyMovement, DateTime)>[
    for (final text in texts)
      if (!text.isNotice)
        for (final body in providerMessageParts(text.body))
          if (readMoneyMovement(body) case final movement?)
            (
              movement,
              movement.isDayOnly ? text.receivedAt : movement.occurredAt,
            ),
  ];
  final order = {for (final (i, entry) in movements.indexed) entry: i};
  movements.sort((x, y) {
    final byTime = x.$2.compareTo(y.$2);
    return byTime != 0 ? byTime : order[x]!.compareTo(order[y]!);
  });

  final groups = <String, _Group>{};
  for (final (movement, at) in movements) {
    final key = _keyOf(movement);
    if (key == null || skipped.contains(key)) continue;
    if (key == 'momo' ? hasWallet : capture.accountFor(movement) != null) {
      continue;
    }
    groups.putIfAbsent(key, () => _Group(key, movement)).add(movement, at);
  }
  return [
    for (final group
        in groups.values.toList()..sort((x, y) => x.order.compareTo(y.order)))
      group.found,
  ];
}

/// `momo` for a MoMo text, or `bk:` and the last four digits for a BK text
/// that gives its account's number.
String? _keyOf(MoneyMovement movement) {
  if (!movement.isFromBank) return 'momo';
  final number = (movement.ownNumber ?? '').replaceAll(RegExp(r'\D'), '');
  return number.length < 4 ? null : 'bk:${number.substring(number.length - 4)}';
}

class _Group {
  _Group(this.key, MoneyMovement first)
    : currency = first.currency,
      digits = key == 'momo' ? null : key.substring(3);

  final String key;
  final String? digits;

  /// MoMo first, then each bank account by its digits.
  String get order => digits == null ? '' : key;
  String currency;
  int texts = 0;
  int follows = 0;
  int? balance;
  int? latest;
  DateTime? asOf;

  void add(MoneyMovement movement, DateTime at) {
    texts++;
    currency = movement.currency;
    final change = movement.isOutgoing
        ? -movement.amount - movement.fee
        : movement.amount - movement.fee;
    final given =
        movement.balanceCurrency == null ||
            movement.balanceCurrency == movement.currency
        ? movement.balanceMinor
        : null;
    if (given == null) {
      if (balance != null) balance = balance! + change;
      return;
    }
    if (balance != null && balance! + change == given) follows++;
    balance = given;
    latest = given;
    asOf = at;
  }

  /// Two texts that each follow on from the one before.
  FoundAccount get found => FoundAccount(
    key: key,
    provider: digits == null ? _momo : _bk,
    type: digits == null
        ? TrackedAccountType.mobileWallet
        : TrackedAccountType.bank,
    currency: currency,
    digits: digits,
    balanceMinor: latest,
    asOf: asOf,
    texts: texts,
    isTrusted: follows >= 2,
  );
}
