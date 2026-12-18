import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import 'message_capture.dart';
import 'provider_messages.dart';
import 'rails/airtel_messages.dart';
import 'rails/im_bank_messages.dart';
import 'rails/mtn_messages.dart';

/// An account the person's texts are about that tunga doesn't track yet, or
/// the number of a MoMo wallet it tracks without one.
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
    this.existingAccountId,
    this.existingName,
  });

  /// Which account it is, such as `momo` or `bk:6359`, to remember it by.
  final String key;
  final String provider;
  final TrackedAccountType type;
  final String currency;

  /// The account number's last four digits: a bank account's, or a MoMo
  /// wallet's phone number's, worked out from its transfers with BK.
  final String? digits;

  /// The balance the latest text gave, and when.
  final int? balanceMinor;
  final DateTime? asOf;

  /// How many texts are about it.
  final int texts;

  /// Whether its texts follow on from each other, balance to balance, as a
  /// faked text wouldn't.
  final bool isTrusted;

  /// For a wallet tunga already tracks, only its number is new.
  final String? existingAccountId;
  final String? existingName;

  bool get isWallet => provider == _momo;
  bool get isNumberOnly => existingAccountId != null;

  String get suggestedName =>
      existingName ?? (isWallet ? 'MoMo' : 'BK $digits');

  /// Adds it to [ledger] as [name], at its latest balance. Importing its texts
  /// then moves its start back to the oldest. For a wallet already tracked,
  /// saves its number instead.
  void addTo(Ledger ledger, String name) {
    if (existingAccountId case final id?) {
      final account = ledger.account(id);
      ledger.updateAccount(
        accountId: id,
        name: account.name,
        institution: account.institution,
        maskedIdentifier: digits,
      );
      return;
    }
    ledger.createAccount(
      name: name,
      type: type,
      currency: currency,
      openingBalanceMinor: balanceMinor ?? 0,
      institution: provider,
      fundingProvider: isWallet ? provider : null,
      maskedIdentifier: digits,
    );
  }
}

const String _momo = 'MTN MoMo';
const String _bk = 'Bank of Kigali';

/// How far apart the bank's and MTN's texts about one transfer can be.
const Duration _sameTransfer = Duration(minutes: 5);

/// The accounts [texts] are about that [ledger] doesn't track, MoMo first,
/// leaving out those in [skipped].
List<FoundAccount> accountsInTexts(
  List<SmsText> texts,
  Ledger ledger, {
  Set<String> skipped = const {},
}) {
  final capture = MessageCapture(ledger);
  final accounts = ledger.accounts(includeArchived: true);
  final wallets = [
    for (final account in accounts)
      if (account.fundingProvider == _momo || account.institution == _momo)
        account,
  ];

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

  final number = _walletNumber(movements);
  final groups = <String, _Group>{};
  for (final (movement, at) in movements) {
    final key = _keyOf(movement);
    if (key == null || skipped.contains(key)) continue;
    if (key == 'momo'
        ? wallets.isNotEmpty
        : capture.accountFor(movement) != null) {
      continue;
    }
    groups
        .putIfAbsent(
          key,
          () => _Group(key, movement, key == 'momo' ? number?.digits : null),
        )
        .add(movement, at);
  }
  // A wallet tracked without its number, when the texts give it.
  final numberless =
      wallets.length == 1 && wallets.single.maskedIdentifier == null
      ? wallets.single
      : null;
  final numberKey = 'momo-number:${numberless?.id}';
  return [
    if (numberless != null && number != null && !skipped.contains(numberKey))
      FoundAccount(
        key: numberKey,
        provider: _momo,
        type: numberless.type,
        currency: numberless.currency,
        texts: number.pairs * 2,
        isTrusted: number.pairs >= 2,
        digits: number.digits,
        existingAccountId: numberless.id,
        existingName: numberless.name,
      ),
    for (final group
        in groups.values.toList()..sort((x, y) => x.order.compareTo(y.order)))
      group.found,
  ];
}

/// `momo` for a MoMo text, or `bk:` and the last four digits for a BK text
/// that gives its account's number.
String? _keyOf(MoneyMovement movement) {
  // An Airtel Money wallet or I&M account isn't offered yet.
  if (movement.source == airtelSource || movement.source == imBankSource) {
    return null;
  }
  if (!movement.isFromBank) return 'momo';
  // A card isn't offered yet: its text gives what's available, not what's
  // owed.
  if (movement.source == 'card alert') return null;
  final number = (movement.ownNumber ?? '').replaceAll(RegExp(r'\D'), '');
  return number.length < 4 ? null : 'bk:${number.substring(number.length - 4)}';
}

