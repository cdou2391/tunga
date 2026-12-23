import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/beneficiaries/beneficiary_detail_screen.dart';
import 'package:tunga/beneficiaries/beneficiary_types.dart';
import 'package:tunga/accounts/accounts_screen.dart' show TungaBackButton;
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/payment_status.dart';
import 'package:tunga/payments/rails/ussd_rail.dart';
import 'package:tunga/payments/send_channel.dart';
import 'package:tunga/payments/send_money_screen.dart';
import 'package:tunga/profile/user_profile.dart';
import 'package:tunga/theme/tunga_theme.dart';
import 'package:tunga/widgets/provider_logo.dart';
import 'package:tunga/transactions/activity_labels.dart';

import '../support/fake_profile_store.dart';
import '../support/test_database.dart';

class _FakeDialer implements UssdDialer {
  bool opens = true;
  final List<String> opened = [];

  @override
  Future<bool> open(String code) async {
    opened.add(code);
    return opens;
  }
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late String wallet;
  late _FakeDialer dialer;
  late PaymentOrchestrator payments;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    wallet = ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 100000,
    );
    dialer = _FakeDialer();
    payments = PaymentOrchestrator(
      database.db,
      ledger,
      RailRegistry([UssdRail(dialer)]),
    );
  });

  tearDown(() => database.dispose());

  Future<void> pump(
    WidgetTester tester, {
    Widget? screen,
    double textScale = 1,
    double height = 1000,
  }) async {
    tester.view.physicalSize = Size(360, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: screen ?? SendMoneyScreen(ledger: ledger, payments: payments),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(ValueKey('keypad-$digit')));
      await tester.pump();
    }
  }

  Future<void> pressKey(WidgetTester tester, String key) async {
    await tester.tap(find.byKey(ValueKey('keypad-$key')));
    await tester.pumpAndSettle();
  }

  const payType = ValueKey('payment-type-Pay');
  const comingSoon = 'Paying from this account is coming soon.';

  Future<void> tapButton(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.text(label));
    await tester.pumpAndSettle();
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  /// The review's button, which names what's paid.
  Future<void> tapPay(WidgetTester tester) async {
    final button = find.textContaining('Pay RWF');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
  }

  /// The keypad's arrow, which goes on to review.
  Future<void> tapNext(WidgetTester tester) async {
    final next = find.byKey(const ValueKey('keypad-next'));
    await tester.ensureVisible(next);
    await tester.pumpAndSettle();
    await tester.tap(next);
    await tester.pumpAndSettle();
  }

  Future<void> chooseCategory(WidgetTester tester, String name) async {
    if (find.text(name).evaluate().isEmpty) {
      await tapButton(tester, 'More');
    }
    await tapButton(tester, name);
  }

  Future<void> fillIn(
    WidgetTester tester, {
    String number = '0728123456',
    String amount = '5000',
  }) async {
    await press(tester, number);
    await press(tester, amount);
    await tapNext(tester);
  }

  String? selectedChannel(WidgetTester tester) {
    for (final channel in SendChannel.values) {
      final isSelected = find.ancestor(
        of: find.text(channel.labelFor(null)),
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected == true,
        ),
      );
      if (isSelected.evaluate().isNotEmpty) return channel.labelFor(null);
    }
    return null;
  }

  Future<void> throughToResult(WidgetTester tester) async {
    await pump(tester);
    await fillIn(tester);
    await tapPay(tester);
  }

  group('the Pay screen', () {
    testWidgets('never opens the phone\'s keyboard', (tester) async {
      await pump(tester);

      expect(find.byType(EditableText), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);

      await press(tester, '0788');
      await tester.tap(find.byKey(const ValueKey('recipient-body')));
      await tester.pumpAndSettle();

      expect(find.byType(EditableText), findsNothing);
      expect(tester.testTextInput.isVisible, isFalse);
    });

    testWidgets('the saved beneficiaries button is only an icon', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Saved'), findsNothing);
      expect(find.byTooltip('Saved beneficiaries'), findsOneWidget);
      expect(find.byIcon(Icons.people_outline), findsOneWidget);
    });

    testWidgets('has the mockup\'s parts', (tester) async {
      await pump(tester);

      expect(find.text('Pay'), findsNWidgets(2));
      expect(find.text('AMOUNT'), findsOneWidget);
      for (final chip in ['5,000', '10,000', '25,000', '50,000']) {
        expect(find.text(chip), findsOneWidget);
      }
      expect(find.text('FROM'), findsOneWidget);
      expect(find.text('TO'), findsOneWidget);
      expect(find.text('More'), findsOneWidget);
      expect(find.text('MoMo'), findsOneWidget);
      expect(find.text('RWF 100,000'), findsOneWidget);
      for (var digit = 0; digit <= 9; digit++) {
        expect(find.byKey(ValueKey('keypad-$digit')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('keypad-delete')), findsOneWidget);
      expect(find.byKey(const ValueKey('keypad-next')), findsOneWidget);
      // The keypad's arrow goes on, so there's no Continue as well.
      expect(find.text('Continue'), findsNothing);
    });

    testWidgets('the keypad types the number, then the amount', (tester) async {
      await pump(tester);

      await press(tester, '0728123');
      expect(find.text('0728 123'), findsOneWidget);

      await press(tester, '456');
      expect(find.text('0728 123 456'), findsOneWidget);

      // A complete number moves on by itself.
      await press(tester, '1500');
      expect(find.text('0728 123 456'), findsOneWidget);
      expect(find.text('1,500'), findsOneWidget);
    });

    testWidgets('delete goes back through the amount to the number', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, '0728123456');
      await press(tester, '15');

      for (var i = 0; i < 4; i++) {
        await pressKey(tester, 'delete');
      }

      expect(find.text('0728 123 45'), findsOneWidget);
    });

    testWidgets('an amount can\'t start with zero or grow without end', (
      tester,
    ) async {
      await pump(tester);
      await press(tester, '0728123456');

      await press(tester, '005');
      await press(tester, '1234567890123');

      expect(find.text('512,345,678'), findsOneWidget);
    });

    testWidgets('a suggested amount fills in and highlights', (tester) async {
      await pump(tester);
      await press(tester, '0728123456');

      await tester.tap(find.text('25,000'));
      await tester.pumpAndSettle();

      // Once on the chip, and once as the amount.
      expect(find.text('25,000'), findsNWidgets(2));
      expect(
        find.ancestor(
          of: find.text('25,000').last,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.selected == true,
          ),
        ),
        findsOneWidget,
      );

      await tapNext(tester);
      expect(find.textContaining('*182*1*2*0728123456*25000#'), findsOneWidget);
    });

    testWidgets('next moves from the number to the amount, then continues', (
      tester,
    ) async {
      await pump(tester);

      await press(tester, '0728');
      await pressKey(tester, 'next');
      expect(
        find.text('Enter a phone number, merchant code or account number.'),
        findsOneWidget,
      );

      await press(tester, '123456');
      expect(
        find.text('Enter a phone number, merchant code or account number.'),
        findsNothing,
      );
      await press(tester, '5000');
      await pressKey(tester, 'next');

      expect(find.text('Review payment'), findsOneWidget);
    });

    testWidgets('refuses more than the balance', (tester) async {
      await pump(tester);
      await fillIn(tester, amount: '100001');

      expect(
        find.text('More than the balance of RWF 100,000.'),
        findsOneWidget,
      );
      expect(find.text('Review payment'), findsNothing);
    });

    testWidgets('refuses the whole balance when the fee does not fit', (
      tester,
    ) async {
      await pump(tester);
      await fillIn(tester, amount: '100000');

      expect(
        find.textContaining("fee, that's more than the balance"),
        findsOneWidget,
      );
      expect(find.text('Review payment'), findsNothing);
    });

    testWidgets('allows an amount and fee that fit the balance', (
      tester,
    ) async {
      await pump(tester);
      await fillIn(tester, amount: '90000');

      expect(find.textContaining('more than the balance'), findsNothing);
      expect(find.text('Review payment'), findsOneWidget);
    });

    testWidgets('refuses an invalid number or no amount', (tester) async {
      await pump(tester);

      await press(tester, '0712');
      await tapNext(tester);
      expect(
        find.text('Enter a phone number, merchant code or account number.'),
        findsOneWidget,
      );
      expect(find.text('Review payment'), findsNothing);

      // A complete number moves on to the amount, which can't be empty.
      for (var i = 0; i < 5; i++) {
        await pressKey(tester, 'delete');
      }
      await press(tester, '0788123456');
      await tapNext(tester);
      expect(find.text('Enter an amount above zero.'), findsOneWidget);
      expect(find.text('Review payment'), findsNothing);
    });

    testWidgets('choosing between wallets uses the one chosen', (tester) async {
      final second = ledger.createAccount(
        name: 'Second',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 7000,
      );
      await pump(tester);

      await tester.tap(find.byIcon(Icons.keyboard_arrow_down));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Second').last);
      await tester.pumpAndSettle();

      expect(find.text('RWF 7,000'), findsOneWidget);

      await fillIn(tester, amount: '1000');
      await tapPay(tester);
      await tapButton(tester, 'Yes, it went through');

      expect(ledger.balanceOf(second), 5980);
    });

    testWidgets(
      'a key taps lightly, a refused one buzzes, a payment starts firmly',
      (tester) async {
        final taps = <Object?>[];
        final pulses = <String>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        const haptics = MethodChannel('tech.corecrest.tunga/haptics');
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'HapticFeedback.vibrate') taps.add(call.arguments);
          return null;
        });
        messenger.setMockMethodCallHandler(haptics, (call) async {
          pulses.add(call.method);
          return true;
        });
        addTearDown(() {
          messenger.setMockMethodCallHandler(SystemChannels.platform, null);
          messenger.setMockMethodCallHandler(haptics, null);
        });
        await pump(tester);
        await press(tester, '07');
        expect(taps, [
          'HapticFeedbackType.lightImpact',
          'HapticFeedbackType.lightImpact',
        ]);

        await press(tester, '28123456');
        expect(pulses, isEmpty);
        // The number is complete and the amount can't start with zero.
        await press(tester, '0');
        expect(pulses, ['keyRefused']);
        await press(tester, '5000');
        await tapNext(tester);
        expect(pulses, ['keyRefused']);

        await tapPay(tester);
        expect(pulses, ['keyRefused', 'paymentStarted']);
      },
    );

    testWidgets('fits a compact phone', (tester) async {
      await pump(tester, height: 780);

      expect(tester.takeException(), isNull);
      expect(
        tester.getBottomLeft(find.byKey(const ValueKey('keypad-next'))).dy,
        lessThanOrEqualTo(780),
      );
    });
  });

  group('an account that can\'t pay', () {
    late String bank;

    setUp(() {
      bank = ledger.createAccount(
        name: 'Salary',
        type: TrackedAccountType.bank,
        institution: 'BPR Bank',
        openingBalanceMinor: 7000,
      );
    });

    Widget fromSalary() => SendMoneyScreen(
      ledger: ledger,
      payments: payments,
      sourceAccountId: bank,
    );

    testWidgets('isn\'t offered to pay from', (tester) async {
      ledger.createAccount(
        name: 'Airtel',
        type: TrackedAccountType.mobileWallet,
        institution: 'Airtel Money',
        fundingProvider: 'Airtel Money',
        openingBalanceMinor: 5000,
      );
      await pump(tester);

      expect(find.text('MoMo'), findsOneWidget);
      expect(find.text(comingSoon), findsNothing);

      await tapButton(tester, 'MoMo');

      expect(find.text('Airtel'), findsOneWidget);
      expect(find.text('Salary'), findsNothing);
    });

    testWidgets('with no other account that can pay, there\'s no choice', (
      tester,
    ) async {
      await pump(tester);

      await tester.tap(find.text('MoMo'));
      await tester.pumpAndSettle();

      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('opened from it, blocks everything but choosing another', (
      tester,
    ) async {
      await pump(tester, screen: fromSalary());

      expect(find.text('Salary'), findsOneWidget);
      expect(find.text('RWF 7,000'), findsOneWidget);
      expect(find.text(comingSoon), findsOneWidget);

      await tester.tap(
        find.byKey(const ValueKey('keypad-1')),
        warnIfMissed: false,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Pay RWF'), findsNothing);

      await tapButton(tester, 'Salary');
      await tester.tap(find.text('MoMo').last);
      await tester.pumpAndSettle();

      expect(find.text(comingSoon), findsNothing);
      await press(tester, '0728');
      expect(find.text('0728'), findsOneWidget);
    });

    testWidgets('with only such accounts, Pay still opens, blocked', (
      tester,
    ) async {
      database.db.execute(
        'UPDATE tracked_accounts SET archived_at = ? '
        'WHERE ledger_account_id = ?',
        ['2026-11-05T00:00:00.000Z', wallet],
      );
      await pump(tester);

      expect(find.text('Salary'), findsOneWidget);
      expect(find.text(comingSoon), findsOneWidget);
      expect(ledger.accounts(), hasLength(1));
      expect(ledger.accounts().single.id, bank);
    });

    testWidgets('shows its logo', (tester) async {
      await pump(tester);
      expect(find.byType(ProviderLogo), findsOneWidget);
    });
  });

  group('one box, from MoMo', () {
    testWidgets('takes a number, a code or an account, with nothing to pick', (
      tester,
    ) async {
      await pump(tester);

      expect(find.text('Send money'), findsOneWidget);
      expect(find.byKey(payType), findsOneWidget);
      expect(find.text('Momo'), findsNothing);
      expect(find.text('eKash'), findsNothing);
      expect(find.text('Number, code or account'), findsOneWidget);
    });

    Future<void> send(
      WidgetTester tester,
      String typed, {
      required String route,
      required String code,
      bool waitsForNext = false,
    }) async {
      await pump(tester);
      await press(tester, typed);
      expect(find.text(route), findsOneWidget);
      if (waitsForNext) await pressKey(tester, 'next');
      await press(tester, '5000');
      await tapNext(tester);
      expect(find.textContaining(code), findsOneWidget);
      await tapPay(tester);
      expect(dialer.opened, [code]);
    }

    testWidgets('an MTN number goes through Momo', (tester) async {
      await send(
        tester,
        '0788123456',
        route: 'MTN number · Momo',
        code: '*182*1*1*0788123456*5000#',
      );
    });

    testWidgets('an Airtel number goes through eKash', (tester) async {
      await send(
        tester,
        '0728123456',
        route: 'Airtel number · eKash',
        code: '*182*1*2*0728123456*5000#',
      );
    });

    testWidgets('a short code pays a merchant', (tester) async {
      await send(
        tester,
        '000123',
        route: 'Merchant code · MoMo Pay',
        code: '*182*8*1*000123*5000#',
        waitsForNext: true,
      );
    });

    testWidgets('a long number goes to a bank account through eKash', (
      tester,
    ) async {
      await send(
        tester,
        '4001234567890',
        route: 'Bank account · eKash',
        code: '*182*1*2*4001234567890*5000#',
        waitsForNext: true,
      );
    });

    testWidgets('a number cut short says it is a phone number', (tester) async {
      await pump(tester);
      await press(tester, '07881234');
      await pressKey(tester, 'next');

      expect(
        find.text('Enter a phone number, merchant code or account number.'),
        findsOneWidget,
      );
      expect(find.text('Review payment'), findsNothing);
    });
  });

  group('Momo and eKash, from Airtel Money', () {
    late String airtel;

    setUp(() {
      airtel = ledger.createAccount(
        name: 'My wallet',
        type: TrackedAccountType.mobileWallet,
        institution: 'Airtel Money',
        fundingProvider: 'Airtel Money',
        openingBalanceMinor: 20000,
      );
    });

    Future<void> pumpAirtel(WidgetTester tester) => pump(
      tester,
      screen: SendMoneyScreen(
        ledger: ledger,
        payments: payments,
        sourceAccountId: airtel,
      ),
    );

    bool isSelected(String label) => find
        .ancestor(
          of: find.text(label),
          matching: find.byWidgetPredicate(
            (w) => w is Semantics && w.properties.selected == true,
          ),
        )
        .evaluate()
        .isNotEmpty;

    testWidgets('the choices are Airtel and eKash, Airtel first', (
      tester,
    ) async {
      await pumpAirtel(tester);

      expect(find.text('Momo'), findsNothing);
      expect(isSelected('Airtel'), isTrue);
    });

    testWidgets('a complete number picks the channel that reaches it', (
      tester,
    ) async {
      await pumpAirtel(tester);
      await press(tester, '0788123456');
      expect(isSelected('eKash'), isTrue);
      await press(tester, '1000');
      await tapNext(tester);
      expect(find.text('Review payment'), findsOneWidget);
    });

    testWidgets('an MTN number can\'t go through Airtel', (tester) async {
      await pumpAirtel(tester);
      await press(tester, '0788123456');
      await press(tester, '1000');

      await tester.tap(find.text('Airtel'));
      await tester.pumpAndSettle();
      await tapNext(tester);
      final mismatch = SendChannel.momo.mismatchFor('Airtel Money');
      expect(find.text(mismatch), findsOneWidget);

      await tester.tap(find.text('eKash'));
      await tester.pumpAndSettle();
      expect(find.text(mismatch), findsNothing);
      await tapNext(tester);
      expect(find.text('Review payment'), findsOneWidget);
    });

    testWidgets('an Airtel number can\'t go through eKash', (tester) async {
      await pumpAirtel(tester);
      await press(tester, '0728123456');
      await press(tester, '1000');

      await tester.tap(find.text('eKash'));
      await tester.pumpAndSettle();
      await tapNext(tester);
      expect(
        find.text(SendChannel.ekash.mismatchFor('Airtel Money')),
        findsOneWidget,
      );
      expect(find.text('Review payment'), findsNothing);
    });
  });

  group('Pay', () {
    testWidgets('types a merchant code, and dials it', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();

      expect(find.text('Momo'), findsNothing);
      expect(find.text('Merchant'), findsOneWidget);
      expect(selectedChannel(tester), isNull);
      expect(find.text('MERCHANT CODE'), findsOneWidget);
      expect(find.text('Enter code'), findsOneWidget);

      await press(tester, '000123');
      expect(find.text('000123'), findsOneWidget);
      await pressKey(tester, 'next');
      await press(tester, '500');
      await tapNext(tester);

      expect(find.textContaining('*182*8*1*000123*500#'), findsOneWidget);

      await tapPay(tester);

      expect(dialer.opened, ['*182*8*1*000123*500#']);
      expect(find.text('Merchant code'), findsOneWidget);
    });

    testWidgets('needs a code', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();
      await pressKey(tester, 'next');

      expect(
        find.text('Enter the merchant code, using digits only.'),
        findsOneWidget,
      );
    });

    testWidgets('a swipe switches to Pay and back, as the tabs do', (
      tester,
    ) async {
      await pump(tester);
      await tester.fling(
        find.text('Number, code or account'),
        const Offset(-200, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text('Enter code'), findsOneWidget);

      // Another swipe the same way stays on Pay.
      await tester.fling(find.text('Enter code'), const Offset(-200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Enter code'), findsOneWidget);

      await tester.fling(find.text('Enter code'), const Offset(200, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('Number, code or account'), findsOneWidget);
    });

    testWidgets('a short slow drag springs back; past halfway it goes', (
      tester,
    ) async {
      await pump(tester);
      final to = find.text('Number, code or account');

      await tester.timedDrag(
        to,
        const Offset(-100, 0),
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(to, findsOneWidget);
      expect(find.text('Enter code'), findsNothing);

      await tester.timedDrag(
        to,
        const Offset(-250, 0),
        const Duration(seconds: 2),
      );
      await tester.pumpAndSettle();
      expect(find.text('Enter code'), findsOneWidget);
    });

    testWidgets('mid-swipe both show, while the amount and keypad stay', (
      tester,
    ) async {
      await pump(tester);
      final keypad = find.byKey(const ValueKey('keypad-5'));
      final keypadAt = tester.getTopLeft(keypad);
      final amountAt = tester.getTopLeft(find.text('AMOUNT'));
      final toAt = tester.getTopLeft(find.text('Number, code or account'));
      const highlight = ValueKey('payment-type-highlight');
      final highlightAt = tester.getTopLeft(find.byKey(highlight)).dx;

      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Number, code or account')),
      );
      await gesture.moveBy(const Offset(-40, 0));
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump();

      // Send money follows the finger once the drag has begun, with Pay
      // coming in beside it.
      expect(
        tester.getTopLeft(find.text('Number, code or account')).dx,
        moreOrLessEquals(toAt.dx - 100, epsilon: 1),
      );
      expect(find.text('Enter code'), findsOneWidget);
      // The tab highlight slides along, partway towards Pay.
      final highlightNow = tester.getTopLeft(find.byKey(highlight)).dx;
      expect(highlightNow, greaterThan(highlightAt + 10));
      expect(highlightNow, lessThan(tester.getTopLeft(find.byKey(payType)).dx));
      expect(tester.getTopLeft(keypad), keypadAt);
      expect(tester.getTopLeft(find.text('AMOUNT')).dx, amountAt.dx);

      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('going back to Send money drops the code', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();
      await press(tester, '12345');

      await tapButton(tester, 'Send money');

      expect(find.text('12345'), findsNothing);
      expect(find.text('Number, code or account'), findsOneWidget);
    });

    testWidgets('fits a compact phone', (tester) async {
      await pump(tester, height: 780);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
    });
  });

  group("a category's budget", () {
    void transportBudget(int limit, {int spent = 0}) {
      ledger.budgets.create(
        name: 'Getting around',
        currency: 'RWF',
        amountMinor: limit,
        categoryIds: ['category:transport'],
      );
      if (spent > 0) {
        ledger.recordManualPayment(
          accountId: wallet,
          amountMinor: spent,
          categoryId: 'category:transport',
          counterpartyName: 'Test Moto',
          occurredAt: DateTime.now(),
          idempotencyKey: 'moto',
        );
      }
    }

    testWidgets('says gently when it is already over', (tester) async {
      transportBudget(10000, spent: 12000);
      await pump(tester);
      await chooseCategory(tester, 'Transport');

      expect(
        find.text('Getting around is RWF 2,000 over budget this month'),
        findsOneWidget,
      );
    });

    testWidgets('says when this payment takes it over', (tester) async {
      transportBudget(10000, spent: 8000);
      await pump(tester);
      await press(tester, '0728123456');
      await press(tester, '3000');
      await chooseCategory(tester, 'Transport');

      expect(
        find.text('This takes Getting around RWF 1,000 over budget'),
        findsOneWidget,
      );

      // Within the limit, it says nothing, and the payment goes on.
      await pressKey(tester, 'delete');
      await pressKey(tester, 'delete');
      await pressKey(tester, 'delete');
      await pressKey(tester, 'delete');
      await press(tester, '2000');
      expect(find.textContaining('over budget'), findsNothing);
      await tapNext(tester);
      expect(find.text('Review payment'), findsOneWidget);
    });

    testWidgets('never stops the payment', (tester) async {
      transportBudget(10000, spent: 12000);
      await pump(tester);
      await press(tester, '0728123456');
      await press(tester, '5000');
      await chooseCategory(tester, 'Transport');
      await tapNext(tester);

      expect(find.text('Review payment'), findsOneWidget);
    });
  });

  group('pasting into the recipient', () {
    const body = ValueKey('recipient-body');
    late int clipboardReads;

    void setClipboard(WidgetTester tester, String? text) {
      clipboardReads = 0;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method != 'Clipboard.getData') return null;
          clipboardReads++;
          return text == null ? null : {'text': text};
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
    }

    Future<void> paste(WidgetTester tester) async {
      await tester.longPress(find.byKey(body));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Paste'));
      await tester.pumpAndSettle();
    }

    for (final (label, pasted) in [
      ('as typed', '0788123456'),
      ('with spaces', '0788 123 456'),
      ('with a country code', '+250 788 123 456'),
      ('with dashes and space around it', ' 250-788-123-456\n'),
    ]) {
      testWidgets('a number $label fills in and moves to the amount', (
        tester,
      ) async {
        setClipboard(tester, pasted);
        await pump(tester);

        await paste(tester);

        expect(find.text('0788 123 456'), findsOneWidget);
        await press(tester, '5000');
        expect(find.text('5,000'), findsWidgets);
      });
    }

    testWidgets('it picks the channel that reaches the number', (tester) async {
      setClipboard(tester, '0728123456');
      await pump(tester);

      await paste(tester);

      expect(find.text('Airtel number · eKash'), findsOneWidget);
    });

    testWidgets('a pasted number pays like a typed one', (tester) async {
      setClipboard(tester, '+250788123456');
      await pump(tester);
      await paste(tester);

      await press(tester, '5000');
      await tapNext(tester);
      await tapPay(tester);

      expect(dialer.opened.single, contains('0788123456'));
    });

    testWidgets('anything else explains itself and changes nothing', (
      tester,
    ) async {
      setClipboard(tester, 'not a number');
      await pump(tester);
      await press(tester, '0788');

      await paste(tester);

      expect(
        find.text('Enter a phone number, merchant code or account number.'),
        findsOneWidget,
      );
      expect(find.text('0788'), findsOneWidget);
    });

    testWidgets('an empty clipboard explains itself too', (tester) async {
      setClipboard(tester, null);
      await pump(tester);

      await paste(tester);

      expect(
        find.text('Enter a phone number, merchant code or account number.'),
        findsOneWidget,
      );
    });

    testWidgets('it takes a merchant code under Pay', (tester) async {
      setClipboard(tester, '12 34-56');
      await pump(tester);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();

      await paste(tester);

      expect(find.text('123456'), findsOneWidget);
    });

    testWidgets('Pay refuses what isn\'t a merchant code', (tester) async {
      setClipboard(tester, 'ABC123');
      await pump(tester);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();

      await paste(tester);

      expect(
        find.text('Enter the merchant code, using digits only.'),
        findsOneWidget,
      );
    });

    testWidgets('it replaces a chosen beneficiary', (tester) async {
      final annette = ledger.beneficiaries.add(
        name: 'Annette Mukamana',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788999999',
      );
      setClipboard(tester, '0788123456');
      await pump(
        tester,
        screen: SendMoneyScreen(
          ledger: ledger,
          payments: payments,
          beneficiary: ledger.beneficiaries.byId(annette),
        ),
      );
      expect(find.text('Annette Mukamana'), findsOneWidget);

      await paste(tester);

      expect(find.text('Annette Mukamana'), findsNothing);
      expect(find.text('0788 123 456'), findsOneWidget);
    });

    testWidgets('the clipboard isn\'t read until Paste is chosen', (
      tester,
    ) async {
      setClipboard(tester, '0788123456');
      await pump(tester);

      await tester.longPress(find.byKey(body));
      await tester.pumpAndSettle();
      expect(clipboardReads, 0);

      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(clipboardReads, 0);
      expect(find.text('0788 123 456'), findsNothing);
    });
  });

  group('buying airtime', () {
    Future<void> openAirtime(WidgetTester tester) async {
      await pump(tester);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Airtime'));
      await tester.pumpAndSettle();
    }

    testWidgets('is under Pay, beside Merchant', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();

      expect(find.text('Merchant'), findsOneWidget);
      expect(find.text('Airtime'), findsOneWidget);
      expect(find.text('For me'), findsNothing);
    });

    testWidgets('for yourself needs no number, and dials its code', (
      tester,
    ) async {
      await openAirtime(tester);
      expect(find.text('YOUR NUMBER'), findsOneWidget);
      expect(find.text('Not added yet'), findsOneWidget);
      expect(find.text('500'), findsOneWidget);

      await press(tester, '1000');
      await tapNext(tester);
      expect(find.textContaining('Your number'), findsWidgets);
      await tapPay(tester);

      expect(dialer.opened.single, '*182*2*1*1*1*1000#');
    });

    group('your number for your own airtime', () {
      late FakeProfileStore profiles;

      Future<void> open(WidgetTester tester) async {
        await pump(
          tester,
          screen: SendMoneyScreen(
            ledger: ledger,
            payments: payments,
            profileStore: profiles,
          ),
        );
        await tester.tap(find.byKey(payType));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Airtime'));
        await tester.pumpAndSettle();
      }

      setUp(() {
        profiles = FakeProfileStore()
          ..profile = const UserProfile(
            name: 'Test Person',
            phone: '250788123456',
          );
      });

      testWidgets('is filled in from the profile', (tester) async {
        await open(tester);

        expect(find.text('YOUR NUMBER'), findsOneWidget);
        expect(find.text('0788 123 456'), findsOneWidget);
      });

      testWidgets('can\'t be changed, and the keypad types the amount', (
        tester,
      ) async {
        await open(tester);

        await tester.tap(find.byKey(const ValueKey('recipient-body')));
        await tester.pumpAndSettle();
        await press(tester, '1000');

        expect(find.text('0788 123 456'), findsOneWidget);
        expect(find.text('1,000'), findsWidgets);
        expect(find.byTooltip('Saved beneficiaries'), findsNothing);
      });

      testWidgets('still dials the code for your own number', (tester) async {
        await open(tester);

        await press(tester, '1000');
        await tapNext(tester);
        await tapPay(tester);

        expect(dialer.opened.single, '*182*2*1*1*1*1000#');
      });

      testWidgets('someone else starts empty, and back shows yours again', (
        tester,
      ) async {
        await open(tester);

        await tester.tap(find.text('Someone else'));
        await tester.pumpAndSettle();
        expect(find.text('TO'), findsOneWidget);
        expect(find.text('07X XXX XXXX'), findsOneWidget);

        await tester.tap(find.text('For me'));
        await tester.pumpAndSettle();
        expect(find.text('0788 123 456'), findsOneWidget);
      });

      testWidgets('with no profile, it still works', (tester) async {
        profiles.profile = null;
        await open(tester);

        expect(find.text('Not added yet'), findsOneWidget);

        await press(tester, '1000');
        await tapNext(tester);
        await tapPay(tester);

        expect(dialer.opened.single, '*182*2*1*1*1*1000#');
      });

      testWidgets('a problem reading the profile still works', (tester) async {
        profiles.failsToRead = true;
        await open(tester);

        expect(find.text('Not added yet'), findsOneWidget);
      });
    });

    testWidgets('for someone else asks for their number', (tester) async {
      await openAirtime(tester);
      await tester.tap(find.text('Someone else'));
      await tester.pumpAndSettle();

      await press(tester, '0788123456');
      await press(tester, '500');
      await tapNext(tester);
      await tapPay(tester);

      expect(dialer.opened.single, '*182*2*1*1*2*500*0788123456#');
    });

    testWidgets('for someone else needs a complete number', (tester) async {
      await openAirtime(tester);
      await tester.tap(find.text('Someone else'));
      await tester.pumpAndSettle();

      await press(tester, '0788');
      await tapNext(tester);

      expect(dialer.opened, isEmpty);
      expect(
        find.text('Enter a Rwandan mobile number, such as 0788 123 456.'),
        findsOneWidget,
      );
    });

    testWidgets('a saved person\'s number can be used', (tester) async {
      ledger.beneficiaries.add(
        name: 'Annette Mukamana',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788123456',
      );
      await openAirtime(tester);
      await tester.tap(find.text('Someone else'));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Saved beneficiaries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annette Mukamana').last);
      await tester.pumpAndSettle();
      await press(tester, '500');
      await tapNext(tester);
      await tapPay(tester);

      expect(dialer.opened.single, '*182*2*1*1*2*500*0788123456#');
    });

    testWidgets('it\'s recorded under airtime once confirmed', (tester) async {
      await openAirtime(tester);
      await press(tester, '1000');
      await tapNext(tester);
      await tapPay(tester);
      final before = ledger.balanceOf(wallet);
      await tapButton(tester, 'Yes, it went through');

      final item = ledger.activities(accountId: wallet).first;
      expect(item.counterpartyName, 'Airtime');
      expect(item.counterpartyIdentifier, isNull);
      expect(item.categoryName, 'Airtime and internet');
      expect(ledger.balanceOf(wallet), before - 1000);
    });

    testWidgets('going back to Merchant asks for a code again', (tester) async {
      await openAirtime(tester);

      await tester.tap(find.text('Merchant'));
      await tester.pumpAndSettle();

      expect(find.text('For me'), findsNothing);
      expect(find.text('Enter code'), findsOneWidget);
    });

    testWidgets('a beneficiary can\'t be saved with it', (tester) async {
      expect(
        DestinationKind.forBeneficiaries,
        isNot(contains(DestinationKind.airtime)),
      );
    });

    testWidgets('fits a compact phone at large text', (tester) async {
      await pump(tester, textScale: 2);
      await tester.tap(find.byKey(payType));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('the review screen', () {
    testWidgets('shows the details and what will be dialled', (tester) async {
      await pump(tester);

      await fillIn(tester);

      expect(find.text('Review payment'), findsOneWidget);
      expect(find.byType(TungaBackButton), findsOneWidget);
      expect(find.text('YOU\'RE SENDING'), findsOneWidget);
      expect(find.text('5,000'), findsOneWidget);
      expect(find.text('+250 728 123 456'), findsOneWidget);
      expect(find.text('Airtel Money'), findsOneWidget);
      expect(find.text('MoMo'), findsOneWidget);
      expect(find.text('RWF 100,000 now'), findsOneWidget);
      expect(find.text('RWF 94,980 after'), findsOneWidget);
      expect(find.text('via eKash · USSD'), findsOneWidget);
      expect(
        find.text('Your phone will dial *182*1*2*0728123456*5000#.'),
        findsOneWidget,
      );
      expect(find.text('Uncategorized'), findsOneWidget);
      expect(find.text('Edit'), findsOneWidget);
      // MTN charges a flat 20 to send to another provider.
      expect(find.text('RWF 20'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('RWF 5,020'), findsOneWidget);
      expect(find.text('Pay RWF 5,020'), findsOneWidget);
      expect(find.text('Not known'), findsNothing);
      // Nothing is saved or dialled until the person confirms.
      expect(dialer.opened, isEmpty);
      expect(database.db.select('SELECT 1 FROM payment_intents'), isEmpty);
    });

    testWidgets('a saved beneficiary shows with their initials', (
      tester,
    ) async {
      ledger.beneficiaries.add(
        name: 'Annette Mukamana',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788123456',
      );
      await pump(tester);
      await tester.tap(find.byTooltip('Saved beneficiaries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annette Mukamana'));
      await tester.pumpAndSettle();
      await press(tester, '5000');
      await tapNext(tester);

      expect(find.text('AM'), findsOneWidget);
      expect(find.text('Annette Mukamana'), findsOneWidget);
      expect(find.text('MTN MoMo · +250 788 123 456'), findsOneWidget);
    });

    testWidgets('the category can be changed before paying', (tester) async {
      await pump(tester);
      await fillIn(tester);

      await tester.tap(find.text('Uncategorized'));
      await tester.pumpAndSettle();
      expect(find.text('Change category'), findsOneWidget);
      await tester.tap(find.text('Education'));
      await tester.pumpAndSettle();

      expect(find.text('Education'), findsOneWidget);
      expect(find.text('Uncategorized'), findsNothing);
      await tapPay(tester);
      expect(
        database.db
            .select('SELECT category_id FROM payment_intents')
            .single['category_id'],
        'category:education',
      );
    });

    testWidgets('a category changed on review stays on going back', (
      tester,
    ) async {
      await pump(tester);
      await fillIn(tester);
      await tester.tap(find.text('Uncategorized'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Education'));
      await tester.pumpAndSettle();

      await tapButton(tester, 'Edit');
      await tapNext(tester);

      expect(find.text('Review payment'), findsOneWidget);
      expect(find.text('Education'), findsOneWidget);
    });

    testWidgets('edit details goes back with everything kept', (tester) async {
      await pump(tester);
      await fillIn(tester);

      await tapButton(tester, 'Edit');

      expect(find.text('Pay'), findsNWidgets(2));
      expect(find.text('0728 123 456'), findsOneWidget);
      expect(database.db.select('SELECT 1 FROM payment_intents'), isEmpty);
    });

    testWidgets('going back keeps what was typed and saves nothing', (
      tester,
    ) async {
      await pump(tester);
      await fillIn(tester);

      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('0728 123 456'), findsOneWidget);
      // Once on the chip, and once as the amount.
      expect(find.text('5,000'), findsNWidgets(2));
      expect(database.db.select('SELECT 1 FROM payment_intents'), isEmpty);
    });

    testWidgets('From comes just before the destination', (tester) async {
      await pump(tester);

      final from = tester.getTopLeft(find.text('FROM')).dy;
      expect(from, greaterThan(tester.getTopLeft(find.byKey(payType)).dy));
      expect(from, lessThan(tester.getTopLeft(find.text('TO')).dy));
    });

    group('category pills', () {
      bool isChosen(WidgetTester tester, String label) {
        final chip = tester.widget<Material>(
          find
              .ancestor(of: find.text(label), matching: find.byType(Material))
              .first,
        );
        return (chip.shape! as StadiumBorder).side.color == TungaColors.primary;
      }

      testWidgets('are text only, and start with none chosen', (tester) async {
        await pump(tester);

        // Only the channel above is marked chosen.
        final first = ledger.categories(LedgerAccountKind.expense).first.name;
        expect(find.text(first), findsOneWidget);
        expect(isChosen(tester, first), isFalse);
        expect(
          find.descendant(
            of: find.ancestor(
              of: find.text(first),
              matching: find.byType(InkWell),
            ),
            matching: find.byType(Icon),
          ),
          findsNothing,
        );
        expect(find.text('Uncategorized'), findsNothing);
        expect(find.text('More'), findsOneWidget);
        expect(find.byType(DropdownMenu<String>), findsNothing);
      });

      testWidgets('show at least five, with More at the end', (tester) async {
        await pump(tester);

        final pills = find
            .descendant(
              of: find.byType(Wrap).last,
              matching: find.byType(Material),
            )
            .evaluate()
            .map((pill) => tester.getRect(find.byWidget(pill.widget)))
            .toList();
        // Five categories, then More.
        expect(pills.length, greaterThanOrEqualTo(6));
        final more = tester.getRect(find.text('More'));
        expect(pills.last.contains(more.center), isTrue);
      });

      testWidgets('More shows the rest, and Less hides them', (tester) async {
        await pump(tester);
        final all = ledger.categories(LedgerAccountKind.expense);
        final hiddenBefore = all
            .where((c) => c.name != 'Uncategorized')
            .where((c) => find.text(c.name).evaluate().isEmpty)
            .toList();
        expect(hiddenBefore, isNotEmpty);

        await tapButton(tester, 'More');

        for (final category in hiddenBefore) {
          expect(find.text(category.name), findsOneWidget);
        }
        expect(find.text('More'), findsNothing);

        await tapButton(tester, 'Less');

        expect(find.text(hiddenBefore.first.name), findsNothing);
        expect(find.text('More'), findsOneWidget);
      });

      testWidgets('More scrolls the rest into view above the keypad', (
        tester,
      ) async {
        await pump(tester, height: 780);

        await tester.scrollUntilVisible(
          find.text('More'),
          100,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('More'));
        await tester.pumpAndSettle();

        final less = tester.getRect(find.text('Less'));
        final keypad = tester.getTopLeft(
          find.byKey(const ValueKey('keypad-1')),
        );
        expect(less.bottom, lessThanOrEqualTo(keypad.dy));
      });

      testWidgets('the most used this past month come first', (tester) async {
        final byName = ledger
            .categories(LedgerAccountKind.expense)
            .where((c) => c.name != 'Uncategorized')
            .toList();
        final often = byName.last;
        final once = byName[byName.length - 2];
        final now = DateTime.now();
        var key = 0;
        void spend(String categoryId, {int daysAgo = 1}) =>
            ledger.recordManualPayment(
              accountId: wallet,
              amountMinor: 100,
              categoryId: categoryId,
              idempotencyKey: 'use-${key++}',
              occurredAt: now.subtract(Duration(days: daysAgo)),
            );
        spend(often.id);
        spend(often.id);
        spend(once.id);
        // Too long ago to count.
        for (var i = 0; i < 3; i++) {
          spend(byName[1].id, daysAgo: 40);
        }
        await pump(tester);

        // The most used is in the first row.
        expect(find.text(often.name), findsOneWidget);
        await tapButton(tester, 'More');

        final pills = [
          for (final text
              in find
                  .descendant(
                    of: find.byType(Wrap).last,
                    matching: find.byType(Text),
                  )
                  .evaluate())
            (text.widget as Text).data,
        ];
        expect(pills.take(3), [often.name, once.name, byName.first.name]);
        expect(ledger.categoryUse(), {often.id: 2, once.id: 1});
      });

      testWidgets('choosing one outlines it in the accent', (tester) async {
        await pump(tester);
        final name = ledger.categories(LedgerAccountKind.expense).first.name;

        await tapButton(tester, name);

        expect(isChosen(tester, name), isTrue);
      });

      testWidgets('only one can be chosen', (tester) async {
        await pump(tester);
        final names = ledger
            .categories(LedgerAccountKind.expense)
            .map((c) => c.name)
            .toList();

        await chooseCategory(tester, names[0]);
        await chooseCategory(tester, names[1]);

        expect(isChosen(tester, names[0]), isFalse);
        expect(isChosen(tester, names[1]), isTrue);
      });

      testWidgets('tapping the chosen one clears it', (tester) async {
        await pump(tester);
        final name = ledger.categories(LedgerAccountKind.expense).first.name;

        await tapButton(tester, name);
        await tapButton(tester, name);
        await fillIn(tester);
        await tapPay(tester);
        await tapButton(tester, 'Yes, it went through');

        expect(
          ledger.activities(accountId: wallet).first.categoryName,
          'Uncategorized',
        );
      });

      testWidgets('a hidden choice still shows after Less', (tester) async {
        await pump(tester);
        final hidden = ledger
            .categories(LedgerAccountKind.expense)
            .where((c) => c.name != 'Uncategorized')
            .lastWhere((c) => find.text(c.name).evaluate().isEmpty)
            .name;

        await tapButton(tester, 'More');
        await tapButton(tester, hidden);
        await tapButton(tester, 'Less');

        expect(isChosen(tester, hidden), isTrue);
      });

      testWidgets('fits a compact phone at large text', (tester) async {
        await pump(tester, textScale: 2);

        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('the chosen category is what gets recorded', (tester) async {
      await pump(tester);

      await chooseCategory(tester, 'Transport');
      await fillIn(tester);

      // The review shows it, with no way to change it there.
      expect(find.text('Transport'), findsOneWidget);
      expect(find.byIcon(Icons.directions_car_outlined), findsOneWidget);
      await tapPay(tester);
      await tapButton(tester, 'Yes, it went through');

      expect(
        ledger.activities(accountId: wallet).first.categoryName,
        'Transport',
      );
    });

    testWidgets(
      'review shows custom icons and rejects a newly archived category',
      (tester) async {
        final id = ledger.createCategory(
          name: 'Trips',
          kind: LedgerAccountKind.expense,
          iconKey: 'travel',
        );
        await pump(tester);
        await chooseCategory(tester, 'Trips');
        await fillIn(tester);
        expect(find.byIcon(Icons.flight_outlined), findsOneWidget);
        ledger.archiveCategory(id);
        await tapPay(tester);
        expect(find.text('Trips (archived)'), findsOneWidget);
        expect(find.textContaining('archived category'), findsOneWidget);
        expect(dialer.opened, isEmpty);
        expect(ledger.balanceOf(wallet), 100000);
        expect(database.db.select('SELECT * FROM payment_intents'), isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('after dialling', () {
    testWidgets('confirming dials once and doesn\'t claim success', (
      tester,
    ) async {
      await throughToResult(tester);

      expect(dialer.opened, ['*182*1*2*0728123456*5000#']);
      expect(find.text('Did the payment go through?'), findsOneWidget);
      expect(find.textContaining('RNG-'), findsOneWidget);
      expect(ledger.balanceOf(wallet), 100000);
    });

    testWidgets('saying it went through records it once', (tester) async {
      await throughToResult(tester);

      await tapButton(tester, 'Yes, it went through');

      expect(find.text('Payment recorded'), findsOneWidget);
      expect(find.byKey(const ValueKey('done-badge')), findsOneWidget);
      expect(find.text('Yes, it went through'), findsNothing);
      expect(ledger.balanceOf(wallet), 94980);
      final item = ledger.activities(accountId: wallet).first;
      expect(item.evidence, TransactionEvidence.userReported);
      expect(item.origin, TransactionOrigin.initiated);
      expect(item.counterpartyIdentifier, '250728123456');
      // With no saved name, the number is what identifies the payment.
      expect(itemTitle(item), '+250 728 123 456');
      expect(find.text(item.reference), findsOneWidget);
    });

    testWidgets('saying it failed or was cancelled changes nothing', (
      tester,
    ) async {
      await throughToResult(tester);

      await tapButton(tester, 'I cancelled it');

      expect(find.text('Payment cancelled'), findsOneWidget);
      expect(ledger.balanceOf(wallet), 100000);
      expect(find.text('Dial again'), findsNothing);
    });

    testWidgets('a wrong answer can be corrected after asking', (tester) async {
      await throughToResult(tester);
      await tapButton(tester, 'No, it failed');
      expect(ledger.balanceOf(wallet), 100000);

      await tapButton(tester, 'It did go through');
      expect(find.text('Record it as paid?'), findsOneWidget);
      expect(find.textContaining('RWF 5,020'), findsOneWidget);
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(ledger.balanceOf(wallet), 100000);
      expect(find.text('It didn\'t go through'), findsOneWidget);

      await tapButton(tester, 'It did go through');
      await tester.tap(find.text('Record it'));
      await tester.pumpAndSettle();

      expect(find.text('Payment recorded'), findsOneWidget);
      expect(find.text('It did go through'), findsNothing);
      expect(ledger.balanceOf(wallet), 94980);
    });

    testWidgets('a cancelled answer can be corrected too', (tester) async {
      await throughToResult(tester);
      await tapButton(tester, 'I cancelled it');

      await tapButton(tester, 'It did go through');
      await tester.tap(find.text('Record it'));
      await tester.pumpAndSettle();

      expect(find.text('Payment recorded'), findsOneWidget);
      expect(ledger.balanceOf(wallet), 94980);
    });

    testWidgets('dialling again after a report warns about paying twice', (
      tester,
    ) async {
      await throughToResult(tester);
      await tapButton(tester, 'No, it failed');
      expect(find.text('It didn\'t go through'), findsOneWidget);

      await tapButton(tester, 'Dial again');
      expect(find.textContaining('pay twice'), findsOneWidget);
      await tapButton(tester, 'Go back');
      expect(dialer.opened, hasLength(1));

      await tapButton(tester, 'Dial again');
      await tapButton(tester, 'It didn\'t go, dial again');
      expect(dialer.opened, hasLength(2));
      expect(find.text('Did the payment go through?'), findsOneWidget);
    });

    testWidgets(
      'when the code can\'t open, it can dial again without warning',
      (tester) async {
        dialer.opens = false;
        await throughToResult(tester);

        expect(find.text('It didn\'t go through'), findsOneWidget);
        expect(find.textContaining('Phone permission'), findsOneWidget);

        dialer.opens = true;
        await tapButton(tester, 'Dial again');

        expect(find.textContaining('pay twice'), findsNothing);
        expect(find.text('Did the payment go through?'), findsOneWidget);
      },
    );

    testWidgets('coming back to the app waits for the person', (tester) async {
      await throughToResult(tester);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      expect(
        payments.waiting().single.status,
        PaymentStatus.awaitingConfirmation,
      );
      expect(find.text('Did the payment go through?'), findsOneWidget);
    });

    testWidgets('a waiting payment can be reopened, and the form is clear', (
      tester,
    ) async {
      await throughToResult(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.text('1 payment needs your answer'), findsOneWidget);
      expect(find.text('0728 123 456'), findsNothing);

      await tester.tap(find.text('1 payment needs your answer'));
      await tester.pumpAndSettle();
      await tapButton(tester, 'Yes, it went through');
      await tapButton(tester, 'Done');

      expect(find.textContaining('needs your answer'), findsNothing);
      expect(ledger.balanceOf(wallet), 94980);
    });
  });

  group('from a beneficiary', () {
    late String annette;

    setUp(() {
      annette = ledger.beneficiaries.add(
        name: 'Annette Mukamana',
        partyType: PartyType.person,
        kind: DestinationKind.phone,
        provider: 'MTN MoMo',
        identifier: '0788123456',
      );
    });

    testWidgets('Send money starts with their details', (tester) async {
      await pump(
        tester,
        screen: BeneficiaryDetailScreen(
          ledger: ledger,
          beneficiaryId: annette,
          payments: payments,
        ),
      );

      await tapButton(tester, 'Send money');
      expect(find.text('Pay'), findsNWidgets(2));
      expect(find.text('AM'), findsOneWidget);
      expect(find.text('Annette Mukamana'), findsOneWidget);
      expect(find.text('MTN MoMo • +250 788 123 456'), findsOneWidget);
      expect(find.text('Change'), findsOneWidget);

      // The keypad starts on the amount.
      await press(tester, '2000');
      await tapNext(tester);
      expect(find.textContaining('*182*1*1*0788123456*2000#'), findsOneWidget);
      await tapPay(tester);
      await tapButton(tester, 'Yes, it went through');

      expect(ledger.beneficiaries.recent().single.id, annette);
      final item = ledger.activities(accountId: wallet).first;
      expect(item.counterpartyName, 'Annette Mukamana');
    });

    testWidgets('choosing one fills in, and tapping the card types instead', (
      tester,
    ) async {
      await pump(tester);

      await tester.tap(find.byTooltip('Saved beneficiaries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annette Mukamana'));
      await tester.pumpAndSettle();

      expect(find.text('MTN MoMo • +250 788 123 456'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('recipient-body')));
      await tester.pumpAndSettle();

      expect(find.text('Annette Mukamana'), findsNothing);
      expect(find.text('TO'), findsOneWidget);
      await press(tester, '0728');
      expect(find.text('0728'), findsOneWidget);
    });

    testWidgets('a bank account pays through eKash', (tester) async {
      ledger.beneficiaries.add(
        name: 'Annette',
        partyType: PartyType.person,
        kind: DestinationKind.bankAccount,
        provider: 'BPR Bank',
        identifier: '4012345678',
      );
      await pump(tester);
      await tester.tap(find.byTooltip('Saved beneficiaries'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Annette'));
      await tester.pumpAndSettle();
      expect(find.text('eKash'), findsNothing);

      await press(tester, '5000');
      await tapNext(tester);

      expect(find.text('Review payment'), findsOneWidget);
      expect(find.text('BPR Bank · 4012345678'), findsOneWidget);
      expect(find.text('via eKash · USSD'), findsOneWidget);
      expect(find.textContaining('*182*1*2*4012345678*5000#'), findsOneWidget);
      expect(find.text('RWF 5,020'), findsOneWidget);

      await tapPay(tester);

      expect(dialer.opened, ['*182*1*2*4012345678*5000#']);
      expect(find.text('Account number'), findsOneWidget);
      expect(find.text('4012345678'), findsOneWidget);
    });

    testWidgets('a saved merchant pays through Pay', (tester) async {
      final shop = ledger.beneficiaries.add(
        name: 'Shop',
        partyType: PartyType.business,
        kind: DestinationKind.merchantCode,
        provider: 'MTN MoMo',
        identifier: '12345',
      );
      await pump(
        tester,
        screen: SendMoneyScreen(
          ledger: ledger,
          payments: payments,
          beneficiary: ledger.beneficiaries.byId(shop),
        ),
      );

      await press(tester, '2000');
      await tapNext(tester);

      expect(find.text('Review payment'), findsOneWidget);
      expect(find.textContaining('*182*8*1*12345*2000#'), findsOneWidget);
      // Paying a merchant is free.
      expect(find.text('RWF 0'), findsOneWidget);
      expect(find.text('Not known'), findsNothing);
      expect(find.text('Total'), findsOneWidget);
    });

    testWidgets('picks the category their latest payments agree on', (
      tester,
    ) async {
      for (var day = 1; day <= 3; day++) {
        ledger.recordManualPayment(
          accountId: wallet,
          amountMinor: 1000,
          idempotencyKey: 'before:$day',
          categoryId: 'category:family',
          beneficiaryId: annette,
          occurredAt: DateTime(2026, 11, day),
        );
      }
      await pump(
        tester,
        screen: SendMoneyScreen(
          ledger: ledger,
          payments: payments,
          beneficiary: ledger.beneficiaries.byId(annette),
        ),
      );

      await press(tester, '2000');
      await tapNext(tester);

      expect(find.text('Review payment'), findsOneWidget);
      expect(find.text('Family support'), findsOneWidget);
    });

    testWidgets('without payments, Send money looks unavailable', (
      tester,
    ) async {
      await pump(
        tester,
        screen: BeneficiaryDetailScreen(ledger: ledger, beneficiaryId: annette),
      );

      final send = tester.widget<FilledButton>(find.byType(FilledButton));
      expect(send.onPressed, isNull);
    });
  });

  testWidgets('every step fits a compact phone at large text', (tester) async {
    await pump(tester, textScale: 2, height: 780);
    expect(tester.takeException(), isNull);

    await fillIn(tester);
    expect(tester.takeException(), isNull);

    await tapPay(tester);
    expect(tester.takeException(), isNull);

    await tapButton(tester, 'Yes, it went through');
    expect(tester.takeException(), isNull);
  });
}
