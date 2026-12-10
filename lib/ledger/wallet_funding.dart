import 'ledger_types.dart';

/// The wallet provider tunga pays from through USSD.
const String supportedPaymentProvider = 'MTN MoMo';

/// The bank tunga pays from by opening its app, BK Mobile.
const String bkPaymentProvider = 'Bank of Kigali';

/// The other wallet provider tunga pays from through USSD.
const String airtelPaymentProvider = 'Airtel Money';

/// Eligibility assigned when a wallet's provider is chosen or edited.
String? walletFundingProvider({
  required String currency,
  required String? institution,
}) =>
    currency == 'RWF' &&
        (institution == supportedPaymentProvider ||
            institution == airtelPaymentProvider)
    ? institution
    : null;

/// The provider an account of [type] pays through, or null if tunga can't pay
/// from it: an MTN MoMo or Airtel Money wallet, or a Bank of Kigali account in francs, which
/// BK Mobile can transfer from.
String? fundingProviderFor({
  required TrackedAccountType type,
  required String currency,
  required String? institution,
}) => switch (type) {
  TrackedAccountType.mobileWallet => walletFundingProvider(
    currency: currency,
    institution: institution,
  ),
  TrackedAccountType.bank =>
    currency == 'RWF' && institution == bkPaymentProvider
        ? bkPaymentProvider
        : null,
  _ => null,
};

/// A stored funding source must agree with the account it would debit.
/// Other explicitly configured providers still need an eligible payment rail.
bool fundingProviderMatchesAccount({
  required String provider,
  required TrackedAccountType type,
  required String currency,
  required String? institution,
}) =>
    (type != TrackedAccountType.mobileWallet || institution == provider) &&
    ((provider != supportedPaymentProvider &&
            provider != airtelPaymentProvider) ||
        (type == TrackedAccountType.mobileWallet &&
            walletFundingProvider(
                  currency: currency,
                  institution: institution,
                ) ==
                provider)) &&
    (provider != bkPaymentProvider ||
        fundingProviderFor(
              type: type,
              currency: currency,
              institution: institution,
            ) ==
            provider);
