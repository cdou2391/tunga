import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/accounts/account_form_screen.dart';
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
import 'package:tunga/widgets/tunga_dropdown_field.dart';

import '../support/fake_app_lock.dart';
import '../support/fake_message_source.dart';
import '../support/test_database.dart';

class FakeOnboardingStore implements OnboardingStore {
  FakeOnboardingStore({this.done = false, this.restored = false});

  bool done;
  bool restored;
  OnboardingCheckpoint? saved;
  Object? readError;

  @override
  Future<OnboardingCheckpoint?> checkpoint() async => saved;

  @override
  Future<void> saveCheckpoint(OnboardingCheckpoint at) async => saved = at;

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

  testWidgets('the first open shows what tunga does, a page at a time', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('All your money,\nin one place.'), findsOneWidget);
    expect(find.text('Skip'), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
    expect(find.text('The app'), findsNothing);

    await tap(tester, 'Get started');
    expect(find.text('Make payments\nmore easily.'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);

    await tap(tester, 'Next');
    expect(find.text('Know what you\ncan afford.'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Make payments\nmore easily.'), findsOneWidget);
    expect(store.done, isFalse);
  });

  testWidgets('the pages can be swiped', (tester) async {
    await pump(tester);

    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Make payments\nmore easily.'), findsOneWidget);
  });

  /// Through the three intro pages to the setup card.
  Future<void> pastIntro(WidgetTester tester) async {
    await tap(tester, 'Get started');
    await tap(tester, 'Next');
    await tap(tester, 'Set up tunga');
  }

  /// To choosing the senders, for setting up from texts.
  Future<void> toSenders(WidgetTester tester) async {
    await pastIntro(tester);
    await tap(tester, 'Allow');
  }

  const sendersTitle = 'Track your money\nautomatically.';
  const manualTitle = 'Add your first\naccount.';
  const noneFoundTitle = 'No accounts found\nin your texts.';
  const notificationsTitle = 'Use payment\nnotifications instead.';

  /// Whether a row's button can be pressed.
  bool isLive(WidgetTester tester, String label) =>
      tester
          .widget<InkWell>(
            find.ancestor(of: find.text(label), matching: find.byType(InkWell)),
          )
          .onTap !=
      null;

  testWidgets('Skip goes straight to the setup card', (tester) async {
    await pump(tester);

    await tap(tester, 'Skip');

    expect(find.text('Set up tunga'), findsOneWidget);
    expect(find.text('0 of 3 steps done'), findsOneWidget);
    expect(find.text('Read your texts'), findsOneWidget);
  });

  testWidgets('the card lists the steps in order, and asks for nothing yet', (
    tester,
  ) async {
    await pump(tester);
    await pastIntro(tester);

    expect(find.text('Read your texts'), findsOneWidget);
    expect(find.text('Find your accounts'), findsOneWidget);
    expect(find.text('Lock with fingerprint'), findsOneWidget);
    expect(isLive(tester, 'Allow'), isTrue);
    expect(isLive(tester, 'Add'), isFalse);
    expect(isLive(tester, 'Turn on'), isFalse);
    expect(messages.smsRequests, 0);
    expect(messages.opens, 0);
    expect(auth.asked, 0);
  });

  testWidgets('the senders step explains SMS access before asking', (
    tester,
  ) async {
    await pump(tester);
    await toSenders(tester);

    expect(find.text(sendersTitle), findsOneWidget);
    expect(find.text('How tunga uses your SMS'), findsOneWidget);
    expect(
      find.text('Texts from other senders are ignored and never kept.'),
      findsOneWidget,
    );
    expect(find.text('Texts from M-Money and MoMo'), findsOneWidget);
    expect(messages.smsRequests, 0);
  });

  testWidgets('allowing saves the chosen senders and asks for SMS access', (
    tester,
  ) async {
    await pump(tester);
    await toSenders(tester);

    // Bank of Kigali off; MTN MoMo and Airtel Money stay on.
    await tester.ensureVisible(find.byType(Switch).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();
    await tap(tester, 'Allow SMS access');

    expect(messages.senders, {
      MessageSender.mMoney: true,
      MessageSender.momo: true,
      MessageSender.bk: false,
      MessageSender.bkBank: false,
      MessageSender.bkCard: false,
      MessageSender.airtel: true,
      MessageSender.imBank: true,
    });
    expect(messages.smsRequests, 1);
    expect(messages.opens, 0);
    // Back on the card, the texts step done; accounts are found next.
    expect(find.text('1 of 3 steps done'), findsOneWidget);
    expect(find.text('Read your texts'), findsNothing);
    expect(isLive(tester, 'Find'), isTrue);

    // No texts here, so none are found: they can be added by hand.
    await tap(tester, 'Find');
    expect(find.text(noneFoundTitle), findsOneWidget);
    expect(find.text('Use payment notifications instead'), findsNothing);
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

  /// Through setup with SMS access, adding the wallet found in the texts,
  /// and the import finished, back to the card with the fingerprint left.
  Future<SmsHistoryController> throughSetupWithTexts(
    WidgetTester tester,
  ) async {
    final history = walletHistory();
    addTearDown(history.dispose);
    await pump(tester, history: history);
    await toSenders(tester);
    await tap(tester, 'Allow SMS access');
    await tap(tester, 'Find');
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

  testWidgets('accounts found in the texts can be added during setup', (
    tester,
  ) async {
    final history = walletHistory();
    addTearDown(history.dispose);
    await pump(tester, history: history);
    await toSenders(tester);
    await tap(tester, 'Allow SMS access');
    await tap(tester, 'Find');

    expect(find.text('We found\n1 account.'), findsOneWidget);
    expect(find.text('RWF 16,000 · as of Oct 3'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Wallet');
    await tap(tester, 'Add 1 account');
    await tester.runAsync(() async {
      while (history.isRunning) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    });
    await tester.pumpAndSettle();

    expect(find.text('2 of 3 steps done'), findsOneWidget);
    expect(find.text('Lock with fingerprint'), findsOneWidget);
    final wallet = ledger.accounts().single;
    expect(wallet.name, 'Wallet');
    expect(ledger.balanceOf(wallet.id), 16000);
  });

  const readyTitle = 'Getting your money\norganised.';

  /// The last step put off, then the card's button.
  Future<void> finish(WidgetTester tester) async {
    await tap(tester, 'Not now');
    await tester.tap(find.text('Open tunga'));
    await tester.pump();
  }

  testWidgets('with texts, Getting ready shows, then leaves once done', (
    tester,
  ) async {
    await throughSetupWithTexts(tester);
    await finish(tester);

    expect(find.text(readyTitle), findsOneWidget);
    expect(find.text('The app'), findsNothing);
    expect(store.done, isTrue);

    // No set wait: it leaves as soon as the work is done.
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpAndSettle();
    expect(find.text(readyTitle), findsNothing);
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('what Getting ready finds is offered to approve before the app', (
    tester,
  ) async {
    // Setup left before the fingerprint, with a wallet that has received a
    // salary on the 25th of each of the last four months.
    final wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      // Records from long enough ago for a monthly pattern to count.
      openingBalanceMinor: 100000,
      openedAt: DateTime.utc(2020),
    );
    final today = DateTime.now();
    for (var back = 1; back <= 4; back++) {
      ledger.recordFromMessage(
        toAccountId: wallet,
        feeAccountId: wallet,
        amountMinor: 500000,
        idempotencyKey: 'message:salary:$back',
        occurredAt: DateTime.utc(today.year, today.month - back, 25, 9),
        counterpartyName: 'Test Employer',
      );
    }
    store.saved = OnboardingCheckpoint.security;
    messages.smsAllowed = true;
    final history = walletHistory();
    addTearDown(history.dispose);
    await pump(tester, history: history);

    await finish(tester);
    expect(find.text(readyTitle), findsOneWidget);
    // The import and the look run on the test's clock.
    for (
      var i = 0;
      i < 50 && find.text(readyTitle).evaluate().isNotEmpty;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();

    expect(find.text('Your regular\nincome.'), findsOneWidget);
    expect(find.text('Test Employer'), findsOneWidget);
    await tap(tester, 'Add 1 plan');
    expect(find.text('The app'), findsOneWidget);
    expect(ledger.plans.plans().single.title, 'Test Employer');
  });

  testWidgets('Go to Home leaves Getting ready straight away', (tester) async {
    await throughSetupWithTexts(tester);
    await finish(tester);
    expect(find.text(readyTitle), findsOneWidget);

    await tester.tap(find.text('Go to Home'));
    await tester.pumpAndSettle();
    expect(find.text('The app'), findsOneWidget);
    // The work finishes without leaving twice.
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('every step can be put off, and the app opens straight after', (
    tester,
  ) async {
    await pump(tester);
    await pastIntro(tester);
    await tap(tester, 'Not now');
    await tap(tester, 'Not now');
    await tap(tester, 'Not now');

    expect(find.text('Not now'), findsNothing);
    expect(find.text('You\'re ready to start'), findsOneWidget);
    expect(find.text('0 of 3 steps done'), findsOneWidget);
    expect(messages.senders.values, everyElement(isFalse));
    expect(messages.opens, 0);
    expect(appLock.isEnabled, isFalse);
    expect(auth.asked, 0);

    await tap(tester, 'Open tunga');
    expect(find.text(readyTitle), findsNothing);
    expect(find.text('The app'), findsOneWidget);
    expect(store.done, isTrue);
  });

  testWidgets('refusing SMS access offers notifications, then adding '
      'accounts by hand', (tester) async {
    messages.smsAnswer = SmsAccess.denied;
    await pump(tester);
    await toSenders(tester);

    await tap(tester, 'Allow SMS access');
    expect(messages.smsRequests, 1);
    expect(messages.opens, 0);
    expect(find.text(notificationsTitle), findsOneWidget);

    await tap(tester, 'Not now');
    expect(find.text('0 of 3 steps done'), findsOneWidget);
    expect(find.text('Read your texts'), findsNothing);
    await tap(tester, 'Add');
    expect(find.text(manualTitle), findsOneWidget);
  });

  testWidgets('notification access is a separate, explained choice', (
    tester,
  ) async {
    messages.smsAnswer = SmsAccess.denied;
    await pump(tester);
    await toSenders(tester);
    await tap(tester, 'Allow SMS access');

    expect(find.text('Before you turn it on'), findsOneWidget);
    expect(messages.opens, 0);

    await tap(tester, 'Open notification settings');
    expect(messages.opens, 1);
    expect(find.text('Find your accounts'), findsOneWidget);
  });

  testWidgets('going on without SMS access saves no senders, unless '
      'notifications are turned on to use them', (tester) async {
    await pump(tester);
    await toSenders(tester);
    // Bank of Kigali off; MTN MoMo and Airtel Money stay on.
    await tester.ensureVisible(find.byType(Switch).at(1));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch).at(1));
    await tester.pumpAndSettle();

    await tap(tester, 'Continue without SMS access');
    expect(messages.smsRequests, 0);
    expect(messages.senders.values, everyElement(isFalse));
    expect(find.text(notificationsTitle), findsOneWidget);

    await tap(tester, 'Open notification settings');
    expect(messages.senders, {
      MessageSender.mMoney: true,
      MessageSender.momo: true,
      MessageSender.bk: false,
      MessageSender.bkBank: false,
      MessageSender.bkCard: false,
      MessageSender.airtel: true,
      MessageSender.imBank: true,
    });
    expect(messages.opens, 1);
  });

  testWidgets('with every sender off, going on without SMS skips the '
      'notifications offer', (tester) async {
    await pump(tester);
    await toSenders(tester);
    for (final toggle in find.byType(Switch).evaluate().toList()) {
      await tester.ensureVisible(find.byWidget(toggle.widget));
      await tester.pumpAndSettle();
      await tester.tap(find.byWidget(toggle.widget));
      await tester.pumpAndSettle();
    }

    await tap(tester, 'Continue without SMS access');

    expect(find.text(notificationsTitle), findsNothing);
    expect(find.text('Find your accounts'), findsOneWidget);
  });

  Finder dropdownField(String label) => find.byWidgetPredicate(
    (widget) => widget is TungaDropdownField && widget.label == label,
  );

  testWidgets('accounts can be added by hand, each shown once added', (
    tester,
  ) async {
    await pump(tester);
    await pastIntro(tester);
    await tap(tester, 'Not now');
    await tap(tester, 'Add');

    expect(find.text(manualTitle), findsOneWidget);
    expect(find.text('Use payment notifications instead'), findsNothing);

    await tap(tester, 'Add an account');
    expect(find.byType(AccountFormScreen), findsOneWidget);
    await tester.tap(dropdownField('Account type'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(MenuItemButton, 'Cash').last);
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Account name'),
      'Pocket',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Opening balance'),
      '12,000',
    );
    final save = find.widgetWithText(FilledButton, 'Add account');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await tester.pumpAndSettle();

    expect(find.text('Your first account\nis ready.'), findsOneWidget);
    expect(find.text('Pocket'), findsOneWidget);
    expect(find.text('RWF 12,000'), findsOneWidget);
    expect(ledger.accounts().single.balanceMinor, 12000);

    await tap(tester, 'Continue');
    expect(find.text('1 of 3 steps done'), findsOneWidget);
    expect(find.text('Lock with fingerprint'), findsOneWidget);
  });

  testWidgets('with every sender off, there\'s nothing to allow', (
    tester,
  ) async {
    await pump(tester);
    await toSenders(tester);

    for (final toggle in find.byType(Switch).evaluate().toList()) {
      await tester.ensureVisible(find.byWidget(toggle.widget));
      await tester.pumpAndSettle();
      await tester.tap(find.byWidget(toggle.widget));
      await tester.pumpAndSettle();
    }

    final allow = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('Allow SMS access'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(allow.onPressed, isNull);
  });

  testWidgets('a problem saving senders stays on the step', (tester) async {
    messages.failSave = true;
    await pump(tester);
    await toSenders(tester);

    await tap(tester, 'Allow SMS access');

    expect(find.text('Couldn\'t save that. Try again.'), findsOneWidget);
    expect(find.text(sendersTitle), findsOneWidget);
    expect(messages.opens, 0);
  });

  /// The texts and accounts steps put off, to the fingerprint.
  Future<void> toLock(WidgetTester tester) async {
    await pump(tester);
    await pastIntro(tester);
    await tap(tester, 'Not now');
    await tap(tester, 'Not now');
  }

  testWidgets('the fingerprint turns on in its row, and the app opens with '
      'a lock', (tester) async {
    await toLock(tester);

    await tap(tester, 'Turn on');

    expect(appLock.isEnabled, isTrue);
    expect(lockStore.enabled, isTrue);
    expect(find.text('1 of 3 steps done'), findsOneWidget);
    expect(find.text('You\'re ready to start'), findsOneWidget);
    await tap(tester, 'Open tunga');
    expect(find.text('The app'), findsOneWidget);
    expect(store.done, isTrue);
  });

  testWidgets('back from the card returns to the intro, and from a step to '
      'the card', (tester) async {
    await pump(tester);
    await toSenders(tester);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('0 of 3 steps done'), findsOneWidget);
    expect(find.text('Read your texts'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.text('Know what you\ncan afford.'), findsOneWidget);
  });

  testWidgets('with no fingerprint on the phone, it says so and can skip', (
    tester,
  ) async {
    auth.fingerprint = false;
    await toLock(tester);

    await tap(tester, 'Turn on');

    expect(find.textContaining('no fingerprint set up'), findsOneWidget);
    expect(find.text('Lock with fingerprint'), findsOneWidget);
    expect(appLock.isEnabled, isFalse);

    ScaffoldMessenger.of(tester.element(find.text('Lock with fingerprint')))
        .removeCurrentSnackBar();
    await tester.pumpAndSettle();
    await tap(tester, 'Not now');
    await tap(tester, 'Open tunga');
    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('refusing the fingerprint stays on the step', (tester) async {
    auth.result = DeviceAuthResult.refused;
    await toLock(tester);

    await tap(tester, 'Turn on');

    expect(find.text('Lock with fingerprint'), findsOneWidget);
    expect(isLive(tester, 'Turn on'), isTrue);
    expect(appLock.isEnabled, isFalse);
  });

  testWidgets('too many fingerprint tries says to wait', (tester) async {
    auth.result = DeviceAuthResult.lockedOut;
    await toLock(tester);

    await tap(tester, 'Turn on');

    expect(find.textContaining('Too many tries'), findsOneWidget);
    expect(appLock.isEnabled, isFalse);
  });

  testWidgets('where setup was left is saved as it goes', (tester) async {
    await pump(tester);
    expect(store.saved, isNull);
    await pastIntro(tester);
    expect(store.saved, OnboardingCheckpoint.accounts);
    await tap(tester, 'Not now');
    expect(store.saved, OnboardingCheckpoint.accounts);
    await tap(tester, 'Not now');
    expect(store.saved, OnboardingCheckpoint.security);
  });

  testWidgets('setup left at the fingerprint carries on there, with what '
      'was done', (tester) async {
    ledger.createAccount(
      name: 'Pocket',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 0,
    );
    messages.smsAllowed = true;
    store.saved = OnboardingCheckpoint.security;
    await pump(tester);

    expect(find.text('The app'), findsNothing);
    expect(find.text('2 of 3 steps done'), findsOneWidget);
    expect(find.text('Read your texts'), findsNothing);
    expect(find.text('Find your accounts'), findsNothing);
    expect(isLive(tester, 'Turn on'), isTrue);
  });

  testWidgets('setup left on the card carries on there', (tester) async {
    store.saved = OnboardingCheckpoint.accounts;
    await pump(tester);

    expect(find.text('0 of 3 steps done'), findsOneWidget);
    expect(find.text('Read your texts'), findsOneWidget);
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

  testWidgets('after a restore, the card opens with accounts done', (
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

    expect(find.text('1 of 3 steps done'), findsOneWidget);
    expect(find.text('Find your accounts'), findsNothing);
    await tap(tester, 'Allow');
    await tap(tester, 'Allow SMS access');

    expect(find.text('We found\n1 account.'), findsNothing);
    expect(find.text('2 of 3 steps done'), findsOneWidget);
    expect(ledger.accounts(), hasLength(1));
  });

  testWidgets('a storage problem doesn\'t stand in the way', (tester) async {
    store.readError = Exception('storage');
    await pump(tester);

    expect(find.text('The app'), findsOneWidget);
  });

  testWidgets('a step done shows Done, then leaves into its dot, and the '
      'card opens into its button', (tester) async {
    await pump(tester, still: false);
    await tap(tester, 'Skip');
    await tap(tester, 'Not now');
    await tap(tester, 'Not now');

    await tester.tap(find.text('Turn on'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Done'), findsOneWidget);
    expect(find.text('Fingerprint on'), findsOneWidget);

    // Leaving: the row closes as its icon travels.
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Lock with fingerprint'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpAndSettle();
    expect(find.text('Lock with fingerprint'), findsNothing);
    expect(find.text('1 of 3 steps done'), findsOneWidget);

    // The dots join into a bar, which then opens into the button.
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.bySemanticsLabel('Setup finished'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.text('Open tunga'), findsOneWidget);
  });

  double opacityOf(WidgetTester tester, String text) => tester
      .widget<Opacity>(
        find
            .ancestor(of: find.text(text), matching: find.byType(Opacity))
            .first,
      )
      .opacity;

  testWidgets('each picture plays in, then the card', (tester) async {
    await pump(tester, still: false, settle: false);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Home is still arriving.
    expect(opacityOf(tester, 'NET WORTH'), lessThan(1));

    await tester.pumpAndSettle();
    expect(opacityOf(tester, 'NET WORTH'), 1);
    expect(find.text('746,102'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pump(const Duration(seconds: 2));
    expect(find.text('0 of 3 steps done'), findsOneWidget);

    // Gone, so nothing is left running.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('with less motion asked for, everything shows as it ends', (
    tester,
  ) async {
    await pump(tester, settle: false);
    await tester.pump();

    expect(opacityOf(tester, 'NET WORTH'), 1);
    expect(find.text('746,102'), findsOneWidget);

    await tap(tester, 'Skip');
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('each picture ends on figures that add up', (tester) async {
    await pump(tester);

    // Home: 512,400 + 230,000 + 12,202, less the 8,500 paid at City Market.
    expect(find.text('MoMo'), findsOneWidget);
    expect(find.text('RWF 503,900'), findsOneWidget);
    expect(find.text('746,102'), findsOneWidget);
    expect(find.text('RWF 746,102'), findsOneWidget);

    // Pay, then the payment's screen.
    await tap(tester, 'Get started');
    expect(find.text('Payment confirmed'), findsOneWidget);
    expect(find.text('RWF 25,000'), findsOneWidget);
    expect(find.text('Eric N.'), findsOneWidget);

    // To spend: 750,000 less 505,000 planned and goals, 120,000 of
    // essential budgets and a 25,000 cushion, over 20 days.
    await tap(tester, 'Next');
    expect(find.text('SAFE TO SPEND'), findsOneWidget);
    expect(find.text('100,000'), findsOneWidget);
    expect(find.text('RWF 100,000'), findsOneWidget);
    expect(find.text('RWF 5,000 a day'), findsOneWidget);
    expect(ledger.accounts(), isEmpty);
  });

  testWidgets('a payment shows as confirmed only after waiting for the text', (
    tester,
  ) async {
    await pump(tester, still: false, settle: false);
    await tester.pump();
    await tester.tap(find.text('Get started'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    // The page has arrived; its story starts.
    await tester.pump(const Duration(milliseconds: 1800));

    expect(opacityOf(tester, 'Waiting for confirmation'), 1);
    expect(opacityOf(tester, 'Payment confirmed'), 0);

    await tester.pump(const Duration(seconds: 2));
    expect(opacityOf(tester, 'Payment confirmed'), 1);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('every picture lays out at each moment of its story', (
    tester,
  ) async {
    await pump(tester, still: false, settle: false);
    for (final next in ['Get started', 'Next', null]) {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
      }
      if (next != null) {
        await tester.tap(find.text(next));
        await tester.pump();
      }
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('tapping a picture plays it again', (tester) async {
    await pump(tester, still: false);
    expect(opacityOf(tester, 'NET WORTH'), 1);

    // Home has scrolled to the MoMo card by the end.
    await tester.tap(find.text('MoMo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacityOf(tester, 'NET WORTH'), lessThan(1));

    await tester.pumpAndSettle();
    expect(opacityOf(tester, 'NET WORTH'), 1);
    await tester.pumpWidget(const SizedBox());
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
    expect(find.text('0 of 3 steps done'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tap(tester, 'Allow');
    expect(find.text(sendersTitle), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tap(tester, 'Continue without SMS access');
    expect(find.text(notificationsTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, 'Not now');
    expect(tester.takeException(), isNull);

    await tap(tester, 'Add');
    expect(find.text(manualTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tap(tester, 'Not now');
    await tap(tester, 'Not now');
    expect(find.text('Open tunga'), findsOneWidget);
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
                onDone: (_) {},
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

  testWidgets('Getting ready counts what\'s really done', (tester) async {
    ledger.createAccount(
      name: 'Cash',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 0,
    );
    final history = SmsHistoryController()
      ..isRunning = true
      ..total = 200
      ..done = 50
      ..recorded = 12;
    addTearDown(history.dispose);
    final accounts = ledger.accounts().length;
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTungaTheme(),
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: GettingReadyScreen(
            ledger: ledger,
            history: history,
            onDone: (_) {},
          ),
        ),
      ),
    );
    await tester.pump();

    expect(
      find.text('$accounts ${accounts == 1 ? 'account' : 'accounts'} added'),
      findsOneWidget,
    );
    expect(find.text('Importing your transactions'), findsOneWidget);
    expect(find.text('12 so far'), findsOneWidget);
    final bar = tester.widget<LinearProgressIndicator>(
      find.byType(LinearProgressIndicator),
    );
    expect(bar.value, 0.25);

    history
      ..recorded = 31
      ..last = SmsImportSummary(
        finishedAt: DateTime.utc(2026, 12, 4),
        texts: 200,
        recorded: 31,
        already: 0,
        notRead: 0,
      )
      ..isRunning = false
      ..notifyListeners();
    await tester.pump();

    expect(find.text('31 transactions imported'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });
}
