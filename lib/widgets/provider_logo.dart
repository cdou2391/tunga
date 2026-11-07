import 'package:flutter/material.dart';

import '../theme/ranga_theme.dart';

const Map<String, String> _logos = {
  'MTN MoMo': 'assets/logos/mtn_momo.png',
  'Airtel Money': 'assets/logos/airtel_money.png',
  'Bank of Kigali': 'assets/logos/bank_of_kigali.png',
  'BPR Bank': 'assets/logos/bpr_bank.jpg',
  'I&M Bank': 'assets/logos/im_bank.jpg',
};

/// The logo file of [provider], or null if there isn't one yet.
String? logoAssetFor(String? provider) => _logos[provider];

/// Every logo file, so a test can check each one is really in the app.
Iterable<String> get allLogoAssets => _logos.values;

/// A provider's logo in a rounded white frame. The frame gives logos of
/// different shapes the same outline, and its corners cut off the ones that
/// have their own, as a JPEG can't be transparent around them.
class ProviderLogo extends StatelessWidget {
  const ProviderLogo({super.key, required this.provider, this.size});

  /// A provider with a logo. Use [logoAssetFor] to check first.
  final String provider;

  /// Its width and height, or the theme's icon box.
  final double? size;

  @override
  Widget build(BuildContext context) {
    final size = this.size ?? context.sizes.iconBox;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: RangaColors.border),
      ),
      child: Image.asset(_logos[provider]!, fit: BoxFit.contain),
    );
  }
}

/// A logo for each of [providers] that has one, for a dropdown's choices.
Map<String, Widget> providerLogos(Iterable<String> providers) => {
  for (final provider in providers)
    if (logoAssetFor(provider) != null)
      provider: ProviderLogo(provider: provider, size: 24),
};
