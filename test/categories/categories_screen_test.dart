import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/categories/categories_screen.dart';
import 'package:tunga/categories/category_form_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

void main() {
  Future<void> reveal(WidgetTester tester, Finder target) async {
    final scrollable = find
        .byWidgetPredicate(
          (widget) =>
              widget is Scrollable &&
              widget.axisDirection == AxisDirection.down,
        )
        .last;
    tester.state<ScrollableState>(scrollable).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(target, 180, scrollable: scrollable);
    await tester.pumpAndSettle();
  }

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('manage categories, dark=$dark scale=$scale', (tester) async {
        final database = TestDatabase();
        addTearDown(database.dispose);
        final ledger = Ledger(database.db);
        TungaColors.use(dark ? darkPalette : lightPalette);
        addTearDown(() => TungaColors.use(lightPalette));
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTungaTheme(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(scale)),
              child: child!,
            ),
            home: CategoriesScreen(ledger: ledger),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Expense categories'), findsOneWidget);
        expect(find.text('Salary'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.tap(find.byTooltip('Add category'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Weekend trips');
        await reveal(tester, find.widgetWithText(ChoiceChip, 'Travel'));
        await tester.tap(find.widgetWithText(ChoiceChip, 'Travel'));
        await reveal(tester, find.text('Save category'));
        await tester.tap(find.text('Save category'));
        await tester.pumpAndSettle();
        final category = ledger
            .categories(LedgerAccountKind.expense)
            .singleWhere((c) => c.name == 'Weekend trips');
        expect(category.iconKey, 'travel');
        final row = find.text('Weekend trips');
        await reveal(tester, row);
        await tester.tap(row);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Getaways');
        await reveal(tester, find.text('Save category'));
        await tester.tap(find.text('Save category'));
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Getaways'));
        await tester.tap(find.text('Getaways'));
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Archive category'));
        await tester.tap(find.text('Archive category'));
        await tester.pumpAndSettle();
        expect(find.text('Archive category?'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(ledger.category(category.id).isArchived, isFalse);
        await tester.tap(find.text('Archive category'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Archive'));
        await tester.pumpAndSettle();
        expect(ledger.category(category.id).isArchived, isTrue);
        expect(find.text('Getaways'), findsNothing);
        final show = find.text('Show archived categories (1)');
        await reveal(tester, show);
        await tester.tap(show);
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Getaways'));
        await tester.tap(find.text('Getaways'));
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Restore category'));
        await tester.tap(find.text('Restore category'));
        await tester.pumpAndSettle();
        expect(ledger.category(category.id).isArchived, isFalse);
        expect(tester.takeException(), isNull);
        await tester.tap(find.text('Income'));
        await tester.pumpAndSettle();
        await reveal(tester, find.text('Salary'));
        expect(find.text('Salary'), findsOneWidget);
        expect(find.text('Getaways'), findsNothing);

        // On the Income tab, the add button adds an income category.
        await tester.tap(find.byTooltip('Add category'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Side gigs');
        await reveal(tester, find.text('Save category'));
        await tester.tap(find.text('Save category'));
        await tester.pumpAndSettle();
        expect(
          ledger.categories(LedgerAccountKind.income).map((c) => c.name),
          contains('Side gigs'),
        );
      });
    }
  }

  testWidgets('form rejects blank and duplicate names without closing', (
    tester,
  ) async {
    final database = TestDatabase();
    addTearDown(database.dispose);
    final ledger = Ledger(database.db);
    tester.view.physicalSize = const Size(400, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: CategoryFormScreen(
          ledger: ledger,
          kind: LedgerAccountKind.expense,
        ),
      ),
    );
    await tester.tap(find.text('Save category'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a category name.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField), ' TRANSPORT ');
    await tester.tap(find.text('Save category'));
    await tester.pumpAndSettle();
    expect(find.textContaining('already exists'), findsOneWidget);
    expect(find.byType(CategoryFormScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
