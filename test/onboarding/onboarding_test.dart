import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/backup/backup_screen.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/onboarding/onboarding_screen.dart';
import 'package:tunga/payments/message_senders.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/provider_messages.dart';
import 'package:tunga/payments/sms_history.dart';
import 'package:tunga/security/app_lock.dart';
import 'package:tunga/theme/tunga_theme.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_message_source.dart';
import '../support/test_database.dart';

class FakeOnboardingStore implements OnboardingStore {
  FakeOnboardingStore({this.done = false, this.restored = false});

  bool done;
  bool restored;
  Object? readError;

  @override
  Future<bool> isDone() async {
    final error = readError;
    if (error != null) throw error;
    return done;
  }

  @override
  Future<void> markDone() async => done = true;

  @override
  Future<bool> wasRestored() async => restored;

  @override
  Future<void> markRestored() async => restored = true;
}

void main() {
  late TestDatabase database;
  late Ledger ledger;
  late FakeDeviceAuth auth;
  late FakeAppLockStore lockStore;
  late AppLock appLock;
  late FakeOnboardingStore store;
  late FakeMessageSource messages;

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(database.db);
    auth = FakeDeviceAuth();
    lockStore = FakeAppLockStore();
    appLock = AppLock(auth: auth, store: lockStore);
    store = FakeOnboardingStore();
    messages = FakeMessageSource();
  });

  tearDown(() => database.dispose());

  /// Still by default: the rings move for as long as a step shows, so the
  /// screen would never settle.
  Future<void> pump(
    WidgetTester tester, {
    double textScale = 1,
    bool still = true,
    bool settle = true,
    SmsHistoryController? history,
  }) async {
    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: still),
              child: SmsHistoryScope(
                notifier: history ?? SmsHistoryController(),
                child: OnboardingGate(
                  ledger: ledger,
                  appLock: appLock,
                  store: store,
                  messages: messages,
                  child: const Text('The app'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, String label) async {
    final target = find.text(label).hitTestable();
    await tester.ensureVisible(find.text(label).last);
    await tester.pumpAndSettle();
    await tester.tap(
      target.evaluate().isEmpty ? find.text(label).last : target,
    );
    await tester.pumpAndSettle();
  }

  /// Through the three intro pages to the first step.
  Future<void> pastIntro(WidgetTester tester) async {
    await tap(tester, 'Get started');
    await tap(tester, 'Next');
    await tap(tester, 'Set up tunga');
  }

  const sendersTitle = 'Choose who\ntunga can read.';
  const lockTitle = 'Lock it to you.';

  testWidgets('the first open shows what tunga does, a page at a time', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('All your money,\nin one place.'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
    expect(find.text('The app'), findsNothing);

    await tap(tester, 'Get started');
    expect(find.text('It tracks itself.'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);

    await tap(tester, 'Next');
    expect(find.text('See where it goes.'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('It tracks itself.'), findsOneWidget);
    expect(store.done, isFalse);
  });

  testWidgets('the pages can be swiped', (tester) async {
    await pump(tester);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.text('It tracks itself.'), findsOneWidget);
  });

  testWidgets('Skip goes straight to the first step', (tester) async {
    await pump(tester);

    await tap(tester, 'Skip');

    expect(find.text(sendersTitle), findsOneWidget);
    expect(find.text('STEP 1 OF 2'), findsOneWidget);
  });

  testWidgets('allowing saves the chosen senders and asks for SMS access', (
    tester,
  ) async {
    await pump(tester);
    await pastIntro(tester);

    // Bank of Kigali off; MTN MoMo stays on.
    await tester.ensureVisible(find.byType(Switch).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).last);
    await tester.pumpAndSettle();
    await tap(tester, 'Allow message access');

    expect(messages.senders, {
      MessageSender.mMoney: true,
      MessageSender.momo: true,
      MessageSender.bk: false,
      MessageSender.bkBank: false,
      MessageSender.bkCard: false,
    });
    expect(messages.smsRequests, 1);
    // Allowed, so notification access isn't needed.
    expect(messages.opens, 0);
    expect(find.text(lockTitle), findsOneWidget);
    expect(find.text('STEP 2 OF 2'), findsOneWidget);
  });

  /// Three made-up MoMo texts that show one wallet, read by a fresh history.
  SmsHistoryController walletHistory() {
    // Made up, in MTN's format.
    messages.history = [
      for (final (amount, balance, id) in [
        (1000, 11000, '31750000001'),
        (2000, 13000, '31750000002'),
        (3000, 16000, '31750000003'),
      ])
        SmsText(
          sender: 'M-Money',
          body:
              'You have received $amount RWF from TEST PERSON (*********915) '
              'at 2026-10-0${id.substring(10)} 10:00:00. Balance:$balance RWF. '
              'FT Id: $id.',
          receivedAt: DateTime.parse('2026-10-0${id.substring(10)}T10:00:00Z'),
        ),
    ];
    return SmsHistoryController()..attach(
      inbox: messages,
      importer: SmsHistoryImport(
        ledger: ledger,
        payments: PaymentOrchestrator(
          database.db,
          ledger,
          const RailRegistry([]),
        ),
        now: () => DateTime.utc(2026, 11, 6),
      ),
    );
  }

  testWidgets('accounts found in the texts can be added during setup', (
    tester,
  ) async {
    final history = walletHistory();
    addTearDown(history.dispose);
    await pump(tester, history: history);
    await pastIntro(tester);
    await tap(tester, 'Allow message access');

    expect(find.text('We found\nyour accounts.'), findsOneWidget);
    expect(find.text('RWF 16,000 · as of Oct 3'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Wallet');
    await tap(tester, 'Add 1 account');
    await tester.runAsync(() async {
      while (history.isRunning) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();

    expect(find.text(lockTitle), findsOneWidget);
    final wallet = ledger.accounts().single;
    expect(wallet.name, 'Wallet');
    expect(ledger.balanceOf(wallet.id), 16000);
  });

  /// Through setup with SMS access, adding the wallet found in the texts,
  /// and the import finished, to the fingerprint step.
  Future<SmsHistoryController> throughSetupWithTexts(
    WidgetTester tester,
  ) async {
    final history = walletHistory();
    addTearDown(history.dispose);
    await pump(tester, history: history);
    await pastIntro(tester);
    await tap(tester, 'Allow message access');
    await tester.enterText(find.byType(TextField), 'Wallet');
    await tap(tester, 'Add 1 account');
    await tester.runAsync(() async {
      while (history.isRunning) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();
    return history;
  }

  const readyTitle = 'You\'re ready to\nstart using tunga.';

  testWidgets('with texts, Getting ready shows before the app', (tester) async {
    await throughSetupWithTexts(tester);
    await tap(tester, 'Not now');

    expect(find.text(readyTitle), findsOneWidget);
    expect(
      find.text(
        'Let\'s put a few things together, then you\'ll jump right in.',
      ),
      findsOneWidget,
    );
    expect(find.text('The app'), findsNothing);
    expect(store.done, isTrue);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text(readyTitle), findsNothing);
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('Start now leaves Getting ready straight away', (tester) async {
    await throughSetupWithTexts(tester);
    await tap(tester, 'Not now');
    expect(find.text(readyTitle), findsOneWidget);

    await tap(tester, 'Start now');
    expect(find.text('The app'), findsOneWidget);
    // Its timer runs out without leaving twice.
    await tester.pump(const Duration(seconds: 3));
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('without texts, the app opens straight after setup', (
    tester,
  ) async {
    await pump(tester);
    await pastIntro(tester);
    await tap(tester, 'Not now');
    await tap(tester, 'Not now');

    expect(find.text(readyTitle), findsNothing);
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('without SMS access, notification access is offered instead', (
    tester,
  ) async {
    messages.smsAnswer = SmsAccess.denied;
    await pump(tester);
    await pastIntro(tester);

    await tap(tester, 'Allow message access');

    expect(messages.smsRequests, 1);
    expect(messages.opens, 1);
    expect(find.text(lockTitle), findsOneWidget);
  });

  testWidgets('with every sender off, there\'s nothing to allow', (
    tester,
  ) async {
    await pump(tester);
    await pastIntro(tester);

    for (final toggle in find.byType(Switch).evaluate().toList()) {
      await tester.ensureVisible(find.byWidget(toggle.widget));
      await tester.pumpAndSettle();
      await tester.tap(find.byWidget(toggle.widget));
      await tester.pumpAndSettle();
    }

    final allow = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Allow message access'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(allow.onPressed, isNull);
  });

  testWidgets('a problem saving senders stays on the step', (tester) async {
    messages.failSave = true;
    await pump(tester);
    await pastIntro(tester);

    await tap(tester, 'Allow message access');

    expect(find.text('Couldn\'t save that. Try again.'), findsOneWidget);
    expect(find.text(sendersTitle), findsOneWidget);
    expect(messages.opens, 0);
  });

  testWidgets('both steps done opens the app, with a lock', (tester) async {
    await pump(tester);
    await pastIntro(tester);

    await tap(tester, 'Allow message access');
    await tap(tester, 'Turn on fingerprint');

    expect(appLock.isEnabled, isTrue);
    expect(lockStore.enabled, isTrue);
    expect(find.text('The app'), findsOneWidget);
    expect(store.done, isTrue);
  });

  testWidgets('both steps can be put off', (tester) async {
    await pump(tester);
    await pastIntro(tester);

    await tap(tester, 'Not now');
    expect(messages.senders.values, everyElement(isFalse));
    expect(messages.opens, 0);
    expect(find.text(lockTitle), findsOneWidget);

    await tap(tester, 'Not now');
    expect(appLock.isEnabled, isFalse);
    expect(auth.asked, 0);
    expect(find.text('The app'), findsOneWidget);
    expect(store.done, isTrue);
  });

  testWidgets('back from a step returns to the one before', (tester) async {
    await pump(tester);
    await pastIntro(tester);
    await tap(tester, 'Not now');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text(sendersTitle), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('See where it goes.'), findsOneWidget);
  });

  testWidgets('with no fingerprint on the phone, it says so and can skip', (
    tester,
  ) async {
    auth.fingerprint = false;
    await pump(tester);
    await pastIntro(tester);
    await tap(tester, 'Not now');

    await tap(tester, 'Turn on fingerprint');

    expect(find.textContaining('Add a fingerprint'), findsOneWidget);
    expect(find.text(lockTitle), findsOneWidget);
    expect(appLock.isEnabled, isFalse);

    ScaffoldMessenger.of(tester.element(find.text(lockTitle)))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tap(tester, 'Not now');
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('refusing the fingerprint stays on the step', (tester) async {
    auth.result = DeviceAuthResult.refused;
    await pump(tester);
    await pastIntro(tester);
    await tap(tester, 'Not now');

    await tap(tester, 'Turn on fingerprint');

    expect(find.text(lockTitle), findsOneWidget);
    expect(appLock.isEnabled, isFalse);
  });

  testWidgets('it doesn\'t show again once finished', (tester) async {
    store.done = true;
    await pump(tester);

    expect(find.text('The app'), findsOneWidget);
    expect(find.text('Get started'), findsNothing);
  });

  testWidgets('someone who already has accounts never sees it', (tester) async {
    ledger.createAccount(
      name: 'Bank',
      type: TrackedAccountType.bank,
      institution: 'BK',
      openingBalanceMinor: 0,
    );
    await pump(tester);

    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('the intro offers restoring a backup instead', (tester) async {
    await pump(tester);

    await tap(tester, 'Restore from a backup');

    expect(find.byType(BackupScreen), findsOneWidget);
    expect(find.text('Choose backup file'), findsOneWidget);
    expect(find.text('Save backup'), findsNothing);
    expect(store.done, isFalse);
  });

  testWidgets('after a restore, setup carries on from the messages', (
    tester,
  ) async {
    // The restored accounts, and texts that would otherwise offer them.
    ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      openingBalanceMinor: 0,
    );
    store.restored = true;
    final history = walletHistory();
    addTearDown(history.dispose);
    await pump(tester, history: history);

    expect(find.text(sendersTitle), findsOneWidget);
    await tap(tester, 'Allow message access');

    expect(find.text('We found\nyour accounts.'), findsNothing);
    expect(find.text(lockTitle), findsOneWidget);
    expect(ledger.accounts(), hasLength(1));
  });

  testWidgets('a storage problem doesn\'t stand in the way', (tester) async {
    store.readError = Exception('storage');
    await pump(tester);

    expect(find.text('The app'), findsOneWidget);
  });

  double opacityOf(WidgetTester tester, String text) => tester
      .widget<Opacity>(
        find
            .ancestor(of: find.text(text), matching: find.byType(Opacity))
            .first,
      )
      .opacity;

  testWidgets('each picture plays in, and the rings keep moving', (
    tester,
  ) async {
    await pump(tester, still: false, settle: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // The accounts arrive one after another.
    expect(opacityOf(tester, 'Cash'), lessThan(1));

    await tester.pumpAndSettle();
    expect(opacityOf(tester, 'Cash'), 1);
    expect(find.text('754,602'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(sendersTitle), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isTrue);

    // Gone, so nothing is left running.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with less motion asked for, everything shows as it ends', (
    tester,
  ) async {
    await pump(tester, settle: false);
    await tester.pump();

    expect(opacityOf(tester, 'Cash'), 1);
    expect(find.text('754,602'), findsOneWidget);

    await tap(tester, 'Skip');
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('every screen fits a compact phone at large text', (
    tester,
  ) async {
    await pump(tester, textScale: 2);
    expect(tester.takeException(), isNull);

    await tap(tester, 'Get started');
    expect(tester.takeException(), isNull);
    await tap(tester, 'Next');
    expect(tester.takeException(), isNull);
    await tap(tester, 'Set up tunga');
    expect(find.text(sendersTitle), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tap(tester, 'Not now');
    expect(find.text(lockTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Getting ready fits a compact phone at large text', (
    tester,
  ) async {
    final history = walletHistory();
    addTearDown(history.dispose);
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery.withClampedTextScaling(
          minScaleFactor: 2,
          maxScaleFactor: 2,
          child: Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: true),
              child: GettingReadyScreen(
                ledger: ledger,
                history: history,
                onDone: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text(readyTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 3));
  });
}
