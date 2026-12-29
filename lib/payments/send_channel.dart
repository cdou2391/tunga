import '../beneficiaries/beneficiary_types.dart';

/// The two ways a mobile wallet sends money: to its own network, or through
/// eKash to everything else.
enum SendChannel {
  /// Reaches numbers on the wallet's own network.
  momo,

  /// Reaches other networks' numbers and bank accounts.
  ekash;

  /// The name of this channel when paying from a [from] wallet, such as
  /// `MTN MoMo` or `Airtel Money`.
  String labelFor(String? from) => switch (this) {
    momo => from == 'Airtel Money' ? 'Airtel' : 'Momo',
    ekash => 'eKash',
  };

  /// What to say when this channel can't reach the chosen destination.
  String mismatchFor(String? from) {
    final own = momo.labelFor(from);
    final network = from == 'Airtel Money' ? 'Airtel' : 'MTN';
    return switch (this) {
      momo => '$own only sends to $network numbers. Choose eKash.',
      ekash => 'eKash doesn\'t send to $network numbers. Choose $own.',
    };
  }

  /// The channel from a [from] wallet that reaches a stored destination, or
  /// null if neither does or it isn't complete.
  static SendChannel? of(
    DestinationKind kind,
    String identifier, {
    String? from,
  }) => switch (kind) {
    DestinationKind.bankAccount => ekash,
    DestinationKind.merchantCode ||
    DestinationKind.airtime ||
    DestinationKind.tax => null,
    DestinationKind.phone => switch (providerForPhone(identifier)) {
      null => null,
      final provider when provider == (from ?? 'MTN MoMo') => momo,
      _ => ekash,
    },
  };
}

/// The longest merchant code: anything longer that isn't a phone number is a
/// bank account. MoMo Pay codes are a few digits; account numbers are longer.
const int longestMerchantCode = 8;

/// What [typed] digits are when one box takes a number, a merchant code or an
/// account: a Rwandan phone number, a merchant code up to
/// [longestMerchantCode] digits, or else a bank account, which eKash finds
/// the bank for. Null before anything is typed. Whatever starts like a
/// phone number, 07 or 2507, is one, so a mistyped number says so rather
/// than going to a bank.
DestinationKind? typedDestinationKind(String typed) {
  final digits = typed.replaceAll(RegExp(r'[\s\-().+]'), '');
  if (digits.isEmpty || !RegExp(r'^\d+$').hasMatch(digits)) return null;
  if (normalizeRwandaPhone(digits) != null) return DestinationKind.phone;
  if (digits.startsWith('07') || digits.startsWith('2507')) {
    return DestinationKind.phone;
  }
  return digits.length <= longestMerchantCode
      ? DestinationKind.merchantCode
      : DestinationKind.bankAccount;
}
