import 'package:flutter/material.dart';

import '../theme/tunga_theme.dart';

/// A logo file, and how it fills a circle.
class _Logo {
  const _Logo(this.asset, {this.zoom = 1, this.inset = 0});

  final String asset;

  /// How much larger it's drawn than the circle, to crop away what's around
  /// its own shape, such as the white around MTN's circle.
  final double zoom;

  /// The space kept around a logo with no background of its own, as a share
  /// of the circle. It then sits on white.
  final double inset;
}

const Map<String, _Logo> _logos = {
  // Already a circle, on white.
  'MTN MoMo': _Logo('assets/logos/mtn_momo.png', zoom: 1.12),
  'Airtel Money': _Logo('assets/logos/airtel_money.png'),
  'Bank of Kigali': _Logo('assets/logos/bank_of_kigali.png'),
  // A rounded square, on black.
  'BPR Bank': _Logo('assets/logos/bpr_bank.jpg', zoom: 1.04),
  // A wordmark on white.
  'I&M Bank': _Logo('assets/logos/im_bank.jpg', inset: 0.1),
};

/// The logo file of [provider], or null if there isn't one yet.
String? logoAssetFor(String? provider) => _logos[provider]?.asset;

/// Every logo file, so a test can check each one is really in the app.
Iterable<String> get allLogoAssets => _logos.values.map((logo) => logo.asset);

/// A provider's logo filling a circle, so only the logo shows, the way every
/// account, category and person is shown. A logo with no background of its own
/// sits on white, with a hairline so it doesn't melt into a light screen.
class ProviderLogo extends StatelessWidget {
  const ProviderLogo({super.key, required this.provider, this.size = 44});

  /// A provider with a logo. Use [logoAssetFor] to check first.
  final String provider;
  final double size;

  @override
  Widget build(BuildContext context) {
    final logo = _logos[provider]!;
    final hasBackground = logo.inset == 0;
    return Container(
      width: size,
      height: size,
      clipBehavior: Clip.antiAlias,
      padding: EdgeInsets.all(size * logo.inset),
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        border: hasBackground ? null : Border.all(color: TungaColors.border),
      ),
      child: Transform.scale(
        scale: logo.zoom,
        child: Image.asset(
          logo.asset,
          fit: hasBackground ? BoxFit.cover : BoxFit.contain,
        ),
      ),
    );
  }
}

/// A logo for each of [providers] that has one, for a dropdown's choices.
Map<String, Widget> providerLogos(Iterable<String> providers) => {
  for (final provider in providers)
    if (logoAssetFor(provider) != null)
      provider: ProviderLogo(provider: provider, size: 24),
};
