import 'package:flutter/widgets.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../theme/tunga_theme.dart';

/// The tunga wordmark, in the version that shows on the current background.
class TungaWordmark extends StatelessWidget {
  const TungaWordmark({super.key, this.height, this.width});

  final double? height;
  final double? width;

  @override
  Widget build(BuildContext context) => SvgPicture.asset(
    TungaColors.isDark
        ? 'assets/brand/tunga-wordmark-light.svg'
        : 'assets/brand/tunga-wordmark.svg',
    height: height,
    width: width,
    semanticsLabel: 'tunga',
  );
}
