import 'package:flutter/material.dart';

import '../beneficiaries/beneficiary_types.dart';

/// A soft background, and a darker color for what's drawn on it.
class PersonColors {
  const PersonColors(this.background, this.foreground);

  final Color background;
  final Color foreground;
}

const List<PersonColors> personPalette = [
  PersonColors(Color(0xFFE6F2EC), Color(0xFF006747)), // Green
  PersonColors(Color(0xFFE3EEFB), Color(0xFF1F5A9E)), // Blue
  PersonColors(Color(0xFFEFE6F7), Color(0xFF5F3A8C)), // Lilac
  PersonColors(Color(0xFFFCEBDD), Color(0xFF9A4A12)), // Peach
  PersonColors(Color(0xFFFBE6EC), Color(0xFFA32F55)), // Rose
  PersonColors(Color(0xFFDFF3F3), Color(0xFF0F6B6E)), // Teal
  PersonColors(Color(0xFFF6F0D6), Color(0xFF6F5A0E)), // Sand
];

/// The colors of the person called [name]. The same name always gets the same
/// colors, wherever it's shown and however it's capitalized.
PersonColors personColorsOf(String name) {
  var hash = 0;
  for (final unit in name.trim().toLowerCase().codeUnits) {
    hash = (hash * 31 + unit) & 0x7fffffff;
  }
  return personPalette[hash % personPalette.length];
}

/// A person's initials in a circle of their soft color.
class PersonAvatar extends StatelessWidget {
  const PersonAvatar({super.key, required this.name, this.radius = 24});

  final String name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final colors = personColorsOf(name);
    return CircleAvatar(
      radius: radius,
      backgroundColor: colors.background,
      child: Text(
        initialsOf(name),
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(color: colors.foreground, fontWeight: FontWeight.w700),
      ),
    );
  }
}
