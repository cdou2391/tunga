import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/export/csv_destination.dart';
import 'package:tunga/export/data_export_screen.dart';
import 'package:tunga/export/transaction_csv.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/test_database.dart';

class _Destination implements CsvDestination {
  String? text;
  String? filename;
  int saves = 0;
  int shares = 0;
  bool cancel = false;
  bool fail = false;
  Completer<bool>? gate;
  @override
  Future<bool> save(String name, Uint8List bytes) async {
    saves++;
    filename = name;
    text = utf8.decode(bytes);
    if (fail) throw Exception('private file failure');
    return gate == null ? !cancel : await gate!.future;
  }

  @override
  Future<void> share(String name, Uint8List bytes) async {
    shares++;
    filename = name;
    text = utf8.decode(bytes);
  }
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late _Destination destination;
  final now = DateTime(2026, 11, 10, 12);
  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    destination = _Destination();
  });
  tearDown(() => database.dispose());
  String account(String name) => ledger.createAccount(
    name: name,
    type: TrackedAccountType.cash,
    openingBalanceMinor: 100000,
    openedAt: DateTime(2026, 10, 1),
  );
  Future<void> pump(WidgetTester tester, {double scale = 1}) async {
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
        home: DataExportScreen(
          ledger: ledger,
          destination: destination,
          now: () => now,
          encoder: (items, selected) async =>
              buildTransactionCsv(items, selected),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, String text) async {
    final finder = find.text(text);
    if (finder.evaluate().isEmpty) {
      await tester.scrollUntilVisible(finder, 250);
    }
    await tester.ensureVisible(finder.last);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String text) async {
    await reveal(tester, text);
    await tester.pumpAndSettle();
    await tester.tap(find.text(text).last);
    await tester.pumpAndSettle();
  }

  Future<void> period(WidgetTester tester, String value) async {
    await tap(tester, 'All time');
    await tester.tap(find.widgetWithText(MenuItemButton, value));
    await tester.pumpAndSettle();
  }

  testWidgets('empty data offers no export destination', (tester) async {
    await pump(tester);
    expect(
      find.text('Add an account before exporting transactions.'),
      findsOneWidget,
    );
    expect(find.text('Save CSV'), findsNothing);
  });

  testWidgets(
    'multiple account selection includes archived history and filters rows',
    (tester) async {
      final first = account('First');
      final archived = account('Archived');
      account('Excluded');
      ledger.recordTransfer(
        fromAccountId: first,
        toAccountId: archived,
        amountMinor: 1000,
        idempotencyKey: 'transfer',
        occurredAt: now,
      );
      ledger.archiveAccount(archived);
      await pump(tester);
      // Archived accounts are included, folded behind their own chip.
      expect(find.text('Archived · 1 of 1'), findsOneWidget);
      expect(find.text('Archived'), findsNothing);
      await tap(tester, 'Archived · 1 of 1');
      expect(find.text('Archived'), findsOneWidget);
      await tap(tester, 'Excluded');
      expect(find.text('2 of 3'), findsOneWidget);
      await tap(tester, 'Save CSV');
      expect(destination.text, contains('"First"'));
      expect(destination.text, contains('"Archived"'));
      expect(destination.text, isNot(contains('"Excluded"')));
      expect(destination.text, contains('"-1000"'));
      expect(destination.text, contains('"1000"'));
      expect(destination.filename, startsWith('tunga-transactions-'));
      expect(find.textContaining('CSV saved:'), findsOneWidget);
    },
  );

  testWidgets('month bounds include both end days and exclude other months', (
    tester,
  ) async {
    final id = account('Wallet');
    for (final date in [
      DateTime(2026, 10, 31, 23, 59),
      DateTime(2026, 11, 1),
      DateTime(2026, 11, 30, 23, 59),
      DateTime(2026, 12, 1),
    ]) {
      ledger.recordIncome(
        accountId: id,
        amountMinor: 1,
        occurredAt: date,
        description: 'On ${date.month}-${date.day}',
        idempotencyKey: date.toString(),
      );
    }
    await pump(tester);
    await period(tester, 'This month');
    await tap(tester, 'Save CSV');
    expect(destination.text, contains('On 11-1'));
    expect(destination.text, contains('On 11-30'));
    expect(destination.text, isNot(contains('On 10-31')));
    expect(destination.text, isNot(contains('On 12-1')));
  });

  testWidgets('custom range requires dates and cancelling creates no file', (
    tester,
  ) async {
    account('Wallet');
    await pump(tester);
    await period(tester, 'Custom range');
    await reveal(tester, 'Save CSV');
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await tap(tester, 'From date');
    expect(find.text('Start date'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(destination.saves, 0);
    expect(destination.shares, 0);
  });

  testWidgets('no accounts selected disables export', (tester) async {
    account('Wallet');
    await pump(tester);
    expect(find.text('All 1'), findsOneWidget);
    await tap(tester, 'All');
    expect(find.text('No accounts selected'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
  });

  testWidgets(
    'custom dates include the last day without including the next day',
    (tester) async {
      final id = account('Wallet');
      for (final day in [3, 4, 5]) {
        ledger.recordIncome(
          accountId: id,
          amountMinor: day,
          description: 'Day $day',
          occurredAt: DateTime(2026, 11, day, 23, 59),
          idempotencyKey: 'day-$day',
        );
      }
      await pump(tester);
      await period(tester, 'Custom range');
      await tap(tester, 'From date');
      await tester.tap(find.text('3').last);
      await tap(tester, 'OK');
      await tap(tester, 'To date');
      await tester.tap(find.text('4').last);
      await tap(tester, 'OK');
      await tap(tester, 'Save CSV');
      expect(destination.text, contains('Day 3'));
      expect(destination.text, contains('Day 4'));
      expect(destination.text, isNot(contains('Day 5')));
    },
  );

  testWidgets('empty filters do not open a picker or share sheet', (
    tester,
  ) async {
    account('Wallet');
    await pump(tester);
    await tap(tester, 'Include opening balances');
    await tap(tester, 'Save CSV');
    expect(find.text('No transactions match this selection.'), findsOneWidget);
    expect(destination.saves, 0);
  });

  testWidgets(
    'cancelled saves and failed saves remain usable without success claims',
    (tester) async {
      account('Wallet');
      destination.cancel = true;
      await pump(tester);
      await tap(tester, 'Save CSV');
      expect(find.textContaining('CSV saved:'), findsNothing);
      destination.fail = true;
      await tap(tester, 'Save CSV');
      expect(
        find.text('Couldn’t export your data. Please try again.'),
        findsOneWidget,
      );
      expect(find.textContaining('private file failure'), findsNothing);
      destination.fail = false;
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tap(tester, 'Share CSV');
      expect(destination.shares, 1);
      expect(destination.saves, 2);
    },
  );

  testWidgets('an active file picker prevents duplicate exports', (
    tester,
  ) async {
    account('Wallet');
    destination.gate = Completer<bool>();
    await pump(tester);
    await reveal(tester, 'Save CSV');
    await tester.tap(find.text('Save CSV'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(destination.saves, 1);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    destination.gate!.complete(false);
    await tester.pumpAndSettle();
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });

  for (final dark in [false, true]) {
    testWidgets('export settings fit large text, dark=$dark', (tester) async {
      TungaColors.use(dark ? steelBlueDarkPalette : steelBlueLightPalette);
      addTearDown(() => TungaColors.use(lightPalette));
      for (var i = 0; i < 8; i++) {
        account('Account $i');
      }
      await pump(tester, scale: 2);
      await tap(tester, 'Account 7');
      await period(tester, 'Custom range');
      await tap(tester, 'From date');
      expect(tester.takeException(), isNull);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await reveal(tester, 'Share CSV');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('All includes every account again, and says so', (tester) async {
    account('Wallet');
    account('Cash');
    await pump(tester);
    await tap(tester, 'Cash');
    expect(find.text('1 of 2'), findsOneWidget);

    await tap(tester, 'All');
    expect(find.text('All 2'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNotNull,
    );
  });
}
