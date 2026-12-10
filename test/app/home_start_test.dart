import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/app/home_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/sms_history.dart';
import 'package:tunga/profile/message_settings_screen.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_message_source.dart';
import '../support/test_database.dart';

class _Shown implements BalancePrivacyStore {
  @override
  Future<bool> isHidden() async => false;

  @override
  Future<void> setHidden(bool isHidden) async {}
}

/// Home before there are accounts, and while texts are still importing.
void main() {
  late TestDatabase database;
  late Ledger ledger;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
  });

  tearDown(() => database.dispose());

  Future<void> pump(
    WidgetTester tester, {
    SmsHistoryController? history,
  }) async {
    tester.view.physicalSize = const Size(360, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final home = HomeScreen(
      ledger: ledger,
      payments: PaymentOrchestrator(database.db, ledger, RailRegistry([])),
      onSendMoney: () {},
      onSendTo: (_) {},
      onPay: () {},
      onScanQr: () {},
      onAirtime: () {},
      onProfile: () {},
      onViewActivities: () {},
      privacyStore: _Shown(),
      messages: FakeMessageSource(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 1400),
            disableAnimations: true,
          ),
          child: history == null
              ? home
              : SmsHistoryScope(notifier: history, child: home),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('finding accounts without SMS access goes to allow it', (
    tester,
  ) async {
    await pump(tester);

    await tester.tap(find.text('Find accounts from SMS'));
    await tester.pumpAndSettle();
    expect(find.byType(MessageSettingsScreen), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(
      find.text(
        'No accounts found in your texts yet. You can add one yourself.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('while texts import, totals say they\'re not final yet', (
    tester,
  ) async {
    ledger.createAccount(
      name: 'MoMo',
      type: TrackedAccountType.mobileWallet,
      openingBalanceMinor: 5000,
    );
    final history = SmsHistoryController()
      ..isRunning = true
      ..total = 1200
      ..done = 300;
    addTearDown(history.dispose);
    await pump(tester, history: history);

    expect(find.text('NET WORTH'), findsOneWidget);
    expect(
      find.text(
        'Still importing your texts: 300 of 1,200. Totals will change until '
        'it\'s done.',
      ),
      findsOneWidget,
    );

    // Something recorded meanwhile shows once it's done.
    ledger.createAccount(
      name: 'Cash',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 1000,
    );
    history
      ..isRunning = false
      ..notifyListeners();
    await tester.pumpAndSettle();

    expect(find.textContaining('Still importing'), findsNothing);
    expect(find.text('6,000'), findsOneWidget);
  });

  testWidgets('every account can be swiped to, not only the first five', (
    tester,
  ) async {
    for (final letter in 'ABCDEFGHIJKL'.split('')) {
      ledger.createAccount(
        name: 'Account $letter',
        type: TrackedAccountType.bank,
        openingBalanceMinor: 1000,
      );
    }
    await pump(tester);
    final first = ledger.accounts().first.name;
    final last = ledger.accounts().last.name;

    for (var swipe = 0; swipe < 11; swipe++) {
      await tester.drag(
        find.text(swipe == 0 ? first : ledger.accounts()[swipe].name).first,
        const Offset(-300, 0),
      );
      await tester.pumpAndSettle();
    }

    expect(tester.takeException(), isNull);
    expect(find.text(last), findsOneWidget);
    expect(find.text(first), findsNothing);
  });
}
