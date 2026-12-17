import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:sqlite3/sqlite3.dart';

import '../backup/backup.dart' show forgetRestoredSettings, restoredSettings;
import '../backup/device_settings.dart';
import '../data/database/app_database.dart';
import '../data/database/database_key.dart';
import '../fx/rate_provider.dart';
import '../fx/reporting_currency.dart';
import '../insights/month_start_setting.dart';
import '../ledger/ledger.dart';
import '../notifications/phone_notices.dart';
import '../onboarding/onboarding_screen.dart';
import '../payments/payment_orchestrator.dart';
import '../places/place_reader.dart';
import '../payments/payment_rail.dart';
import '../payments/message_senders.dart' show MessageSenderSettings;
import '../payments/provider_messages.dart';
import '../payments/rails/bk_app_rail.dart';
import '../payments/rails/ussd_rail.dart';
import '../payments/sms_history.dart';
import '../profile/user_profile.dart';
import '../security/app_lock.dart';
import '../security/app_lock_gate.dart';
import '../theme/app_theme.dart';
import '../theme/tunga_theme.dart';
import '../updates/app_restart.dart';
import '../updates/app_update_scope.dart';
import '../updates/app_updates.dart';
import '../updates/whats_new.dart';
import 'home_screen.dart' show BalancePrivacyStore, SecureBalancePrivacyStore;
import 'app_shell.dart';
import 'splash_gate.dart';

/// Opens the encrypted database, then shows the app.
class TungaApp extends StatefulWidget {
  const TungaApp({
    super.key,
    this.openDatabase = openDeviceDatabase,
    this.appLock,
    this.onboardingStore = const SecureOnboardingStore(),
    this.splashMinimum = const Duration(milliseconds: 1600),
    this.appTheme,
    this.messages = const AndroidProviderMessages(),
    this.profileStore = const SecureProfileStore(),
    this.reportingCurrency,
    this.monthStart,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.rateProvider,
    this.updates,
    this.restarter = const AndroidAppRestarter(),
    this.whatsNew = currentWhatsNew,
  });

  /// How the database is opened. Tests can provide their own.
  final Future<Database> Function() openDatabase;

  /// The app's lock. Tests can provide their own.
  final AppLock? appLock;

  /// Remembers that first-time setup is finished. Tests can provide their own.
  final OnboardingStore onboardingStore;

  /// The shortest time the splash screen shows.
  final Duration splashMinimum;

  /// Light or dark, already loaded. Tests can provide their own.
  final AppTheme? appTheme;

  /// Providers' messages. Tests can provide their own.
  final ProviderMessages messages;

  /// Where the person's name and number were kept before they moved into the
  /// database. Tests can provide their own.
  final ProfileStore profileStore;

  /// The currency totals are shown in, already loaded.
  final ReportingCurrency? reportingCurrency;

  /// The day months start on, already loaded.
  final MonthStartSetting? monthStart;

  /// Whether balances are hidden on Home. Tests can provide their own.
  final BalancePrivacyStore privacyStore;

  /// Where exchange rates come from. Without one, only cached rates are used.
  final RateProvider? rateProvider;
  final AppUpdates? updates;
  final AppRestarter restarter;

  /// Shown once after an update. Tests can leave it out.
  final WhatsNew? whatsNew;

  @override
  State<TungaApp> createState() => _TungaAppState();
}

class _TungaAppState extends State<TungaApp> {
  late final Future<Database> _database = widget.openDatabase().then(
    _putBackRestoredSettings,
  );

  /// The settings kept on the phone, which backups carry.
  late final DeviceSettings _settings = DeviceSettings(
    appTheme: _appTheme,
    reportingCurrency: _reporting,
    privacyStore: widget.privacyStore,
    monthStart: widget.monthStart,
    senders: widget.messages is MessageSenderSettings
        ? widget.messages as MessageSenderSettings
        : null,
  );

  /// After a restore, puts back the settings its backup carried, before
  /// anything is shown. They're forgotten once put back, so it's only once.
  Future<Database> _putBackRestoredSettings(Database database) async {
    try {
      final settings = restoredSettings(database);
      if (settings.isNotEmpty) {
        await _settings.apply(settings);
        forgetRestoredSettings(database);
      }
    } on Exception {
      // The data is restored either way; the settings stay as they were.
    }
    return database;
  }

  late final AppLock _appLock =
      widget.appLock ??
      AppLock(auth: LocalDeviceAuth(), store: const SecureAppLockStore());
  late final AppTheme _appTheme = widget.appTheme ?? AppTheme();
  Ledger? _ledger;

  Ledger _openLedger(Database database) {
    final ledger = Ledger(database);
    try {
      ledger.keepCardCurrencies();
    } on Exception {
      // Only what was paid in is missing; tunga still opens.
    }
    try {
      ledger.categoryHabits.fillUncategorized();
    } on Exception {
      // They stay Uncategorized; tunga still opens.
    }
    return ledger;
  }

