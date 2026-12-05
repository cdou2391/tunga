import 'package:flutter/material.dart';

import '../brands/brand_icon.dart';
import '../brands/brand_resolver.dart';

/// The logo file of [provider], or null if there isn't one yet.
String? logoAssetFor(String? provider) =>
    BrandResolver.provider(provider)?.logo?.asset;

/// Every provider logo file, so a test can check each one is really in the
/// app.
Iterable<String> get allLogoAssets => [
  for (final provider in _providers) ?logoAssetFor(provider),
];

const _providers = [
  'MTN MoMo',
  'Airtel Money',
  'Bank of Kigali',
  'BPR Bank',
  'I&M Bank',
];

/// A provider's logo filling a circle, from the brand registry.
class ProviderLogo extends StatelessWidget {
  const ProviderLogo({super.key, required this.provider, this.size = 44});

  /// A provider with a logo. Use [logoAssetFor] to check first.
  final String provider;
  final double size;

  @override
  Widget build(BuildContext context) => BrandIcon(
    brand: BrandResolver.provider(provider),
    name: provider,
    size: size,
  );
}

/// A logo for each of [providers] that has one, for a dropdown's choices.
Map<String, Widget> providerLogos(Iterable<String> providers) => {
  for (final provider in providers)
    if (logoAssetFor(provider) != null)
      provider: ProviderLogo(provider: provider, size: 24),
};
