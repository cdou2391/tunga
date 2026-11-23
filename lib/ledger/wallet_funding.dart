import 'ledger_types.dart';

/// The wallet provider currently supported for payments.
const String supportedPaymentProvider = 'MTN MoMo';

/// Eligibility assigned when a wallet's provider is chosen or edited.
String? walletFundingProvider({
  required String currency,
  required String? institution,
}) => currency == 'RWF' && institution == supportedPaymentProvider
    ? supportedPaymentProvider
    : null;

/// A stored funding source must agree with the account it would debit.
/// Other explicitly configured providers still need an eligible payment rail.
bool fundingProviderMatchesAccount({
  required String provider,
  required TrackedAccountType type,
  required String currency,
  required String? institution,
}) =>
    (type != TrackedAccountType.mobileWallet || institution == provider) &&
    (provider != supportedPaymentProvider ||
        (type == TrackedAccountType.mobileWallet &&
            walletFundingProvider(
                  currency: currency,
                  institution: institution,
                ) ==
                provider));
