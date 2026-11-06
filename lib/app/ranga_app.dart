import 'package:flutter/material.dart';
import 'package:sqlite3/sqlite3.dart';

import '../data/database/app_database.dart';
import '../data/database/database_key.dart';
import '../ledger/ledger.dart';
import '../onboarding/onboarding_screen.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/payment_rail.dart';
import '../payments/rails/ussd_rail.dart';
import '../security/app_lock.dart';
import '../security/app_lock_gate.dart';
import '../theme/ranga_theme.dart';
import 'app_shell.dart';
import 'splash_gate.dart';

/// Opens the encrypted database, then shows the app.
class RangaApp extends StatefulWidget {
  const RangaApp({
    super.key,
    this.openDatabase = openDeviceDatabase,
    this.appLock,
    this.onboardingStore = const SecureOnboardingStore(),
    this.splashMinimum = const Duration(milliseconds: 1200),
  });

  /// How the database is opened. Tests can provide their own.
  final Future<Database> Function() openDatabase;

  /// The app's lock. Tests can provide their own.
  final AppLock? appLock;

  /// Remembers that first-time setup is finished. Tests can provide their own.
  final OnboardingStore onboardingStore;

  /// The shortest time the splash screen shows.
  final Duration splashMinimum;

  @override
  State<RangaApp> createState() => _RangaAppState();
}

class _RangaAppState extends State<RangaApp> {
  late final Future<Database> _database = widget.openDatabase();
  late final AppLock _appLock =
      widget.appLock ??
      AppLock(auth: LocalDeviceAuth(), store: const SecureAppLockStore());

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Ranga',
      debugShowCheckedModeBanner: false,
      theme: buildRangaTheme(),
      // Above the navigator, so the lock covers every screen.
      builder: (context, child) => SplashGate(
        ready: _database,
        minimum: widget.splashMinimum,
        child: AppLockGate(lock: _appLock, child: child!),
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
          final ledger = Ledger(snapshot.data!);
          return OnboardingGate(
            ledger: ledger,
            appLock: _appLock,
            store: widget.onboardingStore,
            child: AppShell(
              ledger: ledger,
              payments: PaymentOrchestrator(
                snapshot.data!,
                ledger,
                const RailRegistry([UssdRail(AndroidUssdDialer())]),
              ),
              appLock: _appLock,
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
            padding: const EdgeInsets.all(RangaSpacing.screen),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.lock_outline,
                  size: 48,
                  color: RangaColors.error,
                ),
                const SizedBox(height: RangaSpacing.screen),
                Text(
                  'Ranga can\'t open your data',
                  style: text.titleLarge,
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: RangaSpacing.base),
                Text(
                  isNewerData
                      ? 'Your data may be from a newer version of Ranga. '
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
