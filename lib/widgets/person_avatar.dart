import 'package:flutter/material.dart';

import '../beneficiaries/beneficiary_types.dart';
import '../theme/ranga_theme.dart';

/// A soft background, and a darker color for what's drawn on it.
class PersonColors {
  const PersonColors(this.background, this.foreground);

  final Color background;
  final Color foreground;
}

const List<PersonColors> lightPersonPalette = [
  PersonColors(Color(0xFFE6F2EC), Color(0xFF006747)), // Green
  PersonColors(Color(0xFFE3EEFB), Color(0xFF1F5A9E)), // Blue
  PersonColors(Color(0xFFEFE6F7), Color(0xFF5F3A8C)), // Lilac
  PersonColors(Color(0xFFFCEBDD), Color(0xFF9A4A12)), // Peach
  PersonColors(Color(0xFFFBE6EC), Color(0xFFA32F55)), // Rose
  PersonColors(Color(0xFFDFF3F3), Color(0xFF0F6B6E)), // Teal
  PersonColors(Color(0xFFF6F0D6), Color(0xFF6F5A0E)), // Sand
];

const List<PersonColors> darkPersonPalette = [
  PersonColors(Color(0xFF1C2F27), Color(0xFF7FD6AE)), // Green
  PersonColors(Color(0xFF1B2A3B), Color(0xFF8FBDF0)), // Blue
  PersonColors(Color(0xFF2A2138), Color(0xFFC3A6E8)), // Lilac
  PersonColors(Color(0xFF362519), Color(0xFFF0B082)), // Peach
  PersonColors(Color(0xFF38202A), Color(0xFFF0A0BA)), // Rose
  PersonColors(Color(0xFF17302F), Color(0xFF7FD3D3)), // Teal
  PersonColors(Color(0xFF2F2A16), Color(0xFFDCC873)), // Sand
];

/// The colors of the person called [name]. The same name always gets the same
/// colors, wherever it's shown and however it's capitalized.
PersonColors personColorsOf(String name) {
  var hash = 0;
  for (final unit in name.trim().toLowerCase().codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  final palette = RangaColors.isDark ? darkPersonPalette : lightPersonPalette;
  return palette[hash % palette.length];
}

/// A person's initials in a circle of their soft color.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.name, this.radius});

  final String name;

  /// Its radius, or the theme's avatar size.
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final colors = personColorsOf(name);
    return CircleAvatar(
      radius: radius ?? context.sizes.avatar,
      backgroundColor: colors.background,
      child: Text(
        initialsOf(name),
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(color: colors.foreground, fontWeight: FontWeight.w700),
      ),
    );
  }
}
