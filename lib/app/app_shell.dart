import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../fx/reporting_currency.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../planned/phone_reminders.dart';
import '../profile/profile_screen.dart';
import '../profile/user_profile.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../transactions/activities_screen.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'placeholder_screen.dart';
import 'ranga_nav_bar.dart';

/// The app's main tabs, with the bottom navigation bar.
///
/// Each tab keeps its place when another is open. The app opens on Home. Insights
/// is a placeholder until it's built.
class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.ledger,
    required this.payments,
    required this.appLock,
    required this.appTheme,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.profileStore = const SecureProfileStore(),
    this.reportingCurrency,
    this.ratesUpdated,
    this.phoneReminders = const AndroidPhoneReminders(),
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final AppLock appLock;
  final AppTheme appTheme;

  /// Remembers whether Home hides balances. Tests can provide their own.
  final BalancePrivacyStore privacyStore;
  final ProfileStore profileStore;

  /// The currency totals are shown in. Without one, totals are in RWF.
  final ReportingCurrency? reportingCurrency;

  /// Goes up when new exchange rates arrive.
  final ValueListenable<int>? ratesUpdated;

  /// Kept in line with the plans whenever the app opens or closes.
  final PhoneReminders phoneReminders;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WidgetsBindingObserver {
  static const int _homeIndex = 0;
  static const int _payIndex = 2;
  static const int _activitiesIndex = 3;

  int _index = _homeIndex;

  /// Goes up on every tab change, so a tab shows what other tabs changed.
  int _refreshCount = 0;

  // What Home last asked Pay to show.
  bool _payIsPaying = false;
  bool _payIsAirtime = false;
  Beneficiary? _payBeneficiary;
  int _payStartCount = 0;

  @override
  void initState() {
    super.initState();
    // A payment may have been interrupted when the app last stopped.
    widget.payments.recover();
    widget.payments.settledByMessage.addListener(_refreshTabs);
    _reporting.addListener(_refreshTabs);
    widget.ratesUpdated?.addListener(_refreshTabs);
    WidgetsBinding.instance.addObserver(this);
    _syncReminders();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Plans may have changed while it was open, and texts while it was away.
    if (state == AppLifecycleState.resumed ||
        state == AppLifecycleState.paused) {
      _syncReminders();
    }
  }

  void _syncReminders() {
    try {
      syncPhoneReminders(widget.ledger.plans, widget.phoneReminders);
    } on Exception {
      // Reminders never stop the app; they're set again next time.
    }
  }

  late final ReportingCurrency _reporting =
      widget.reportingCurrency ?? ReportingCurrency();

  @override
  void dispose() {
    widget.payments.settledByMessage.removeListener(_refreshTabs);
    _reporting.removeListener(_refreshTabs);
    widget.ratesUpdated?.removeListener(_refreshTabs);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _refreshTabs() => setState(() => _refreshCount++);

  void _select(int index) {
    if (index == _index) return;
    setState(() {
      _index = index;
      _refreshCount++;
    });
  }

  void _openPay({
    bool isPaying = false,
    bool isAirtime = false,
    Beneficiary? beneficiary,
  }) {
    _payIsPaying = isPaying || isAirtime;
    _payIsAirtime = isAirtime;
    _payBeneficiary = beneficiary;
    _payStartCount++;
    _select(_payIndex);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back returns to Home before it leaves the app.
      canPop: _index == _homeIndex,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(_homeIndex);
      },
      child: Scaffold(
        // Each tab has its own scaffold, which makes room for the keyboard.
        resizeToAvoidBottomInset: false,
        // The bar floats, so tabs scroll under it.
        extendBody: true,
        body: IndexedStack(
          index: _index,
          children: [
            HomeScreen(
              ledger: widget.ledger,
              payments: widget.payments,
              onSendMoney: _openPay,
              onSendTo: (beneficiary) => _openPay(beneficiary: beneficiary),
              onPay: () => _openPay(isPaying: true),
              onAirtime: () => _openPay(isAirtime: true),
              onProfile: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => ProfileScreen(
                    appLock: widget.appLock,
                    appTheme: widget.appTheme,
                    profileStore: widget.profileStore,
                    reportingCurrency: _reporting,
                    places: widget.ledger.places,
                    placeReader: widget.payments.placeReader,
                  ),
                ),
              ),
              onViewActivities: () => _select(_activitiesIndex),
              privacyStore: widget.privacyStore,
              refreshCount: _refreshCount,
              reportingCurrency: _reporting.code,
            ),
            const PlaceholderScreen(
              title: 'Insights',
              icon: Icons.bar_chart,
              heading: 'Insights are coming',
            ),
            SendMoneyScreen(
              ledger: widget.ledger,
              payments: widget.payments,
              refreshCount: _refreshCount,
              isPaying: _payIsPaying,
              startBeneficiary: _payBeneficiary,
              startsAirtime: _payIsAirtime,
              profileStore: widget.profileStore,
              startCount: _payStartCount,
            ),
            ActivitiesScreen(
              showsCalendar: true,
              ledger: widget.ledger,
              payments: widget.payments,
              refreshCount: _refreshCount,
            ),
            MoreScreen(
              ledger: widget.ledger,
              payments: widget.payments,
              appLock: widget.appLock,
              appTheme: widget.appTheme,
              profileStore: widget.profileStore,
              reportingCurrency: _reporting,
            ),
          ],
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RangaNavBar(
              selectedIndex: _index,
              onDestinationSelected: _select,
              items: const [
                RangaNavItem('Home', Icons.home_outlined),
                RangaNavItem('Insights', Icons.bar_chart_outlined),
                RangaNavItem('Pay', Icons.send_outlined, isMain: true),
                RangaNavItem('Activity', Icons.schedule_outlined),
                RangaNavItem('More', Icons.more_horiz),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
