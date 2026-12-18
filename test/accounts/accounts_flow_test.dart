import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/account_detail_screen.dart';
import 'package:tunga/accounts/accounts_screen.dart';
import 'package:tunga/accounts/account_labels.dart';
import 'package:tunga/ledger/currency.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/widgets/provider_logo.dart';
import 'package:tunga/widgets/tunga_dropdown_field.dart';

import '../support/test_database.dart';

void main() {
  late TestDatabase database;
  late Ledger ledger;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });

  tearDown(() => database.dispose());

  Future<void> pumpScreen(WidgetTester tester, {double textScale = 1}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery(
          data: MediaQueryData(
            size: const Size(360, 780),
            textScaler: TextScaler.linear(textScale),
          ),
          child: AccountsScreen(ledger: ledger),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> useCompactPhone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<void> tapText(WidgetTester tester, String label) async {
    // Some actions live in the account screen's menu.
    if (find.text(label).evaluate().isEmpty &&
        find.byTooltip('More actions').evaluate().isNotEmpty) {
      await tester.tap(find.byTooltip('More actions'));
      await tester.pumpAndSettle();
    }
    // A form's title can share its button's text, so prefer the button.
    final button = find.widgetWithText(FilledButton, label);
    // The floating add button has only a tooltip.
    final finder = button.evaluate().isNotEmpty
        ? button
        : find.text(label).evaluate().isNotEmpty
        ? find.text(label).last
        : find.byTooltip(label);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> enter(WidgetTester tester, String label, String value) async {
    final field = find.widgetWithText(TextFormField, label);
    await tester.ensureVisible(field);
    await tester.enterText(field, value);
    await tester.pump();
  }

  Finder dropdownField(String label) => find.byWidgetPredicate(
    (widget) => widget is TungaDropdownField && widget.label == label,
  );

  Future<void> choose(WidgetTester tester, String field, String option) async {
    final finder = dropdownField(field);
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, option).last);
    await tester.pumpAndSettle();
  }

  String addAccountDirectly({
    String name = 'Bank',
    TrackedAccountType type = TrackedAccountType.bank,
    int opening = 500000,
  }) => ledger.createAccount(
    name: name,
    type: type,
    institution: 'Test Bank',
    openingBalanceMinor: opening,
  );

  group('empty state', () {
    testWidgets('explains what to do first', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);

      expect(find.text('Add your first account'), findsOneWidget);
      expect(find.text('BALANCES BY CURRENCY'), findsNothing);
    });
  });

  group('adding an account', () {
    testWidgets('adds a wallet with an opening balance', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      await enter(tester, 'Account name', 'My MoMo');
      await choose(tester, 'Provider', 'MTN MoMo');
      await enter(tester, 'Opening balance', '200,000');
      await tapText(tester, 'Add account');

      expect(find.text('My MoMo'), findsOneWidget);
      expect(find.text('RWF 200,000'), findsOneWidget);
      expect(find.text('200,000'), findsOneWidget);

      final account = ledger.accounts().single;
      expect(account.balanceMinor, 200000);
      expect(account.institution, 'MTN MoMo');
      expect(account.fundingProvider, 'MTN MoMo');
    });

    testWidgets('an Airtel Money wallet can pay', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      await enter(tester, 'Account name', 'Airtel');
      await choose(tester, 'Provider', 'Airtel Money');
      await enter(tester, 'Opening balance', '0');
      await tapText(tester, 'Add account');

      expect(ledger.accounts().single.fundingProvider, 'Airtel Money');
    });

    testWidgets('requires a name and provider', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');
      await tapText(tester, 'Add account');

      expect(find.text('Enter a name for this account.'), findsOneWidget);
      expect(find.text('Choose a provider.'), findsOneWidget);
      expect(
        find.text('Enter what this account holds today, or 0 if it\'s empty.'),
        findsOneWidget,
      );
      expect(ledger.accounts(), isEmpty);
    });

    testWidgets('rejects an invalid opening balance', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      await enter(tester, 'Account name', 'Wallet');
      await choose(tester, 'Provider', 'MTN MoMo');
      await enter(tester, 'Opening balance', '10.50');
      await tapText(tester, 'Add account');

      expect(find.text('Enter a valid amount in RWF.'), findsOneWidget);
      expect(ledger.accounts(), isEmpty);
    });

    testWidgets('a menu opens below its field, at the same width', (
      tester,
    ) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      final field = dropdownField('Account type');
      await tester.tap(field);
      await tester.pumpAndSettle();

      final fieldBox = tester.getRect(field);
      final item = tester.getRect(
        find.widgetWithText(MenuItemButton, 'Current bank account').last,
      );
      expect(item.top, greaterThanOrEqualTo(fieldBox.bottom));
      expect(item.left, moreOrLessEquals(fieldBox.left, epsilon: 1));
      expect(item.right, moreOrLessEquals(fieldBox.right, epsilon: 1));

      final surrounding = tester.widgetList<Material>(
        find.ancestor(
          of: find.widgetWithText(MenuItemButton, 'Current bank account').last,
          matching: find.byType(Material),
        ),
      );
      expect(
        surrounding.map((material) => material.shape),
        contains(
          isA<RoundedRectangleBorder>().having(
            (shape) => shape.borderRadius,
            'borderRadius',
            BorderRadius.circular(TungaSpacing.cardRadius),
          ),
        ),
      );
    });

    testWidgets('back closes an open menu and keeps what was typed', (
      tester,
    ) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');
      await enter(tester, 'Account name', 'Half finished');

      await tester.tap(dropdownField('Account type'));
      await tester.pumpAndSettle();
      expect(
        find.widgetWithText(MenuItemButton, 'Savings bank account'),
        findsWidgets,
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.byType(MenuItemButton).hitTestable(), findsNothing);
      expect(find.text('Half finished'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();

      expect(find.text('Half finished'), findsNothing);
      expect(find.text('Add your first account'), findsOneWidget);
    });

    testWidgets('the app bar back button leaves the form', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();

      expect(find.text('Add your first account'), findsOneWidget);
    });

    testWidgets('dropdown fields match the white text fields', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      final decorator = tester.widget<InputDecorator>(
        find
            .descendant(
              of: dropdownField('Currency'),
              matching: find.byType(InputDecorator),
            )
            .first,
      );
      final applied = decorator.decoration.applyDefaults(
        Theme.of(tester.element(dropdownField('Currency')))
            .inputDecorationTheme,
      );
      expect(applied.filled, isTrue);
      expect(applied.fillColor, TungaColors.surface);
    });

    testWidgets('the type menu lists each type with its icon', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');
      await tester.tap(dropdownField('Account type'));
      await tester.pumpAndSettle();

      const expected = {
        'Current bank account': Icons.account_balance_outlined,
        'Savings bank account': Icons.savings_outlined,
        'Cash': Icons.payments_outlined,
        'Mobile money wallet': Icons.smartphone_outlined,
        'Credit card': Icons.credit_card_outlined,
        'Prepaid card': Icons.card_giftcard_outlined,
        'Investment': Icons.trending_up,
        'Other': Icons.category_outlined,
      };
      final items = tester
          .widgetList<MenuItemButton>(find.byType(MenuItemButton))
          .toList();
      expect(items.map((item) => (item.child! as Text).data), expected.keys);
      expect(
        items.map((item) => (item.leadingIcon! as Icon).icon),
        expected.values,
      );
    });

    testWidgets('the selected type shows its icon in the field', (
      tester,
    ) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      Finder fieldIcon(IconData icon) => find.descendant(
        of: dropdownField('Account type'),
        matching: find.byIcon(icon),
      );

      expect(fieldIcon(Icons.smartphone_outlined), findsOneWidget);

      await choose(tester, 'Account type', 'Savings bank account');

      expect(fieldIcon(Icons.savings_outlined), findsOneWidget);
      expect(fieldIcon(Icons.smartphone_outlined), findsNothing);
    });

    testWidgets('a savings bank account requires its bank', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');
      await choose(tester, 'Account type', 'Savings bank account');

      await enter(tester, 'Account name', 'Rainy day');
      await enter(tester, 'Opening balance', '1000');
      await tapText(tester, 'Add account');

      expect(find.text('Choose a provider.'), findsOneWidget);
      expect(ledger.accounts(), isEmpty);

      await choose(tester, 'Provider', 'Other');
      await tapText(tester, 'Add account');
      expect(find.text('Enter where this account is held.'), findsOneWidget);
      expect(ledger.accounts(), isEmpty);

      await enter(tester, 'Institution', 'Test Bank');
      await tapText(tester, 'Add account');

      expect(ledger.accounts().single.type, TrackedAccountType.savings);
      expect(ledger.accounts().single.institution, 'Test Bank');
    });

    group('the action buttons', () {
      late String id;
      late PaymentOrchestrator payments;

      setUp(() {
        id = ledger.createAccount(
          name: 'BK',
          type: TrackedAccountType.bank,
          institution: 'Bank of Kigali',
          openingBalanceMinor: 1000,
        );
        payments = PaymentOrchestrator(
          database.db,
          ledger,
          const RailRegistry([]),
        );
      });

      Future<void> open(WidgetTester tester, {bool canPay = true}) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTungaTheme(),
            home: AccountDetailScreen(
              ledger: ledger,
              accountId: id,
              payments: canPay ? payments : null,
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      testWidgets('are the five, in order, on one row', (tester) async {
        await open(tester);

        final labels = ['Record', 'Pay', 'Transfer', 'Reconcile', 'Edit'];
        final positions = [
          for (final label in labels) tester.getCenter(find.text(label)).dx,
        ];
        expect(positions, orderedEquals([...positions]..sort()));
        expect(tester.takeException(), isNull);
      });

      testWidgets('Adjust balance is gone from the menu', (tester) async {
        await open(tester);

        await tester.tap(find.byTooltip('More actions'));
        await tester.pumpAndSettle();

        expect(find.text('Adjust balance'), findsNothing);
        expect(find.text('Archive account'), findsOneWidget);
      });

      testWidgets('Reconcile sets the real balance', (tester) async {
        await open(tester);

        await tester.tap(find.text('Reconcile'));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), '750');
        await tester.tap(find.text('Save'));
        await tester.pumpAndSettle();

        expect(ledger.balanceOf(id), 750);
      });

      testWidgets('Pay opens Pay from this account', (tester) async {
        final other = ledger.createAccount(
          name: 'Another',
          type: TrackedAccountType.cash,
          openingBalanceMinor: 1,
        );
        expect(other, isNot(id));
        await open(tester);

        await tester.tap(find.text('Pay'));
        await tester.pumpAndSettle();

        expect(find.text('FROM'), findsOneWidget);
        expect(find.text('BK'), findsOneWidget);
        expect(find.text('Another'), findsNothing);
        // From Bank of Kigali, Pay transfers to a BK account through BK Mobile.
        expect(find.text('TO BK ACCOUNT'), findsOneWidget);
        expect(find.text('Merchant'), findsNothing);
      });

      testWidgets('without payments there\'s no Pay', (tester) async {
        await open(tester, canPay: false);

        expect(find.text('Pay'), findsNothing);
        expect(find.text('Reconcile'), findsOneWidget);
      });

      testWidgets('fit a compact phone at large text', (tester) async {
        tester.view.physicalSize = const Size(360, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: buildTungaTheme(),
            home: MediaQuery.withClampedTextScaling(
              minScaleFactor: 2,
              maxScaleFactor: 2,
              child: AccountDetailScreen(
                ledger: ledger,
                accountId: id,
                payments: payments,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('the balance card shows the provider\'s logo large', (
      tester,
    ) async {
      final id = ledger.createAccount(
        name: 'BK',
        type: TrackedAccountType.bank,
        institution: 'Bank of Kigali',
        openingBalanceMinor: 1000,
      );
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildTungaTheme(),
          home: AccountDetailScreen(ledger: ledger, accountId: id),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byType(ProviderLogo)), const Size.square(32));
      expect(find.text('In'), findsOneWidget);
      expect(find.text('Out'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a bank account chooses from the banks, with their logos', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tapText(tester, 'Add account');
      await choose(tester, 'Account type', 'Current bank account');

      final field = dropdownField('Provider');
      await tester.ensureVisible(field);
      await tester.pumpAndSettle();
      await tester.tap(field);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'BPR Bank'), findsOneWidget);
      expect(find.widgetWithText(MenuItemButton, 'MTN MoMo'), findsNothing);
      expect(find.byType(ProviderLogo), findsNWidgets(3));
      await tester.tap(find.widgetWithText(MenuItemButton, 'BPR Bank'));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, 'Institution'), findsNothing);
      await enter(tester, 'Account name', 'Savings pot');
      await enter(tester, 'Opening balance', '1000');
      await tapText(tester, 'Add account');

      final account = ledger.accounts().single;
      expect(account.institution, 'BPR Bank');
      expect(account.fundingProvider, isNull);
      // The list shows the bank's logo instead of the type's icon.
      expect(find.byType(ProviderLogo), findsOneWidget);
      expect(find.byIcon(TrackedAccountType.bank.icon), findsNothing);

      await tapText(tester, 'Savings pot');
      expect(find.byType(ProviderLogo), findsOneWidget);
    });

    testWidgets('changing type drops a provider that no longer fits', (
      tester,
    ) async {
      await pumpScreen(tester);
      await tapText(tester, 'Add account');
      await choose(tester, 'Provider', 'MTN MoMo');

      await choose(tester, 'Account type', 'Savings bank account');

      expect(find.text('MTN MoMo'), findsNothing);
    });

    testWidgets('a bank kept under a typed name can still be edited', (
      tester,
    ) async {
      addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');
      await tapText(tester, 'Edit');

      expect(find.widgetWithText(TextFormField, 'Institution'), findsOneWidget);
      expect(find.text('Test Bank'), findsOneWidget);
    });

    testWidgets('an account with no logo keeps its icon', (tester) async {
      addAccountDirectly();
      await pumpScreen(tester);

      expect(find.byType(ProviderLogo), findsNothing);
    });

    testWidgets('a credit card asks what is owed and lists it as a liability', (
      tester,
    ) async {
      await useCompactPhone(tester);
      addAccountDirectly(name: 'Main', opening: 500000);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');
      await choose(tester, 'Account type', 'Credit card');

      expect(find.text('Opening balance'), findsNothing);
      await enter(tester, 'Account name', 'Visa');
      await choose(tester, 'Provider', 'Other');
      await enter(tester, 'Institution', 'Test Bank');
      await enter(tester, 'Amount owed', '80,000');
      await tapText(tester, 'Add account');

      expect(find.text('Liabilities'), findsOneWidget);
      expect(find.text('RWF 80,000'), findsOneWidget);
      expect(find.text('RWF 500,000'), findsOneWidget);
      expect(find.text('500,000'), findsOneWidget);
      expect(ledger.netWorth(), {'RWF': 420000});

      await tapText(tester, 'Visa');
      expect(find.text('AMOUNT OWED'), findsOneWidget);

      await tapText(tester, 'Archive account');
      expect(
        find.textContaining('will no longer show as owed'),
        findsOneWidget,
      );
    });

    testWidgets('adjusting a credit card sets what is owed', (tester) async {
      await useCompactPhone(tester);
      ledger.createAccount(
        name: 'Visa',
        type: TrackedAccountType.creditCard,
        institution: 'Test Bank',
        openingBalanceMinor: 80000,
      );
      await pumpScreen(tester);
      await tapText(tester, 'Visa');
      await tapText(tester, 'Reconcile');

      expect(find.text('Amount owed'), findsWidgets);
      await tester.enterText(find.byType(TextFormField), '75,000');
      await tapText(tester, 'Save');

      expect(ledger.accounts().single.balanceMinor, 75000);
    });

    testWidgets('only liabilities still shows a clear screen', (tester) async {
      await useCompactPhone(tester);
      ledger.createAccount(
        name: 'Visa',
        type: TrackedAccountType.creditCard,
        openingBalanceMinor: 80000,
      );
      await pumpScreen(tester);

      expect(find.text('No accounts holding money yet.'), findsOneWidget);
      expect(find.text('RWF'), findsOneWidget);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('Liabilities'), findsOneWidget);
    });

    testWidgets('investment and other don\'t require an institution', (
      tester,
    ) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');
      await choose(tester, 'Account type', 'Other');

      expect(find.text('Institution (optional)'), findsOneWidget);
      await enter(tester, 'Account name', 'Chama');
      await enter(tester, 'Opening balance', '500');
      await tapText(tester, 'Add account');

      expect(ledger.accounts().single.type, TrackedAccountType.other);
    });

    testWidgets('cash doesn\'t ask for an institution', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      await choose(tester, 'Account type', 'Cash');

      expect(find.text('Provider'), findsNothing);
      expect(find.textContaining('Institution'), findsNothing);
      expect(find.textContaining('Last 4 digits'), findsNothing);

      await enter(tester, 'Account name', 'Pocket');
      await enter(tester, 'Opening balance', '0');
      await tapText(tester, 'Add account');

      expect(ledger.accounts().single.type, TrackedAccountType.cash);
      expect(ledger.accounts().single.balanceMinor, 0);
    });

    testWidgets('a dollar account takes decimals', (tester) async {
      await useCompactPhone(tester);
      await pumpScreen(tester);
      await tapText(tester, 'Add account');

      await choose(tester, 'Account type', 'Cash');

      await enter(tester, 'Account name', 'Dollars');
      await choose(tester, 'Currency', 'USD · US dollar');
      await enter(tester, 'Opening balance', '12.50');
      await tapText(tester, 'Add account');

      expect(ledger.accounts().single.balanceMinor, 1250);
      expect(find.text('USD 12.50'), findsOneWidget);
      expect(find.text('12.50'), findsOneWidget);
    });
  });

  group('the directory', () {
    testWidgets('has only the screen name at the top', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);

      final title = find.descendant(
        of: find.byType(AppBar),
        matching: find.byType(Text),
      );
      expect(tester.widget<Text>(title).data, 'Accounts');
      expect(
        find.descendant(
          of: find.byType(AppBar),
          matching: find.byType(IconButton),
        ),
        findsOneWidget,
      );
    });

    testWidgets('adds accounts from the floating button', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);

      expect(find.text('Your accounts'), findsOneWidget);
      expect(find.text('Add account'), findsNothing);

      await tester.tap(find.byType(FloatingActionButton));
      await tester.pumpAndSettle();
      expect(find.text('Account name'), findsOneWidget);
    });

    testWidgets('the favorite becomes the green card', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly(name: 'Alpha', opening: 100);
      addAccountDirectly(name: 'Beta', opening: 200);
      await pumpScreen(tester);

      // The featured account sits on a raised card; the rest are flat rows.
      bool isRaised(String name) => tester
          .widgetList<Material>(
            find.ancestor(of: find.text(name), matching: find.byType(Material)),
          )
          .any((m) => m.color == TungaColors.card);

      expect(isRaised('Alpha'), isTrue);
      expect(isRaised('Beta'), isFalse);
      expect(find.byIcon(Icons.star), findsNothing);

      await tapText(tester, 'Beta');
      await tester.tap(find.byTooltip('Set as favorite'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Remove as favorite'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(isRaised('Beta'), isTrue);
      expect(isRaised('Alpha'), isFalse);
      expect(find.byIcon(Icons.star), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('Beta')).dy,
        lessThan(tester.getTopLeft(find.text('Alpha')).dy),
      );

      await tapText(tester, 'Beta');
      await tester.tap(find.byTooltip('Remove as favorite'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(isRaised('Alpha'), isTrue);
      expect(find.byIcon(Icons.star), findsNothing);
    });

    testWidgets('choosing a new favorite replaces the old one', (tester) async {
      await useCompactPhone(tester);
      final alpha = addAccountDirectly(name: 'Alpha', opening: 100);
      addAccountDirectly(name: 'Beta', opening: 200);
      ledger.setFavorite(alpha);
      await pumpScreen(tester);

      await tapText(tester, 'Beta');
      await tester.tap(find.byTooltip('Set as favorite'));
      await tester.pumpAndSettle();

      expect(ledger.account(alpha).isFavorite, isFalse);
    });

    testWidgets('a credit card has no favorite star', (tester) async {
      await useCompactPhone(tester);
      ledger.createAccount(
        name: 'Visa',
        type: TrackedAccountType.creditCard,
        openingBalanceMinor: 100,
      );
      await pumpScreen(tester);
      await tapText(tester, 'Visa');

      expect(find.byTooltip('Set as favorite'), findsNothing);
    });

    testWidgets('an archived account has no favorite star', (tester) async {
      await useCompactPhone(tester);
      final id = addAccountDirectly();
      ledger.archiveAccount(id);
      await pumpScreen(tester);
      await tapText(tester, 'Show archived accounts (1)');
      await tapText(tester, 'Bank');

      expect(find.byTooltip('Set as favorite'), findsNothing);
    });

    testWidgets('a favorite keeps a long name from overflowing', (
      tester,
    ) async {
      await useCompactPhone(tester);
      final id = addAccountDirectly(
        name: 'A very long favorite account name that keeps going',
        opening: 999999999,
      );
      ledger.setFavorite(id);
      await pumpScreen(tester);
      expect(tester.takeException(), isNull);

      await pumpScreen(tester, textScale: 2);
      expect(tester.takeException(), isNull);
    });

    testWidgets('features the first account and lists the rest', (
      tester,
    ) async {
      await useCompactPhone(tester);
      addAccountDirectly(name: 'Alpha', opening: 100);
      addAccountDirectly(name: 'Beta', opening: 200);
      addAccountDirectly(name: 'Gamma', opening: 300);
      await pumpScreen(tester);

      bool isRaised(String name) => tester
          .widgetList<Material>(
            find.ancestor(of: find.text(name), matching: find.byType(Material)),
          )
          .any((m) => m.color == TungaColors.card);
      expect(isRaised('Alpha'), isTrue);
      expect(isRaised('Beta'), isFalse);
      expect(
        tester.getTopLeft(find.text('Alpha')).dy,
        lessThan(tester.getTopLeft(find.text('Beta')).dy),
      );

      await tapText(tester, 'Alpha');
      expect(find.text('Balance'), findsNothing);
    });

    testWidgets('never draws a chart without trend data', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);

      expect(find.text('BALANCES BY CURRENCY'), findsOneWidget);
      expect(find.textContaining('this month'), findsNothing);
    });

    testWidgets('three accounts fit at large text on a compact phone', (
      tester,
    ) async {
      await useCompactPhone(tester);
      addAccountDirectly(name: 'A long first account', opening: 999999999);
      addAccountDirectly(name: 'A long second account', opening: 999999999);
      addAccountDirectly(name: 'A long third account', opening: 999999999);
      await pumpScreen(tester, textScale: 2);

      expect(tester.takeException(), isNull);
    });

    testWidgets('shows the total per currency, kept separate', (tester) async {
      final semantics = tester.ensureSemantics();
      await useCompactPhone(tester);
      addAccountDirectly();
      ledger.createAccount(
        name: 'Dollars',
        type: TrackedAccountType.cash,
        currency: 'USD',
        openingBalanceMinor: 1250,
      );
      await pumpScreen(tester);

      expect(find.text('RWF'), findsOneWidget);
      expect(find.text('500,000'), findsOneWidget);
      expect(find.text('USD'), findsOneWidget);
      expect(find.text('12.50'), findsOneWidget);
      expect(find.text('RWF 500,000'), findsOneWidget);
      expect(find.text('USD 12.50'), findsOneWidget);
      expect(find.bySemanticsLabel('RWF 500,000'), findsOneWidget);
      expect(find.bySemanticsLabel('USD 12.50'), findsOneWidget);
      semantics.dispose();
    });

    for (final scale in [1.0, 2.0]) {
      testWidgets(
        'all currency totals stay readable in dark mode at scale $scale',
        (tester) async {
          await useCompactPhone(tester);
          TungaColors.use(darkPalette);
          addTearDown(() => TungaColors.use(lightPalette));
          for (final currency in supportedCurrencies) {
            ledger.createAccount(
              name: '${currency.code} cash',
              type: TrackedAccountType.cash,
              currency: currency.code,
              openingBalanceMinor: currency.code == 'RWF' ? -999999999999 : 0,
            );
          }
          await pumpScreen(tester, textScale: scale);
          expect(tester.takeException(), isNull);
          for (final entry in ledger.totalBalance().entries) {
            await tester.scrollUntilVisible(
              find.text(entry.key),
              200,
              scrollable: find.byType(Scrollable).first,
            );
            await tester.pumpAndSettle();
            expect(
              find.text(formatAmount(entry.value, entry.key)),
              findsWidgets,
            );
            expect(tester.takeException(), isNull);
          }
        },
      );
    }

    testWidgets('lines amounts up on the right edge', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);

      // A 360 wide screen, less the 22 gutter and 14 of row padding.
      final right = tester.getTopRight(find.text('RWF 500,000').last).dx;
      expect(right, moreOrLessEquals(324, epsilon: 2));

      await tapText(tester, 'Bank');
      final history = tester.getTopRight(find.text('+RWF 500,000')).dx;
      // Activity rows run to the 22 gutter.
      expect(history, moreOrLessEquals(338, epsilon: 2));
    });

    testWidgets('doesn\'t overflow at large text on a compact phone', (
      tester,
    ) async {
      await useCompactPhone(tester);
      ledger.createAccount(
        name: 'A rather long savings account name',
        type: TrackedAccountType.savings,
        institution: 'An institution with a long name',
        openingBalanceMinor: 999999999999,
      );
      await pumpScreen(tester, textScale: 2);

      expect(tester.takeException(), isNull);
    });
  });

  group('account detail', () {
    for (final toMtn in [false, true]) {
      testWidgets(
        'editing provider updates payment eligibility, toMtn=$toMtn',
        (tester) async {
          await useCompactPhone(tester);
          final id = ledger.createAccount(
            name: 'My wallet',
            type: TrackedAccountType.mobileWallet,
            institution: toMtn ? 'Airtel Money' : 'MTN MoMo',
            fundingProvider: toMtn ? null : 'MTN MoMo',
            openingBalanceMinor: 100000,
          );
          await pumpScreen(tester);
          await tapText(tester, 'My wallet');
          await tapText(tester, 'Edit');
          await choose(tester, 'Provider', toMtn ? 'MTN MoMo' : 'Airtel Money');
          await tapText(tester, 'Save changes');

          final account = ledger.account(id);
          expect(account.institution, toMtn ? 'MTN MoMo' : 'Airtel Money');
          expect(account.fundingProvider, toMtn ? 'MTN MoMo' : 'Airtel Money');
          expect(account.balanceMinor, 100000);
          expect(
            find.text(
              toMtn ? 'Pays through MTN MoMo' : 'Pays through Airtel Money',
            ),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('changing the type shows on the badge', (tester) async {
      await useCompactPhone(tester);
      final id = addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');
      expect(find.text('Current'), findsOneWidget);

      await tapText(tester, 'Edit');
      await tester.tap(dropdownField('Account type'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(MenuItemButton, 'Credit card'), findsNothing);
      await tester.tap(
        find.widgetWithText(MenuItemButton, 'Savings bank account').last,
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'Save changes');

      expect(ledger.account(id).type, TrackedAccountType.savings);
      expect(ledger.account(id).balanceMinor, 500000);
      expect(find.text('Savings'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a wallet turned into a bank asks for its bank', (
      tester,
    ) async {
      await useCompactPhone(tester);
      final id = ledger.createAccount(
        name: 'My wallet',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 100000,
      );
      await pumpScreen(tester);
      await tapText(tester, 'My wallet');
      await tapText(tester, 'Edit');
      await choose(tester, 'Account type', 'Current bank account');
      await tapText(tester, 'Save changes');

      expect(find.text('Choose a provider.'), findsOneWidget);
      expect(ledger.account(id).type, TrackedAccountType.mobileWallet);

      await choose(tester, 'Provider', 'Bank of Kigali');
      await tapText(tester, 'Save changes');

      final account = ledger.account(id);
      expect(account.type, TrackedAccountType.bank);
      expect(account.institution, 'Bank of Kigali');
      expect(account.fundingProvider, 'Bank of Kigali');
    });

    testWidgets('a credit card\'s type stays fixed', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly(name: 'Card', type: TrackedAccountType.creditCard);
      await pumpScreen(tester);
      await tapText(tester, 'Card');
      expect(find.text('Credit card'), findsOneWidget);
      await tapText(tester, 'Edit');

      expect(dropdownField('Account type'), findsNothing);
      expect(find.text('Credit card · RWF'), findsOneWidget);
    });

    testWidgets('labels the balance as tracked and shows history', (
      tester,
    ) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');

      expect(find.text('Balance'), findsNothing);
      expect(find.text('Opening balance'), findsOneWidget);
      expect(find.text('+RWF 500,000'), findsOneWidget);
    });

    testWidgets('says a bank account is tracking only', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');

      expect(find.text('Tracking only'), findsOneWidget);
    });

    testWidgets('says a wallet can send money from Pay', (tester) async {
      await useCompactPhone(tester);
      ledger.createAccount(
        openingBalanceMinor: 0,
        name: 'MoMo',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
      );
      await pumpScreen(tester);
      await tapText(tester, 'MoMo');

      expect(find.text('Pays through MTN MoMo'), findsOneWidget);
    });

    testWidgets('edits details without changing the balance', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');

      await tester.tap(find.text('Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Opening balance'), findsNothing);

      await enter(tester, 'Account name', 'Main bank');
      await enter(tester, 'Last 4 digits (optional)', '4321');
      await tapText(tester, 'Save changes');

      expect(find.text('Main bank'), findsOneWidget);
      expect(find.text('Test Bank •• 4321'), findsOneWidget);
      expect(ledger.accounts().single.balanceMinor, 500000);
    });

    testWidgets('adjusts to the actual balance through the ledger', (
      tester,
    ) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');
      await tapText(tester, 'Reconcile');

      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        '500,000',
      );

      await tester.enterText(find.byType(TextFormField), '497,000');
      await tapText(tester, 'Save');

      expect(ledger.accounts().single.balanceMinor, 497000);
      expect(find.text('Balance adjustment'), findsOneWidget);
      expect(find.text('−RWF 3,000'), findsOneWidget);
      expect(find.text('+RWF 500,000'), findsOneWidget);
      expect(ledger.integrityProblems(), isEmpty);
    });

    testWidgets('an unchanged adjustment records nothing', (tester) async {
      await useCompactPhone(tester);
      final id = addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');
      await tapText(tester, 'Reconcile');
      await tapText(tester, 'Save');

      expect(ledger.activityOf(id), hasLength(1));
    });
  });

  group('archiving', () {
    testWidgets('warns that the balance leaves the total', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');
      await tapText(tester, 'Archive account');

      expect(
        find.text('RWF 500,000 will leave your total balance.'),
        findsOneWidget,
      );
    });

    testWidgets('cancelling keeps the account active', (tester) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      await pumpScreen(tester);
      await tapText(tester, 'Bank');
      await tapText(tester, 'Archive account');
      await tapText(tester, 'Cancel');

      expect(ledger.accounts(), hasLength(1));
    });

    testWidgets('removes it from net worth, keeps it, and restores it', (
      tester,
    ) async {
      await useCompactPhone(tester);
      addAccountDirectly();
      addAccountDirectly(name: 'Other', opening: 100000);
      await pumpScreen(tester);
      await tapText(tester, 'Bank');
      await tapText(tester, 'Archive account');
      await tapText(tester, 'Archive');

      expect(find.text('Archived'), findsWidgets);
      expect(find.text('Reconcile'), findsNothing);
      expect(find.text('500,000'), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(ledger.netWorth(), {'RWF': 100000});
      expect(find.text('Bank'), findsNothing);
      expect(find.text('Show archived accounts (1)'), findsOneWidget);

      await tapText(tester, 'Show archived accounts (1)');
      await tapText(tester, 'Bank');
      await tapText(tester, 'Unarchive account');

      expect(ledger.netWorth(), {'RWF': 600000});
      expect(find.byTooltip('More actions'), findsOneWidget);
    });
  });
}
