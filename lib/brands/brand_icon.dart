import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/tunga_theme.dart';
import 'brands.dart';

/// A brand in a circle, the size of an icon tile, the same everywhere:
///
/// - its logo filling the circle, or its one-colour shape on its colour, where
///   a logo file ships with the app;
/// - else its initial on its colour;
/// - else [fallback], such as the caller's category icon;
/// - else the first letter of [name] or the brand's name, on a quiet tint.
///
/// A logo file that's missing or can't be read falls back the same way.
class BrandIcon extends StatelessWidget {
  const BrandIcon({
    super.key,
    this.brand,
    this.name,
    this.size = 40,
    this.fallback,
  });

  final Brand? brand;

  /// What to take a first letter from when there's no brand.
  final String? name;
  final double size;
  final Widget? fallback;

  @override
  Widget build(BuildContext context) {
    final logo = brand?.logo;
    return ExcludeSemantics(child: logo == null ? _withoutLogo() : _logo(logo));
  }

  Widget _logo(BrandLogo logo) {
    if (logo.isGlyph) return _glyph(logo);
    final hasBackground = logo.inset == 0;
    final fit = hasBackground ? BoxFit.cover : BoxFit.contain;
    final image = logo.asset.endsWith('.svg')
        ? SvgPicture.asset(
            logo.asset,
            fit: fit,
            errorBuilder: (_, _, _) => _withoutLogo(),
          )
        : Image.asset(
            logo.asset,
            fit: fit,
            errorBuilder: (_, _, _) => _withoutLogo(),
          );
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
      child: Transform.scale(scale: logo.zoom, child: image),
    );
  }

  /// A one-colour shape on the brand's colour, like its initial would be.
  Widget _glyph(BrandLogo logo) {
    final color = brand?.color ?? TungaColors.iconTint;
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.24),
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: TungaColors.border),
      ),
      child: SvgPicture.asset(
        logo.asset,
        colorFilter: ColorFilter.mode(_inkOn(color), BlendMode.srcIn),
        errorBuilder: (_, _, _) => _withoutLogo(),
      ),
    );
  }

  /// Dark on light colours, white on the rest, so it reads on both.
  static Color _inkOn(Color color) =>
      color.computeLuminance() > 0.4 ? const Color(0xFF111111) : Colors.white;

  Widget _withoutLogo() {
    final brand = this.brand;
    if (brand?.color case final color?) {
      return _circle(
        color: color,
        letter: brand!.initial ?? _firstLetter(brand.name),
        ink: _inkOn(color),
      );
    }
    if (fallback case final fallback?) return fallback;
    return _circle(
      color: TungaColors.iconTint,
      letter: _firstLetter(name ?? brand?.name ?? ''),
      ink: TungaColors.primary,
    );
  }

  Widget _circle({
    required Color color,
    required String letter,
    required Color ink,
  }) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: color,
      shape: BoxShape.circle,
      border: Border.all(color: TungaColors.border),
    ),
    child: Text(
      letter,
      maxLines: 1,
      textScaler: TextScaler.noScaling,
      style: TungaText.body.copyWith(
        color: ink,
        fontSize: size * 0.42,
        fontWeight: FontWeight.w700,
        height: 1,
      ),
    ),
  );

  static String _firstLetter(String text) {
    final trimmed = text.trim();
    return trimmed.isEmpty ? '?' : trimmed.characters.first.toUpperCase();
  }
}
