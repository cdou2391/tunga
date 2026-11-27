/// BK Mobile's transfer link, as its own QR codes carry it:
///
/// `bkmobile://pay/transfer/{account}` asks for a transfer to a Bank of Kigali
/// account, with the payer choosing the amount, and
/// `bkmobile://pay/transfer/{account}?amount=10000&currency=RWF` asks for that
/// amount too.
///
/// This is what BK's codes were seen to hold, and what BK Mobile 1.46.7 was
/// seen to open, with the account and amount filled in, on 27 November 2026.
/// It isn't a published contract, so anything else is refused rather than
/// guessed at: a code that holds more, or less, isn't one tunga can read.
class BkTransferLink {
  const BkTransferLink._(this.account, this.amount);

  /// A link that opens BK Mobile's transfer to [account], for [amount] whole
  /// francs if given. Null if either isn't one BK takes.
  static BkTransferLink? of(String account, {int? amount}) =>
      isBkAccountNumber(account) && (amount == null || _isAmount(amount))
      ? BkTransferLink._(account, amount)
      : null;

  /// The account number, as BK writes it, leading zeros and all. It's never a
  /// number, so none of them are lost.
  final String account;

  /// What the link asks for, in whole francs, or null if the payer chooses.
  final int? amount;

  /// The currency of [amount]. BK's codes were only seen in francs.
  static const String currency = 'RWF';

  static const String _scheme = 'bkmobile';
  static const String _host = 'pay';
  static const String _path = 'transfer';

  /// Longer than any link this could be; anything longer isn't read at all.
  static const int _maxLength = 512;

  /// Up to 999,999,999 francs, as Pay's keypad allows.
  static const int _maxAmount = 999999999;

  /// The link in BK's own form, built from checked parts only.
  String get uri {
    final amount = this.amount;
    return amount == null
        ? '$_scheme://$_host/$_path/$account'
        : '$_scheme://$_host/$_path/$account?amount=$amount&currency=$currency';
  }

  /// The link for the same account, asking for [amount].
  BkTransferLink withAmount(int amount) =>
      BkTransferLink.of(account, amount: amount)!;

  /// The transfer [text] asks for, or null if it isn't exactly one of BK's
  /// links. Space around a pasted link is fine; anything inside it isn't.
  static BkTransferLink? parse(String text) {
    final link = text.trim();
    // Only what BK's links use: no spaces, encodings, fragments, or anything
    // that could make two readings of the same text.
    if (link.isEmpty ||
        link.length > _maxLength ||
        !RegExp(r'^[A-Za-z0-9:/?=&]+$').hasMatch(link)) {
      return null;
    }
    final Uri uri;
    try {
      uri = Uri.parse(link);
    } on FormatException {
      return null;
    }
    if (uri.scheme != _scheme ||
        uri.host != _host ||
        uri.hasPort ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        // Exactly /transfer/{account}: no trailing slash, no more segments.
        uri.path.split('/').length != 3 ||
        uri.pathSegments.length != 2 ||
        uri.pathSegments.first != _path) {
      return null;
    }
    final account = uri.pathSegments[1];
    if (!isBkAccountNumber(account)) return null;
    if (!uri.hasQuery) {
      return link.contains('?') ? null : BkTransferLink._(account, null);
    }
    final fields = <String, String>{};
    for (final pair in uri.query.split('&')) {
      final parts = pair.split('=');
      if (parts.length != 2 || parts[0].isEmpty || parts[1].isEmpty) {
        return null;
      }
      // Each once, in any order.
      if (fields.containsKey(parts[0])) return null;
      fields[parts[0]] = parts[1];
    }
    // An amount comes with its currency, and nothing else comes at all.
    if (fields.length != 2 ||
        fields['currency'] != currency ||
        !RegExp(r'^[1-9][0-9]{0,8}$').hasMatch(fields['amount'] ?? '')) {
      return null;
    }
    final amount = int.parse(fields['amount']!);
    return _isAmount(amount) ? BkTransferLink._(account, amount) : null;
  }

  static bool _isAmount(int amount) => amount > 0 && amount <= _maxAmount;

  @override
  bool operator ==(Object other) =>
      other is BkTransferLink &&
      other.account == account &&
      other.amount == amount;

  @override
  int get hashCode => Object.hash(account, amount);

  @override
  String toString() => 'BkTransferLink(${maskBkAccount(account)}, $amount)';
}

/// Whether [account] is a Bank of Kigali account number as BK's links carry
/// one: 15 digits. Every BK account seen so far has 15; another length is
/// refused until one is seen.
bool isBkAccountNumber(String account) =>
    RegExp(r'^[0-9]{15}$').hasMatch(account);

/// [account] in fours, as BK Mobile shows it, such as `0004 0000 0000 001`.
String formatBkAccount(String account) {
  final groups = <String>[];
  for (var i = 0; i < account.length; i += 4) {
    groups.add(account.substring(i, (i + 4).clamp(0, account.length)));
  }
  return groups.join(' ');
}

/// Only the last four digits, for anywhere an account number shouldn't be
/// shown in full, such as logs.
String maskBkAccount(String account) => account.length <= 4
    ? account
    : '${'•' * 4} ${account.substring(account.length - 4)}';
