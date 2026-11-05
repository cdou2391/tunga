import '../../beneficiaries/beneficiary_types.dart';

/// The USSD codes of one provider. Adding a provider means adding a profile.
class UssdProfile {
  const UssdProfile({
    required this.provider,
    required this.sameProviderTemplate,
    required this.otherProviderTemplate,
  });

  /// The provider of the wallet the money leaves.
  final String provider;

  /// The code for a number on this provider, with `{number}` and `{amount}`.
  final String sameProviderTemplate;

  /// The code for a number on any other provider.
  final String otherProviderTemplate;

  /// The code that sends [amount] whole units to a stored Rwandan number, or
  /// null if this profile can't. Only digits ever reach the code, so nothing
  /// else can be dialled through it.
  String? codeFor({
    required DestinationKind kind,
    required String identifier,
    required int amount,
  }) {
    if (kind != DestinationKind.phone || amount <= 0) return null;
    final destinationProvider = providerForPhone(identifier);
    if (destinationProvider == null) return null;
    final template = destinationProvider == provider
        ? sameProviderTemplate
        : otherProviderTemplate;
    return template
        .replaceFirst('{number}', '0${identifier.substring(3)}')
        .replaceFirst('{amount}', '$amount');
  }
}

/// Confirmed by the person who uses them. After the code, the provider's own
/// USSD session asks for the PIN, so Ranga never sees it. There's no merchant
/// code here yet, because its menu path isn't known.
const UssdProfile mtnMoMoProfile = UssdProfile(
  provider: 'MTN MoMo',
  sameProviderTemplate: '*182*1*1*{number}*{amount}#',
  otherProviderTemplate: '*182*1*2*{number}*{amount}#',
);

/// Every provider Ranga can pay from through USSD.
const List<UssdProfile> ussdProfiles = [mtnMoMoProfile];