  PaymentOrchestrator? _payments;
  ProfileStore? _profiles;
  MessageWatcher? _watcher;
  RateRefresher? _rates;
  late final AppUpdates _updates = widget.updates ?? AppUpdates.platform();

  /// Imports past provider texts, once the data has opened.
  final SmsHistoryController _history = SmsHistoryController();
  late final ReportingCurrency _reporting =
      widget.reportingCurrency ?? ReportingCurrency();

  @override
  void initState() {
    super.initState();
    _appTheme.addListener(_rebuildEverything);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_updates.checkOnLaunch());
    });
  }

  @override
  void dispose() {
    _appTheme.removeListener(_rebuildEverything);
    _watcher?.stop();
    _history.dispose();
    _rates?.stop();
    _ledger?.serviceNotices.dispose();
    if (widget.updates == null) _updates.dispose();
    super.dispose();
  }

  /// Colors are read while building, so everything on screen has to build again.
  /// Rebuilding in place keeps every screen and what's been typed.
  void _rebuildEverything() {
    if (!mounted) return;
    void rebuild(Element element) {
      element.markNeedsBuild();
      element.visitChildren(rebuild);
    }

    (context as Element).visitChildren(rebuild);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'tunga',
      debugShowCheckedModeBanner: false,
      theme: buildTungaTheme(),
      // Colors change all at once, so the theme shouldn't fade behind them.
      themeAnimationDuration: Duration.zero,
      // Above the navigator, so the lock covers every screen.
      builder: (context, child) => AppUpdateScope(
        updates: _updates,
        restarter: widget.restarter,
        child: SmsHistoryScope(
          notifier: _history,
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: tungaOverlayStyle(),
            child: SplashGate(
              ready: _database,
              minimum: widget.splashMinimum,
              child: AppLockGate(lock: _appLock, child: child!),
            ),
          ),
        ),
      ),
      home: FutureBuilder<Database>(
        future: _database,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return _StartupError(error: snapshot.error!);
          }
          if (!snapshot.hasData) {
            // The splash screen is over this until the data has opened.
            return const Scaffold(body: SizedBox.shrink());
          }
          // Once, however often this builds, as they hold the app's state.
          final ledger = _ledger ??= _openLedger(snapshot.data!);
          final payments = _payments ??= PaymentOrchestrator(
            snapshot.data!,
            ledger,
            const RailRegistry([
              UssdRail(AndroidUssdDialer()),
              BkAppRail(AndroidBkAppLauncher()),
            ]),
            onNewAccount: const AndroidPhoneNotices().accountFound,
            placeReader: const AndroidPlaceReader(),
          );
          final profiles = _profiles ??= DatabaseProfileStore(
            snapshot.data!,
            earlier: widget.profileStore,
          );
          if (!_history.isAvailable && widget.messages is SmsInbox) {
            _history.attach(
              inbox: widget.messages as SmsInbox,
              importer: SmsHistoryImport(
                ledger: ledger,
                payments: payments,
                notices: ledger.serviceNotices,
              ),
            );
          }
          _watcher ??= MessageWatcher(
            widget.messages,
            payments,
            serviceNotices: ledger.serviceNotices,
            history: _history,
          )..start();
          if (widget.rateProvider case final provider?) {
            _rates ??= RateRefresher(ledger.rates, provider)..start();
          }
          return OnboardingGate(
            ledger: ledger,
            appLock: _appLock,
            store: widget.onboardingStore,
            messages: widget.messages,
            child: AppShell(
              ledger: ledger,
              payments: payments,
              appLock: _appLock,
              appTheme: _appTheme,
              profileStore: profiles,
              reportingCurrency: _reporting,
              monthStart: widget.monthStart,
              privacyStore: widget.privacyStore,
              settings: _settings,
              ratesUpdated: _rates?.updated,
              whatsNew: widget.whatsNew,
            ),
          );
        },
      ),
    );
  }
}

/// Shown when the data can't be opened. It offers no way to reset anything,
/// because the data may still be recoverable.
class _StartupError extends StatelessWidget {
  const _StartupError({required this.error});

  final Object error;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final isNewerData = error is DatabaseOpenException;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(TungaSpacing.screen),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 48, color: TungaColors.error),
                const SizedBox(height: TungaSpacing.screen),
                Text(
                  'tunga can\'t open your data',
                  style: text.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: TungaSpacing.base),
                Text(
                  isNewerData
                      ? 'Your data may be from a newer version of tunga. '
                            'Update the app and try again. Your data hasn\'t '
                            'been changed.'
                      : 'Close the app and try again. Your data hasn\'t been '
                            'changed.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
