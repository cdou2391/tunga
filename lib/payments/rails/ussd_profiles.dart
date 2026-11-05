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
    required this.merchantTemplate,
    required this.sameProviderFees,
    required this.otherProviderFees,
  });

  /// The provider of the wallet the money leaves.
  final String provider;

  /// The code for a number on this provider, with `{number}` and `{amount}`.
  final String sameProviderTemplate;

  /// The code for a number on any other provider, or a bank account.
  final String otherProviderTemplate;

  /// The code for a merchant on this provider.
  final String merchantTemplate;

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
    if (kind != DestinationKind.phone) {
      final template = kind == DestinationKind.bankAccount
          ? otherProviderTemplate
          : merchantTemplate;
      return RegExp(r'^\d+$').hasMatch(identifier)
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
  /// this profile can't say, as above the largest band or to a merchant.
  int? feeFor({
    required DestinationKind kind,
    required String identifier,
    required int amount,
  }) {
    if (kind == DestinationKind.merchantCode ||
        codeFor(kind: kind, identifier: identifier, amount: amount) == null) {
      return null;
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
/// USSD session asks for the PIN, so Ranga never sees it.
const UssdProfile mtnMoMoProfile = UssdProfile(
  provider: 'MTN MoMo',
  sameProviderTemplate: '*182*1*1*{number}*{amount}#',
  otherProviderTemplate: '*182*1*2*{number}*{amount}#',
  merchantTemplate: '*182*8*1*{number}*{amount}#',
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
  otherProviderFees: [UssdFeeBand(10000000, 20)],
);

/// Every provider Ranga can pay from through USSD.
const List<UssdProfile> ussdProfiles = [mtnMoMoProfile];