/// The person's MoMo number, from their transfers between BK and MoMo.
///
/// BK's transfer text gives the wallet's phone number; MTN's, about the same
/// transfer, gives none. When MTN texts the same amount, the other way, within
/// minutes of BK's, the money went to or came from the person's own wallet, so
/// that number is theirs. The number most transfers agree on wins.
({String digits, int pairs})? _walletNumber(
  List<(MoneyMovement, DateTime)> movements,
) {
  final mtn = [
    for (final entry in movements)
      if (!entry.$1.isFromBank && entry.$1.source != airtelSource) entry,
  ];
  final counts = <String, int>{};
  for (final (bank, at) in movements) {
    if (bank.source != 'bank transfer') continue;
    final phone = (bank.counterpartyNumber ?? '').replaceAll(RegExp(r'\D'), '');
    if (!RegExp(r'^(?:250|0)?7\d{8}$').hasMatch(phone)) continue;
    final paired = mtn.any(
      (entry) =>
          entry.$1.amount == bank.amount &&
          entry.$1.isOutgoing != bank.isOutgoing &&
          entry.$2.difference(at).abs() <= _sameTransfer,
    );
    if (!paired) continue;
    final digits = phone.substring(phone.length - 4);
    counts[digits] = (counts[digits] ?? 0) + 1;
  }
  if (counts.isEmpty) return null;
  final ranked = counts.entries.toList()
    ..sort((x, y) => y.value.compareTo(x.value));
  // Two numbers just as likely: neither is offered.
  if (ranked.length > 1 && ranked[0].value == ranked[1].value) return null;
  return (digits: ranked.first.key, pairs: ranked.first.value);
}

class _Group {
  _Group(this.key, MoneyMovement first, String? walletDigits)
    : currency = first.currency,
      digits = key == 'momo' ? walletDigits : key.substring(3);

  final String key;
  final String? digits;

  /// MoMo first, then each bank account by its digits.
  String get order => key == 'momo' ? '' : key;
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
    provider: key == 'momo' ? _momo : _bk,
    type: key == 'momo'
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

/// Whether tunga tracks the account [key] names.
bool _isTracked(List<TrackedAccount> accounts, String key) {
  if (key == 'momo') {
    return accounts.any(
      (a) => a.fundingProvider == _momo || a.institution == _momo,
    );
  }
  final digits = key.substring(3);
  return accounts.any((account) {
    final institution = (account.institution ?? '').toLowerCase().replaceAll(
      RegExp(r'[^a-z0-9]'),
      '',
    );
    final saved = (account.maskedIdentifier ?? '').replaceAll(
      RegExp(r'\D'),
      '',
    );
    return institution == 'bankofkigali' &&
        saved.isNotEmpty &&
        (digits.endsWith(saved) || saved.endsWith(digits));
  });
}

/// Keeps track of an account [movement] is about that tunga doesn't track,
/// so the person is told about it as its texts come.
///
/// Returns the account when this is the first text about it, so the person can
/// be told.
FoundAccount? noteNewAccount(
  Ledger ledger,
  MoneyMovement? movement, {
  DateTime? at,
}) {
  if (movement == null) return null;
  final key = _keyOf(movement);
  if (key == null || ledger.skippedFoundAccounts().contains(key)) return null;
  final accounts = ledger.accounts(includeArchived: true);
  if (_isTracked(accounts, key) ||
      (key != 'momo' && MessageCapture(ledger).accountFor(movement) != null)) {
    return null;
  }
  final before = ledger.accountAlert(key);
  final change = movement.isOutgoing
      ? -movement.amount - movement.fee
      : movement.amount - movement.fee;
  final given =
      movement.balanceCurrency == null ||
          movement.balanceCurrency == movement.currency
      ? movement.balanceMinor
      : null;
  final running = before?.runningMinor;
  final follows = given != null && running != null && running + change == given;
  ledger.saveAccountAlert(
    AccountAlert(
      key: key,
      currency: movement.currency,
      texts: (before?.texts ?? 0) + 1,
      follows: (before?.follows ?? 0) + (follows ? 1 : 0),
      runningMinor: given ?? (running == null ? null : running + change),
      balanceMinor: given ?? before?.balanceMinor,
      asOf: given != null
          ? (movement.isDayOnly ? at : movement.occurredAt)
          : before?.asOf,
      firstSeen: before?.firstSeen ?? at ?? movement.occurredAt,
    ),
  );
  if (before != null) return null;
  return newAccountAlerts(ledger)
      .where((found) => found.key == key)
      .firstOrNull;
}

/// The accounts texts have been about since they came that tunga still
/// doesn't track, and the person hasn't turned down, MoMo first.
List<FoundAccount> newAccountAlerts(Ledger ledger) {
  final accounts = ledger.accounts(includeArchived: true);
  final skipped = ledger.skippedFoundAccounts();
  return [
    for (final alert
        in ledger.accountAlerts()..sort(
          (x, y) => (x.key == 'momo' ? '' : x.key).compareTo(
            y.key == 'momo' ? '' : y.key,
          ),
        ))
      if (!skipped.contains(alert.key) && !_isTracked(accounts, alert.key))
        FoundAccount(
          key: alert.key,
          provider: alert.key == 'momo' ? _momo : _bk,
          type: alert.key == 'momo'
              ? TrackedAccountType.mobileWallet
              : TrackedAccountType.bank,
          currency: alert.currency,
          digits: alert.key == 'momo' ? null : alert.key.substring(3),
          balanceMinor: alert.balanceMinor,
          asOf: alert.asOf,
          texts: alert.texts,
          isTrusted: alert.follows >= 2,
        ),
  ];
}

/// Adds each of [chosen] under its name, and remembers [skipped] so it isn't
/// offered again.
void addFound(
  Ledger ledger,
  Map<FoundAccount, String> chosen, {
  Iterable<FoundAccount> skipped = const [],
}) {
  ledger.skipFoundAccounts(skipped.map((found) => found.key));
  for (final MapEntry(key: found, value: name) in chosen.entries) {
    found.addTo(ledger, name);
  }
}
