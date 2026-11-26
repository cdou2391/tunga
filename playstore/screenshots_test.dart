// Renders the Play Store screenshots from made-up data:
//   flutter test playstore/screenshots_test.dart
// They land in playstore/screenshots, 1080 × 2160, the tallest Play accepts (2:1).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/app_shell.dart';
import 'package:tunga/app/tunga_nav_bar.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/planned/due_dates.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../test/app/app_shell_test.dart' show FakePrivacyStore;
import '../test/support/fake_app_lock.dart';
import '../test/support/fake_app_theme.dart';
import '../test/support/test_database.dart';

Future<void> _font(String family, String path) async {
  final bytes = File(path).readAsBytesSync();
  await (FontLoader(
    family,
  )..addFont(Future.value(ByteData.view(bytes.buffer)))).load();
}

/// Flutter's own folder, from the Dart that runs the tests.
String _flutterRoot() {
  var dir = File(Platform.resolvedExecutable).parent;
  while (!File('${dir.path}/bin/flutter').existsSync()) {
    dir = dir.parent;
  }
  return dir.path;
}

void main() {
  testWidgets('play store screenshots', (tester) async {
    final flutterRoot = _flutterRoot();
    await tester.runAsync(() async {
      await _font('Inter', 'assets/fonts/Inter-Variable.ttf');
      await _font('Space Grotesk', 'assets/fonts/SpaceGrotesk-Variable.ttf');
      final materialFonts = '$flutterRoot/bin/cache/artifacts/material_fonts';
      final originalFont = '$materialFonts/materialicons-regular.otf';
      await _font(
        'MaterialIcons',
        File(originalFont).existsSync()
            ? originalFont
            : '$materialFonts/MaterialIcons-Regular.otf',
      );
    });

    final now = DateTime.now().toUtc();
    final today = rwandaToday(now);
    DateTime ago(int days, [int hour = 9]) =>
        DateTime.utc(today.year, today.month, today.day - days, hour - 2);
    DateTime dueIn(int days) =>
        calendarDay(today.year, today.month, today.day + days);

    final database = TestDatabase();
    final ledger = Ledger(database.db, now: () => now);
    final payments = PaymentOrchestrator(
      database.db,
      ledger,
      const RailRegistry([]),
      now: () => now,
    );
    final opened = ago(75);
    final momo = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 385000,
      openedAt: opened,
    );
    final bank = ledger.createAccount(
      name: 'Current account',
      type: TrackedAccountType.bank,
      institution: 'My bank',
      openingBalanceMinor: 1250000,
      openedAt: opened,
    );
    ledger.createAccount(
      name: 'Savings',
      type: TrackedAccountType.savings,
      institution: 'My bank',
      openingBalanceMinor: 2400000,
      openedAt: opened,
    );
    ledger.createAccount(
      name: 'Cash',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 45000,
      openedAt: opened,
    );

    var key = 0;
    for (final month in [60, 30, 0]) {
      ledger.recordIncome(
        accountId: bank,
        amountMinor: 850000,
        idempotencyKey: 'shot:${key++}',
        categoryId: 'category:salary',
        description: 'Salary',
        occurredAt: ago(month + 2, 8),
      );
    }
    final spending = [
      (momo, 12500, 'category:food', 'Kigali Fresh Market', 1),
      (momo, 2000, 'category:transport', 'Moto ride', 1),
      (momo, 5000, 'category:airtime', 'Airtime bundle', 2),
      (momo, 18000, 'category:food', 'Green Hills Café', 3),
      (bank, 150000, 'category:housing', 'Landlord', 4),
      (momo, 3500, 'category:transport', 'Moto ride', 5),
      (momo, 24000, 'category:shopping', 'City Market', 6),
      (momo, 9000, 'category:health', 'Pharmacy', 8),
      (momo, 15000, 'category:family', 'Mum', 10),
      (momo, 7500, 'category:food', 'Bakery', 12),
      (momo, 12000, 'category:utilities', 'Electricity', 14),
      (momo, 30000, 'category:entertainment', 'Cinema night', 18),
      (bank, 90000, 'category:education', 'School fees', 22),
      (momo, 21000, 'category:food', 'Kigali Fresh Market', 26),
      (momo, 2500, 'category:transport', 'Moto ride', 28),
      (bank, 150000, 'category:housing', 'Landlord', 34),
      (momo, 19500, 'category:food', 'Kigali Fresh Market', 38),
      (momo, 40000, 'category:shopping', 'City Market', 45),
      (momo, 12000, 'category:utilities', 'Electricity', 44),
      (bank, 150000, 'category:housing', 'Landlord', 64),
      (momo, 26000, 'category:food', 'Kigali Fresh Market', 58),
    ];
    for (final (account, amount, category, to, days) in spending) {
      ledger.recordManualPayment(
        accountId: account,
        amountMinor: amount,
        idempotencyKey: 'shot:${key++}',
        categoryId: category,
        counterpartyName: to,
        occurredAt: ago(days, 10 + days % 8),
      );
    }
    ledger.recordTransfer(
      fromAccountId: bank,
      toAccountId: momo,
      amountMinor: 100000,
      idempotencyKey: 'shot:${key++}',
      occurredAt: ago(2, 12),
    );

    final plans = [
      ('Rent', 150000, 13, Repeat.monthly, 'category:housing', bank),
      ('Internet', 25000, 3, Repeat.monthly, 'category:airtime', momo),
      ('Electricity', 12000, -3, Repeat.monthly, 'category:utilities', momo),
      ('School fees', 90000, 3, Repeat.once, 'category:education', bank),
      ('Gym', 20000, 9, Repeat.monthly, 'category:health', momo),
    ];
    for (final (title, amount, days, repeat, category, account) in plans) {
      ledger.plans.add(
        title: title,
        amountMinor: amount,
        firstDueOn: dueIn(days),
        repeat: repeat,
        categoryId: category,
        sourceAccountId: account,
      );
    }

    final carLoan = ledger.addLoan(
      name: 'Car loan',
      lender: 'My bank',
      currency: 'RWF',
      outstandingMinor: 3750000,
      originalMinor: 5000000,
      startedOn: ago(300),
      rate: '14',
      installmentMinor: 150000,
      occurredAt: ago(40),
    );
    ledger.setLoanInstallments(
      loanId: carLoan,
      amountMinor: 150000,
      firstDueOn: dueIn(20),
    );
    ledger.recordLoanRepayment(
      loanId: carLoan,
      accountId: bank,
      amountMinor: 150000,
      idempotencyKey: 'shot:${key++}',
      occurredAt: ago(10, 11),
    );

    ledger.setFavorite(momo);
    // Made-up people, on made-up numbers.
    for (final (index, name) in [
      'Aline M.',
      'Eric N.',
      'Grace U.',
      'Jean K.',
      'Mum',
    ].indexed) {
      ledger.beneficiaries.add(
        name: name,
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '078000000${index + 1}',
      );
    }

    tester.view.physicalSize = const Size(1080, 2160);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final boundary = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: buildTungaTheme(),
          home: AppShell(
            ledger: ledger,
            payments: payments,
            appLock: unlockedAppLock(),
            appTheme: AppTheme(store: FakeAppThemeStore()),
            privacyStore: FakePrivacyStore(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> shot(String name) async {
      await tester.pumpAndSettle();
      // Lets images, such as a provider's logo, finish loading.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final render =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await render.toImage(pixelRatio: 2.625);
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        File('playstore/screenshots/$name.png')
            .writeAsBytesSync(png!.buffer.asUint8List());
      });
    }

    Future<void> tab(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(TungaNavBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> fromMore(String row) async {
      await tab('More');
      await tester.tap(find.text(row));
      await tester.pumpAndSettle();
    }

    Future<void> back() async {
      await tester.pageBack();
      await tester.pumpAndSettle();
    }

    await shot('01-home');
    await tab('Activity');
    await shot('02-activity');
    await tab('Home');
    await tester.tap(find.text('AM'));
    await tester.pumpAndSettle();
    for (final digit in ['1', '5', '0', '0', '0']) {
      await tester.tap(find.text(digit).last);
      await tester.pump();
    }
    await shot('03-pay');
    await fromMore('Planned payments');
    await shot('04-planned-payments');
    await back();
    await fromMore('Accounts');
    await shot('05-accounts');
    await back();
    await tab('Activity');
    await tester.tap(find.textContaining('Groceries').first);
    await tester.pumpAndSettle();
    await shot('06-transaction');
    await back();
    await fromMore('Planned payments');
    await tester.tap(find.text('Month'));
    await tester.pumpAndSettle();
    await shot('07-planned-month');
    await tester.tap(find.text('Internet').first);
    await tester.pumpAndSettle();
    await shot('08-plan-detail');
    await back();
    await back();
    await fromMore('Loans');
    await shot('09-loans');
    await tester.tap(find.text('Car loan').first);
    await tester.pumpAndSettle();
    await shot('10-loan-detail');
    await back();
    await back();
    await fromMore('Beneficiaries');
    await shot('11-beneficiaries');
    await back();
    await fromMore('Categories');
    await shot('12-categories');
    await back();
    await tab('Insights');
    await shot('13-insights');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -1000));
    await shot('14-insights-more');
    database.dispose();
  });
}
