import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/ranga_theme.dart';

/// The Ranga wordmark, in the version that shows on the current background.
class RangaWordmark extends StatelessWidget {
  const RangaWordmark({super.key, this.height, this.width});

  final double? height;
  final double? width;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    RangaColors.isDark
        ? 'assets/brand/ranga-wordmark-light.svg'
        : 'assets/brand/ranga-wordmark.svg',
    height: height,
    width: width,
    semanticsLabel: 'Ranga',
  );
}
