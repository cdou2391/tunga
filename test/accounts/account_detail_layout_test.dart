import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ranga/accounts/account_detail_screen.dart';
import 'package:ranga/ledger/ledger.dart';
import 'package:ranga/ledger/ledger_types.dart';
import 'package:ranga/theme/ranga_theme.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String accountId;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    accountId = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Test Bank',
      openingBalanceMinor: 5000,
    );
  });

  tearDown(() => database.dispose());

  Future<void> pumpDetail(WidgetTester tester, double textScale) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildRangaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: AccountDetailScreen(ledger: ledger, accountId: accountId),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder button(String label) => find.widgetWithText(OutlinedButton, label);

  void expectSideBySide(WidgetTester tester) {
    final adjust = tester.getRect(button('Adjust balance'));
    final archive = tester.getRect(button('Archive account'));

    expect(adjust.top, archive.top);
    expect(adjust.height, archive.height);
    expect(adjust.width, archive.width);
    expect(adjust.right, lessThan(archive.left));
    expect(adjust.height, greaterThanOrEqualTo(RangaSpacing.buttonHeight));
  }

  testWidgets('the buttons sit side by side at equal sizes', (tester) async {
    await pumpDetail(tester, 1);

    expectSideBySide(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('large text wraps without breaking the layout', (tester) async {
    await pumpDetail(tester, 2);

    expectSideBySide(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('both buttons still work', (tester) async {
    await pumpDetail(tester, 1);

    await tester.tap(button('Adjust balance'));
    await tester.pumpAndSettle();
    expect(find.text('Actual balance'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    await tester.tap(button('Archive account'));
    await tester.pumpAndSettle();
    expect(find.text('Archive this account?'), findsOneWidget);
  });

  testWidgets('an archived account shows one full-width button', (
    tester,
  ) async {
    ledger.archiveAccount(accountId);
    await pumpDetail(tester, 1);

    expect(tester.getSize(button('Unarchive account')).width, 328);
    expect(button('Adjust balance'), findsNothing);
  });
}
