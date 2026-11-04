import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/theme/ranga_theme.dart';
import 'package:ranga/widgets/ranga_dropdown_field.dart';

void main() {
  Future<void> pumpField(
    WidgetTester tester, {
    bool disableAnimations = false,
    ValueChanged<String?>? onSelected,
    FormFieldValidator<String>? validator,
    GlobalKey<FormState>? formKey,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(disableAnimations: disableAnimations),
          child: child!,
        ),
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: formKey,
              child: RangaDropdownField<String>(
                label: 'Provider',
                entries: const {'a': 'First', 'b': 'Second'},
                onSelected: onSelected ?? (_) {},
                validator: validator,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Finder menuItem(String label) => find.widgetWithText(MenuItemButton, label);

  Finder menuPanel() => find.ancestor(
    of: menuItem('First'),
    matching: find.byWidgetPredicate(
      (widget) =>
          widget is Material &&
          widget.shape is RoundedRectangleBorder &&
          (widget.shape! as RoundedRectangleBorder).borderRadius ==
              BorderRadius.circular(RangaSpacing.cardRadius),
    ),
  );

  testWidgets('the menu expands over time instead of appearing at once', (
    tester,
  ) async {
    await pumpField(tester);

    await tester.tap(find.byType(RangaDropdownField<String>));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    final early = tester.getRect(menuPanel()).height;

    await tester.pumpAndSettle();
    final finished = tester.getRect(menuPanel()).height;

    expect(early, lessThan(finished));
  });

  testWidgets('the arrow turns while the menu is open', (tester) async {
    await pumpField(tester);

    double turns() =>
        tester.widget<AnimatedRotation>(find.byType(AnimatedRotation)).turns;

    expect(turns(), 0);

    await tester.tap(find.byType(RangaDropdownField<String>));
    await tester.pumpAndSettle();
    expect(turns(), 0.5);

    await tester.tap(menuItem('First'));
    await tester.pumpAndSettle();
    expect(turns(), 0);
  });

  testWidgets('removing animations on the phone removes the motion', (
    tester,
  ) async {
    await pumpField(tester, disableAnimations: true);

    await tester.tap(find.byType(RangaDropdownField<String>));
    await tester.pump();

    expect(
      tester.widget<MenuAnchor>(find.byType(MenuAnchor)).animated,
      isFalse,
    );
    expect(menuItem('First'), findsOneWidget);
  });

  testWidgets('choosing an entry shows it and reports it', (tester) async {
    String? chosen;
    await pumpField(tester, onSelected: (value) => chosen = value);

    await tester.tap(find.byType(RangaDropdownField<String>));
    await tester.pumpAndSettle();
    await tester.tap(menuItem('Second'));
    await tester.pumpAndSettle();

    expect(chosen, 'b');
    expect(find.text('Second'), findsOneWidget);
  });

  testWidgets('tapping outside closes the menu without choosing', (
    tester,
  ) async {
    String? chosen;
    await pumpField(tester, onSelected: (value) => chosen = value);

    await tester.tap(find.byType(RangaDropdownField<String>));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(400, 590));
    await tester.pumpAndSettle();

    expect(menuItem('First'), findsNothing);
    expect(chosen, isNull);
  });

  testWidgets('shows a validation error under the field', (tester) async {
    final formKey = GlobalKey<FormState>();
    await pumpField(
      tester,
      formKey: formKey,
      validator: (value) => value == null ? 'Choose one.' : null,
    );

    formKey.currentState!.validate();
    await tester.pump();

    expect(find.text('Choose one.'), findsOneWidget);
  });

  testWidgets('tells a screen reader its label, value, and state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpField(tester);

    expect(
      tester.getSemantics(find.bySemanticsLabel('Provider')),
      isSemantics(label: 'Provider', isButton: true, hasExpandedState: true),
    );
    semantics.dispose();
  });
}
