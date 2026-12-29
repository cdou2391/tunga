import '../../beneficiaries/beneficiary_types.dart';

/// What a provider charges to send up to [upTo] whole units, above the band
/// before it.
class UssdFeeBand {
  const UssdFeeBand(this.upTo, this.fee);

  final int upTo;
  final int fee;
}

/// The USSD codes and fees of one provider. Adding a provider means adding a
/// profile.
class UssdProfile {
  const UssdProfile({
    required this.provider,
    required this.sameProviderTemplate,
    required this.otherProviderTemplate,
    this.merchantTemplate,
    this.airtimeForSelfTemplate,
    this.airtimeForOtherTemplate,
    this.taxTemplate,
    required this.sameProviderFees,
    required this.otherProviderFees,
  });

  /// The provider of the wallet the money leaves.
  final String provider;

  /// The code for a number on this provider, with `{number}` and `{amount}`.
  final String sameProviderTemplate;

  /// The code for a number on any other provider, or a bank account.
  final String otherProviderTemplate;

  /// The code for a merchant on this provider, or null if it isn't known.
  final String? merchantTemplate;

  /// The code for airtime for the person's own number, or null if it isn't
  /// known.
  final String? airtimeForSelfTemplate;

  /// The code for airtime for another number, or null if it isn't known.
  final String? airtimeForOtherTemplate;

  /// The code for paying Rwanda Revenue by a Doc ID, with `{number}`, or null
  /// if it isn't known. The amount isn't in it: RRA's is shown before the PIN.
  final String? taxTemplate;

  /// The fees for a number on this provider, smallest band first.
  final List<UssdFeeBand> sameProviderFees;

  /// The fees for a number on any other provider or a bank account, smallest
  /// band first.
  final List<UssdFeeBand> otherProviderFees;

  /// The code that sends [amount] whole units to a stored Rwandan number, bank
  /// account or merchant code, or null if this profile can't. Only digits ever
  /// reach the code, so nothing else can be dialled through it.
  String? codeFor({
    required DestinationKind kind,
    required String identifier,
    required int amount,
  }) {
    if (amount <= 0) return null;
    if (kind == DestinationKind.airtime) {
      if (identifier == airtimeForSelf) {
        return airtimeForSelfTemplate?.replaceFirst('{amount}', '$amount');
      }
      if (providerForPhone(identifier) == null) return null;
      return airtimeForOtherTemplate
          ?.replaceFirst('{number}', '0${identifier.substring(3)}')
          .replaceFirst('{amount}', '$amount');
    }
    if (kind == DestinationKind.tax) {
      return taxTemplate != null && RegExp(r'^\d+$').hasMatch(identifier)
          ? taxTemplate!.replaceFirst('{number}', identifier)
          : null;
    }
    if (kind != DestinationKind.phone) {
      final template = kind == DestinationKind.bankAccount
          ? otherProviderTemplate
          : merchantTemplate;
      return template != null && RegExp(r'^\d+$').hasMatch(identifier)
          ? template
                .replaceFirst('{number}', identifier)
                .replaceFirst('{amount}', '$amount')
          : null;
    }
    final destinationProvider = providerForPhone(identifier);
    if (destinationProvider == null) return null;
    final template = destinationProvider == provider
        ? sameProviderTemplate
        : otherProviderTemplate;
    return template
        .replaceFirst('{number}', '0${identifier.substring(3)}')
        .replaceFirst('{amount}', '$amount');
  }

  /// What the provider charges the sender for [amount] whole units, or null if
  /// this profile can't say, as above the largest band. Paying a merchant and
  /// buying airtime are free. MTN's fee for a tax isn't known yet: its text
  /// says it.
  int? feeFor({
    required DestinationKind kind,
    required String identifier,
    required int amount,
  }) {
    if (kind == DestinationKind.tax ||
        codeFor(kind: kind, identifier: identifier, amount: amount) == null) {
      return null;
    }
    if (kind == DestinationKind.merchantCode ||
        kind == DestinationKind.airtime) {
      return 0;
    }
    final bands =
        kind == DestinationKind.phone &&
            providerForPhone(identifier) == provider
        ? sameProviderFees
        : otherProviderFees;
    for (final band in bands) {
      if (amount <= band.upTo) return band.fee;
    }
    return null;
  }
}

/// Confirmed by the person who uses them. After the code, the provider's own
/// USSD session asks for the PIN, so tunga never sees it.
const UssdProfile mtnMoMoProfile = UssdProfile(
  provider: 'MTN MoMo',
  sameProviderTemplate: '*182*1*1*{number}*{amount}#',
  otherProviderTemplate: '*182*1*2*{number}*{amount}#',
  merchantTemplate: '*182*8*1*{number}*{amount}#',
  airtimeForSelfTemplate: '*182*2*1*1*1*{amount}#',
  airtimeForOtherTemplate: '*182*2*1*1*2*{amount}*{number}#',
  // Confirmed by the person who uses it on 29 December 2026: MTN asks for the
  // PIN, shows RRA's amount, then asks for the PIN again to pay.
  taxTemplate: '*182*3*6*{number}#',
  // MTN's published sending fees, as given by the person who uses them on
  // 5 November 2026. The sender pays them. A payment keeps the fee it was
  // confirmed with, so changing these never rewrites an earlier payment.
  sameProviderFees: [
    UssdFeeBand(1000, 20),
    UssdFeeBand(10000, 100),
    UssdFeeBand(150000, 250),
    UssdFeeBand(2000000, 1500),
    UssdFeeBand(5000000, 3000),
    UssdFeeBand(10000000, 5000),
  ],
  // eKash, to other networks and banks. MTN's extra 20 RWF SMS fee, added in
  // December 2026, was dropped again by 7 December.
  otherProviderFees: [UssdFeeBand(10000000, 20)],
);

/// Confirmed by the person who uses them on 10 December 2026, and airtime on
/// 11 December. eKash reaches MoMo numbers and bank accounts with the same
/// code. The merchant code isn't known yet, so tunga can't pay merchants from
/// Airtel Money.
const UssdProfile airtelMoneyProfile = UssdProfile(
  provider: 'Airtel Money',
  sameProviderTemplate: '*182*1*1*{number}*{amount}#',
  otherProviderTemplate: '*182*1*2*{number}*{amount}#',
  airtimeForSelfTemplate: '*182*2*1*{amount}#',
  airtimeForOtherTemplate: '*182*2*2*{number}*{amount}#',
  // Airtel's peer-to-peer fees, from airtel.co.rw/airtelmoney/transaction_fees
  // on 10 December 2026. The sender pays them.
  sameProviderFees: [
    UssdFeeBand(1000, 10),
    UssdFeeBand(10000, 50),
    UssdFeeBand(150000, 125),
    UssdFeeBand(2000000, 750),
  ],
  // eKash charged 20 RWF on 1,000 RWF on 10 December 2026. Airtel's own
  // "wallet to bank" prices are for its bank menu, not eKash.
  otherProviderFees: [UssdFeeBand(10000000, 20)],
);

/// Every provider tunga can pay from through USSD.
const List<UssdProfile> ussdProfiles = [mtnMoMoProfile, airtelMoneyProfile];
