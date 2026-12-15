import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/account_detail_screen.dart';
import 'package:tunga/app/app_shell.dart';
import 'package:tunga/goals/goal_detail_screen.dart';
import 'package:tunga/goals/goal_form_screen.dart';
import 'package:tunga/goals/goal_money_screen.dart';
import 'package:tunga/goals/goal_types.dart';
import 'package:tunga/goals/goals_screen.dart';
import 'package:tunga/insights/insights_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/theme/app_theme.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../app/app_shell_test.dart' show FakePrivacyStore;
import '../support/fake_app_lock.dart';
import '../support/fake_app_theme.dart';
import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late FakePrivacyStore privacy;
  late String bank;
  late String cash;
  final now = DateTime(2026, 11, 25, 12);
  var key = 0;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db, now: () => now.toUtc());
    privacy = FakePrivacyStore();
    bank = ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'Made up',
      openingBalanceMinor: 500000,
    );
    cash = ledger.createAccount(
      name: 'Cash',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 40000,
    );
  });

  tearDown(() => database.dispose());

  String op() => 'op:${key++}';

  String goal(String name, {int target = 500000, int reserved = 0}) {
    final id = ledger.goals.create(
      name: name,
      targetMinor: target,
      currency: 'RWF',
    );
    if (reserved > 0) {
      ledger.goals.allocate(
        goalId: id,
        accountId: bank,
        amountMinor: reserved,
        operationId: op(),
      );
    }
    return id;
  }

  String pay(int amount) => ledger.recordManualPayment(
    accountId: bank,
    amountMinor: amount,
    feeMinor: 0,
    categoryId: 'category:shopping',
    counterpartyName: 'Laptop shop',
    idempotencyKey: op(),
    occurredAt: now,
  );

  Future<void> pump(
    WidgetTester tester,
    Widget home, {
    Size size = const Size(400, 2400),
    double scale = 1,
    ThemeData? theme,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: theme ?? buildTungaTheme(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: home,
      ),
    );
    await tester.pumpAndSettle();
  }

  GoalsScreen list() =>
      GoalsScreen(ledger: ledger, privacyStore: privacy, now: () => now);

  GoalDetailScreen detail(String id) => GoalDetailScreen(
    ledger: ledger,
    goalId: id,
    privacyStore: privacy,
    now: () => now,
  );

  GoalMoneyScreen money(String id, GoalMoney kind) => GoalMoneyScreen(
    ledger: ledger,
    goalId: id,
    kind: kind,
    privacyStore: privacy,
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> choose(WidgetTester tester, String label, String value) async {
    await tap(tester, find.bySemanticsLabel(label).first);
    await tap(tester, find.widgetWithText(MenuItemButton, value));
  }

  group('opened from the menu', () {
    testWidgets('it lists goals, with no new tab', (tester) async {
      goal('Laptop', reserved: 100000);
      await pump(
        tester,
        AppShell(
          ledger: ledger,
          payments: PaymentOrchestrator(
            database.db,
            ledger,
            const RailRegistry([]),
          ),
          appLock: unlockedAppLock(),
          appTheme: AppTheme(store: FakeAppThemeStore()),
          privacyStore: privacy,
        ),
      );
      expect(find.text('Goals'), findsNothing, reason: 'nothing on Home');
      await tap(tester, find.byTooltip('Menu').hitTestable().first);
      await tap(tester, find.text('Goals'));
      expect(find.byType(GoalsScreen), findsOneWidget);
      expect(find.text('Laptop'), findsOneWidget);
      expect(find.text('RWF 100,000 of RWF 500,000'), findsOneWidget);
      expect(find.text('20%'), findsOneWidget);
    });
  });

  testWidgets('a goal is added, and money reserved for it', (tester) async {
    await pump(tester, list());
    await tap(tester, find.text('Add a goal'));
    await tap(tester, find.text('Save money'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add goal'));
    expect(find.text('Fill this in.'), findsOneWidget);

    await tester.enterText(field('Name'), 'Laptop');
    await tester.enterText(field('Target'), '500000');
    await tap(tester, find.text('By a date'));
    await tap(tester, find.widgetWithText(FilledButton, 'Add goal'));
    expect(find.text('Laptop'), findsOneWidget);

    await tap(tester, find.text('Laptop'));
    expect(find.text('RWF 0'), findsWidgets);
    await tap(tester, find.text('Reserve money'));
    expect(find.text('RWF 500,000 available'), findsOneWidget);
    expect(find.text('The money stays in the account.'), findsOneWidget);
    await tester.enterText(field('Amount'), '600000');
    await tap(tester, find.widgetWithText(FilledButton, 'Reserve'));
    expect(
      find.text('That\'s more than the account has free.'),
      findsOneWidget,
    );

    await tester.enterText(field('Amount'), '400000');
    await tap(tester, find.widgetWithText(FilledButton, 'Reserve'));
    expect(find.byType(GoalDetailScreen), findsOneWidget);
    expect(find.text('RWF 400,000'), findsWidgets);
    expect(find.text('of RWF 500,000'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget);
    expect(ledger.balanceOf(bank), 500000);
    expect(find.text('Reserved'), findsWidgets);
  });

  testWidgets('money is used, linked to a payment, then undone', (
    tester,
  ) async {
    final id = goal('Laptop', reserved: 400000);
    pay(300000);
    await pump(tester, detail(id));
    expect(find.text('Underfunded'), findsOneWidget);

    await tap(tester, find.text('Use money'));
    expect(find.text('This doesn\'t record a payment.'), findsOneWidget);
    await tap(tester, find.text('Link a payment (optional)'));
    await tap(tester, find.text('Laptop shop'));
    expect(
      tester.widget<TextFormField>(field('Amount')).controller!.text,
      '300,000',
    );
    await tap(tester, find.widgetWithText(FilledButton, 'Save'));

    expect(find.text('of RWF 500,000'), findsOneWidget);
    expect(find.text('80%'), findsOneWidget);
    expect(find.text('Underfunded'), findsNothing);
    expect(find.text('Laptop shop'), findsOneWidget);
    expect(ledger.goals.load().of(id)!.usedMinor, 300000);

    await tap(tester, find.byTooltip('Use options'));
    await tap(tester, find.text('Undo'));
    await tap(tester, find.widgetWithText(TextButton, 'Undo'));
    expect(
      find.text('That\'s more than the account has free.'),
      findsOneWidget,
    );
    expect(ledger.goals.load().of(id)!.usedMinor, 300000);
  });

  testWidgets('an unlinked use says so, and takes a payment later', (
    tester,
  ) async {
    final id = goal('Laptop', reserved: 100000);
    ledger.goals.use(
      goalId: id,
      accountId: bank,
      amountMinor: 50000,
      operationId: op(),
    );
    pay(60000);
    await pump(tester, detail(id));
    expect(find.text('Reported by you'), findsOneWidget);
    await tap(tester, find.byTooltip('Use options'));
    await tap(tester, find.text('Link a payment'));
    await tap(tester, find.text('Laptop shop'));
    expect(find.text('Reported by you'), findsNothing);
    expect(find.text('Laptop shop'), findsOneWidget);
  });

  testWidgets('a returned payment is flagged', (tester) async {
    final id = goal('Laptop', reserved: 100000);
    final payment = pay(50000);
    ledger.goals.use(
      goalId: id,
      accountId: bank,
      amountMinor: 50000,
      operationId: op(),
      transactionId: payment,
    );
    ledger.refund(
      transactionId: payment,
      amountMinor: 20000,
      idempotencyKey: op(),
    );
    await pump(tester, detail(id));
    expect(find.text('Payment returned'), findsOneWidget);
    expect(find.text('Payment returned, RWF 30,000 counted'), findsOneWidget);
    expect(find.byTooltip('Use options'), findsNothing);
  });

  testWidgets('a reservation is moved, saying no money is', (tester) async {
    final id = goal('Laptop', reserved: 100000);
    await pump(tester, detail(id));
    await tap(tester, find.widgetWithText(OutlinedButton, 'Move'));
    expect(find.text('This doesn\'t transfer money.'), findsOneWidget);
    expect(find.text('RWF 100,000 reserved'), findsOneWidget);
    await choose(tester, 'To', 'Cash');
    expect(find.text('RWF 40,000 available'), findsOneWidget);
    await tester.enterText(field('Amount'), '30000');
    await tap(tester, find.widgetWithText(FilledButton, 'Move'));
    expect(find.text('Moved'), findsOneWidget);
    expect(find.textContaining('Bank to Cash'), findsOneWidget);
    expect(ledger.goals.reservedIn(cash).minor, 30000);
    expect(ledger.balanceOf(cash), 40000);
  });

  testWidgets('money is released', (tester) async {
    final id = goal('Laptop', reserved: 100000);
    await pump(tester, detail(id));
    await tap(tester, find.widgetWithText(OutlinedButton, 'Release'));
    await tester.enterText(field('Amount'), '100001');
    await tap(tester, find.widgetWithText(FilledButton, 'Release'));
    expect(find.text('That\'s more than is reserved there.'), findsOneWidget);
    await tester.enterText(field('Amount'), '100000');
    await tap(tester, find.widgetWithText(FilledButton, 'Release'));
    expect(find.text('Released'), findsOneWidget);
    expect(find.text('Use money'), findsNothing);
  });

  testWidgets('a shared shortfall shows ranges, on both goals', (tester) async {
    final a = goal('A', reserved: 300000);
    goal('B', reserved: 200000);
    pay(100000);
    await pump(tester, detail(a));
    expect(find.text('RWF 200,000 – 300,000'), findsWidgets);
    expect(find.text('of RWF 500,000'), findsOneWidget);
    expect(find.text('40–60%'), findsOneWidget);
    expect(find.text('Underfunded'), findsOneWidget);
    expect(find.text('Uncertain'), findsOneWidget);
    expect(
      find.text('RWF 100,000 short, shared with 1 other goal'),
      findsOneWidget,
    );

    await pump(tester, list());
    expect(find.text('Underfunded'), findsNWidgets(2));
    expect(find.text('Uncertain'), findsNWidgets(2));
  });

  testWidgets('an archived account says how many goals it backs', (
    tester,
  ) async {
    final id = goal('Laptop', reserved: 100000);
    await pump(tester, AccountDetailScreen(ledger: ledger, accountId: bank));
    await tap(tester, find.byTooltip('More actions'));
    await tap(tester, find.text('Archive account'));
    expect(
      find.textContaining(
        'Money reserved for 1 goal will no longer be backed.',
      ),
      findsOneWidget,
    );
    await tap(tester, find.widgetWithText(TextButton, 'Archive'));

    await pump(tester, detail(id));
    expect(find.text('Archived account'), findsOneWidget);
    expect(find.text('Underfunded'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Move'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Release'), findsOneWidget);
  });

  testWidgets('a goal is paused, completed, reopened, archived, restored', (
    tester,
  ) async {
    final id = goal('Laptop', target: 100000, reserved: 100000);
    await pump(tester, detail(id));
    expect(find.text('Target reached'), findsOneWidget);
    Future<void> pick(String label) async {
      await tap(tester, find.byTooltip('More'));
      await tap(tester, find.text(label));
    }

    await pick('Pause');
    expect(find.text('Paused'), findsOneWidget);
    await pick('Resume');
    await pick('Mark as completed');
    expect(find.text('Completed'), findsWidgets);
    expect(find.text('Reserve money'), findsNothing);
    await pick('Reopen');
    expect(find.text('Reserve money'), findsOneWidget);

    await pick('Archive');
    expect(find.text('RWF 100,000 will be released.'), findsOneWidget);
    await tap(tester, find.text('Cancel'));
    expect(ledger.goals.goal(id).status, GoalStatus.active);
    await pick('Archive');
    await tap(tester, find.widgetWithText(TextButton, 'Archive'));
    expect(ledger.goals.goal(id).status, GoalStatus.archived);
    expect(find.byTooltip('Edit'), findsNothing);
    await pick('Restore');
    expect(ledger.goals.goal(id).status, GoalStatus.active);
  });

  testWidgets('a goal is edited, with its currency fixed', (tester) async {
    final id = goal('Laptop', reserved: 1000);
    await pump(tester, detail(id));
    await tap(tester, find.byTooltip('Edit'));
    expect(find.text('Currency'), findsNothing);
    expect(
      tester.widget<TextFormField>(field('Target')).controller!.text,
      '500,000',
    );
    await tester.enterText(field('Target'), '600000');
    await tap(tester, find.text('Save changes'));
    expect(find.textContaining('of RWF 600,000'), findsOneWidget);
  });

  testWidgets('Insights shows goals in Progress, and not when there are none', (
    tester,
  ) async {
    final screen = InsightsScreen(
      ledger: ledger,
      privacyStore: privacy,
      now: () => now,
    );
    await pump(tester, screen);
    await tap(tester, find.text('Progress'));
    expect(find.text('Goals'), findsNothing);

    goal('Laptop', reserved: 100000);
    final archived = goal('Old');
    ledger.goals.archive(archived);
    await tester.pumpWidget(const SizedBox());
    await pump(tester, screen);
    await tap(tester, find.text('Progress'));
    expect(find.text('Goals'), findsOneWidget);
    expect(find.text('Laptop'), findsOneWidget);
    expect(find.text('Old'), findsNothing);

    await tap(tester, find.byTooltip('Hide amounts'));
    expect(find.text('RWF 100,000 of RWF 500,000'), findsNothing);
    expect(find.text('20%'), findsOneWidget);
  });

  group('with amounts hidden', () {
    /// Everything on screen, shown or read out.
    String all(WidgetTester tester) {
      final buffer = StringBuffer();
      for (final text in tester.widgetList<RichText>(find.byType(RichText))) {
        buffer.writeln(text.text.toPlainText());
      }
      void visit(SemanticsNode node) {
        buffer.writeln('${node.label} ${node.value} ${node.hint}');
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(
        tester
            .binding
            .renderViews
            .first
            .owner!
            .semanticsOwner!
            .rootSemanticsNode!,
      );
      return buffer.toString();
    }

    late String id;

    setUp(() {
      privacy.hidden = true;
      id = goal('Laptop', reserved: 312345);
      goal('House', target: 765432, reserved: 187655);
      final payment = pay(12345);
      ledger.goals.use(
        goalId: id,
        accountId: bank,
        amountMinor: 12345,
        operationId: op(),
        transactionId: payment,
      );
      ledger.refund(
        transactionId: payment,
        amountMinor: 2345,
        idempotencyKey: op(),
      );
      pay(54321);
    });

    /// An amount follows its currency, or has a thousands separator; dates
    /// and percentages don't.
    final amount = RegExp(r'RWF \d|\d{1,3},\d{3}|\d{5,}');

    for (final (name, build) in [
      ('the list', (String id) => list()),
      ('a goal', (String id) => detail(id)),
      ('reserving', (String id) => money(id, GoalMoney.reserve)),
      ('releasing', (String id) => money(id, GoalMoney.release)),
      ('moving', (String id) => money(id, GoalMoney.move)),
      ('using', (String id) => money(id, GoalMoney.use)),
      (
        'choosing a payment',
        (String id) => GoalPaymentPicker(
          ledger: ledger,
          accountId: bank,
          currency: 'RWF',
          privacyStore: privacy,
        ),
      ),
      (
        'editing',
        (String id) => GoalFormScreen(
          ledger: ledger,
          goal: ledger.goals.goal(id),
          privacyStore: privacy,
          now: () => now,
        ),
      ),
    ]) {
      testWidgets('$name shows and reads out none', (tester) async {
        final semantics = tester.ensureSemantics();
        await pump(tester, build(id));
        final hidden = all(tester);
        expect(amount.firstMatch(hidden)?.group(0), isNull, reason: hidden);

        // The same screen does have amounts, so this can tell.
        privacy.hidden = false;
        await tester.pumpWidget(const SizedBox());
        await pump(tester, build(id));
        expect(amount.hasMatch(all(tester)), isTrue);
        semantics.dispose();
      });
    }

    testWidgets('percentages may show', (tester) async {
      await pump(tester, list());
      expect(find.textContaining('%'), findsWidgets);
    });

    testWidgets('they\'re hidden before the choice is read', (tester) async {
      tester.view.physicalSize = const Size(400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      privacy.hidden = false;
      await tester.pumpWidget(
        MaterialApp(theme: buildTungaTheme(), home: detail(id)),
      );
      expect(find.textContaining('RWF 312'), findsNothing);
      expect(find.textContaining('••••'), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.textContaining('••••'), findsNothing);
    });

    testWidgets('the eye is the same choice as Home\'s', (tester) async {
      await pump(tester, list());
      await tap(tester, find.byTooltip('Show amounts'));
      expect(privacy.hidden, isFalse);
      await tap(tester, find.text('Laptop'));
      await tap(tester, find.byTooltip('Hide amounts'));
      expect(privacy.hidden, isTrue);
      // Back on the list, it's followed.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byTooltip('Show amounts'), findsOneWidget);
    });

    testWidgets('archiving and editing don\'t give one away', (tester) async {
      await pump(tester, detail(id));
      await tap(tester, find.byTooltip('More'));
      await tap(tester, find.text('Archive'));
      expect(find.textContaining('300,000'), findsNothing);
      expect(find.text('RWF •••••• will be released.'), findsOneWidget);
      await tap(tester, find.text('Cancel'));

      await tap(tester, find.byTooltip('Edit'));
      expect(find.text('Leave empty to keep it'), findsOneWidget);
      await tester.enterText(field('Name'), 'Computer');
      await tap(tester, find.text('Save changes'));
      expect(ledger.goals.goal(id).name, 'Computer');
      expect(ledger.goals.goal(id).targetMinor, 500000);
    });

    testWidgets('a linked payment\'s amount isn\'t filled in', (tester) async {
      await pump(tester, money(id, GoalMoney.use));
      await tap(tester, find.text('Link a payment (optional)'));
      await tap(tester, find.text('Laptop shop'));
      expect(
        tester.widget<TextFormField>(field('Amount')).controller!.text,
        isEmpty,
      );
    });
  });

  testWidgets('a long name shows whole at large text', (tester) async {
    const name = 'A long name for a house deposit';
    await pump(
      tester,
      detail(goal(name)),
      size: const Size(320, 640),
      scale: 2,
    );
    // Not cut short in the title, but whole under it.
    expect(find.text('Goal'), findsOneWidget);
    expect(find.text(name), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    await pump(tester, detail(goal('Car')));
    expect(
      find.descendant(of: find.byType(AppBar), matching: find.text('Car')),
      findsOneWidget,
    );
  });

  testWidgets('Backed says what it means, and an account opens', (
    tester,
  ) async {
    final id = goal('Laptop', reserved: 100000);
    await pump(tester, detail(id));
    await tap(tester, find.text('Backed'));
    expect(
      find.text('The part of what\'s reserved that your accounts cover.'),
      findsOneWidget,
    );
    await tap(tester, find.text('OK'));

    // Side by side at normal text.
    final move = tester.getRect(find.widgetWithText(OutlinedButton, 'Move'));
    final release = tester.getRect(
      find.widgetWithText(OutlinedButton, 'Release'),
    );
    expect(move.top, release.top);
    expect(move.width, closeTo(release.width, 1));

    await tap(tester, find.text('Bank').first);
    expect(find.byType(AccountDetailScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(GoalDetailScreen), findsOneWidget);
  });

  group('fits', () {
    late String id;

    setUp(() {
      id = ledger.goals.create(
        name: 'A long name for a house deposit',
        targetMinor: 123456789,
        currency: 'RWF',
        targetOn: DateTime(2028, 6, 1),
      );
      ledger.goals.allocate(
        goalId: id,
        accountId: bank,
        amountMinor: 300000,
        operationId: op(),
      );
      ledger.goals.use(
        goalId: id,
        accountId: bank,
        amountMinor: 1000,
        operationId: op(),
      );
      goal('Other', reserved: 200000);
      pay(100000);
    });

    tearDown(() => TungaColors.use(lightPalette));

    for (final scale in [1.0, 2.0]) {
      for (final dark in [false, true]) {
        testWidgets('a small phone at ${scale}x${dark ? ', dark' : ''}', (
          tester,
        ) async {
          final semantics = tester.ensureSemantics();
          if (dark) TungaColors.use(darkPalette);
          for (final screen in <Widget>[
            list(),
            detail(id),
            GoalFormScreen(
              ledger: ledger,
              goal: ledger.goals.goal(id),
              privacyStore: privacy,
              now: () => now,
            ),
            for (final kind in GoalMoney.values) money(id, kind),
            GoalPaymentPicker(
              ledger: ledger,
              accountId: bank,
              currency: 'RWF',
              privacyStore: privacy,
            ),
          ]) {
            await tester.pumpWidget(const SizedBox());
            await pump(
              tester,
              screen,
              size: const Size(320, 640),
              scale: scale,
              theme: buildTungaTheme(),
            );
            expect(tester.takeException(), isNull, reason: '$screen');
            await expectLater(
              tester,
              meetsGuideline(labeledTapTargetGuideline),
            );
            await expectLater(
              tester,
              meetsGuideline(androidTapTargetGuideline),
            );
            await expectLater(tester, meetsGuideline(textContrastGuideline));
            // Every part of the page, not only the first screenful.
            final scrollable = find.byType(Scrollable).first;
            for (var i = 0; i < 12; i++) {
              await tester.drag(scrollable, const Offset(0, -300));
              await tester.pumpAndSettle();
              expect(tester.takeException(), isNull, reason: '$screen');
            }
          }
          semantics.dispose();
        });
      }
    }
  });

  testWidgets('with no goals yet, money moved into savings is offered', (
    tester,
  ) async {
    final savings = ledger.createAccount(
      name: 'Test Savings',
      type: TrackedAccountType.savings,
      institution: 'Made up',
      openingBalanceMinor: 0,
    );
    for (final days in [40, 10]) {
      ledger.recordTransfer(
        fromAccountId: bank,
        toAccountId: savings,
        amountMinor: 60000,
        idempotencyKey: op(),
        occurredAt: now.subtract(Duration(days: days)).toUtc(),
      );
    }
    await pump(tester, list());

    expect(find.text('Make plans happen'), findsOneWidget);
    expect(find.text('Into Test Savings'), findsOneWidget);
    expect(find.text('RWF 120,000 moved 2 times in 3 months'), findsOneWidget);

    await tester.tap(find.text('Give it a goal'));
    await tester.pumpAndSettle();
    expect(find.byType(GoalFormScreen), findsOneWidget);
  });
}
