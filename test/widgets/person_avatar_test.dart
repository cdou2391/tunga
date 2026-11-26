import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/widgets/person_avatar.dart';

double _contrast(Color a, Color b) {
  final lighter = a.computeLuminance() > b.computeLuminance() ? a : b;
  final darker = identical(lighter, a) ? b : a;
  return (lighter.computeLuminance() + 0.05) /
      (darker.computeLuminance() + 0.05);
}

void main() {
  test('the same name always gets the same colors', () {
    expect(
      personColorsOf('Annette Mukamana'),
      same(personColorsOf('  annette mukamana ')),
    );
  });

  test('different names get a mix of colors', () {
    final names = ['Annette', 'Gaston', 'Yves', 'Claudine', 'Eric', 'Aline'];
    expect(names.map(personColorsOf).toSet().length, greaterThan(2));
  });

  test('the letters are readable on every background', () {
    for (final colors in [...lightPersonPalette, ...darkPersonPalette]) {
      expect(
        _contrast(colors.foreground, colors.background),
        greaterThanOrEqualTo(4.5),
      );
    }
  });

  test('dark mode has its own colors for the same person', () {
    final light = personColorsOf('Annette');
    TungaColors.use(darkPalette);
    addTearDown(() => TungaColors.use(lightPalette));

    final dark = personColorsOf('Annette');
    expect(dark.background, isNot(light.background));
    expect(darkPersonPalette, contains(dark));
  });

  testWidgets('shows the initials in the person\'s colors', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: PersonAvatar(name: 'Annette Mukamana')),
    );

    final colors = personColorsOf('Annette Mukamana');
    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatar.backgroundColor, colors.background);
    final letters = tester.widget<Text>(find.text('AM'));
    expect(letters.style?.color, colors.foreground);
  });
}
