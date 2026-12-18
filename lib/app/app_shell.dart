import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../backup/device_settings.dart';
import '../widgets/motion.dart';
import '../fx/reporting_currency.dart';
import '../insights/insights_screen.dart';
import '../insights/insights_tabs.dart';
import '../insights/month_start_setting.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../budgets/budgets_screen.dart';
import '../ledger/ledger.dart';
import '../payments/merchant_qr.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../planned/phone_reminders.dart';
import '../profile/profile_screen.dart';
import '../profile/user_profile.dart';
import '../security/app_lock.dart';
import '../theme/app_theme.dart';
import '../updates/whats_new.dart';
import '../transactions/activities_screen.dart';
import 'home_screen.dart';
import 'app_menu.dart';
import 'tunga_nav_bar.dart';

/// The app's main tabs, with the bottom navigation bar.
///
/// Each tab keeps its place when another is open, but tapping a tab in the bar
/// shows it from the top. The app opens on Home.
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
    this.monthStart,
    this.ratesUpdated,
    this.settings,
    this.phoneReminders = const AndroidPhoneReminders(),
    this.scanner = const AndroidQrScanner(),
    this.whatsNew,
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final AppLock appLock;
  final AppTheme appTheme;

  /// Remembers whether Home hides balances. Tests can provide their own.
  final BalancePrivacyStore privacyStore;

  /// The settings kept on the phone, for backups to carry.
  final DeviceSettings? settings;
  final ProfileStore profileStore;

  /// The currency totals are shown in. Without one, totals are in RWF.
  final ReportingCurrency? reportingCurrency;

  /// The day months start on. Without one, months start on the 1st.
  final MonthStartSetting? monthStart;

  /// Goes up when new exchange rates arrive.
  final ValueListenable<int>? ratesUpdated;

  /// Kept in line with the plans whenever the app opens or closes.
  final PhoneReminders phoneReminders;

  /// Scans merchants' QR codes for Pay.
  final QrScanner scanner;

  /// Shown once over Home after an update, if not seen yet.
  final WhatsNew? whatsNew;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const int _homeIndex = 0;
  static const int _insightsIndex = 1;
  static const int _payIndex = 2;
  static const int _activitiesIndex = 3;

  int _index = _homeIndex;

  /// Whether the menu is open, so back closes it first.
  bool _isMenuOpen = false;

  /// Each tab's main list, so the bar can take it back to the top.
  final List<ScrollController> _scrollers = List.generate(
    5,
    (_) => ScrollController(),
  );

  /// Each tab's count, which goes up when it loads again: when it's shown
  /// after what it shows changed, or when something changes while it's open.
  /// Only the tab shown loads: loading every tab at once held each change for
  /// half a second.
  final List<int> _refreshes = List.filled(5, 0);

  /// What each tab last loaded from, so showing it again loads only if that
  /// changed.
  late final List<Object> _loadedFrom = List.filled(5, _source());

  /// Goes up when something kept outside the data changes what tabs show:
  /// the currency, the month's start, the rates or hidden balances.
  int _settingsCount = 0;

  /// What tabs show depends on: the data, the day and the settings.
  Object _source() {
    final now = DateTime.now();
    return (
      widget.ledger.dataVersion,
      DateTime(now.year, now.month, now.day),
      _settingsCount,
    );
  }

  void _reload(int index) {
    _loadedFrom[index] = _source();
    _refreshes[index]++;
  }

  /// Hiding or showing balances on one tab hides or shows them on the others.
  late final BalancePrivacyStore _privacy = _WatchedPrivacyStore(
    widget.privacyStore,
    () => _settingsCount++,
  );

  // What Home last asked Pay to show.
  bool _payIsPaying = false;
  bool _payIsAirtime = false;
  bool _payScans = false;
  Beneficiary? _payBeneficiary;
  int _payStartCount = 0;

  /// Each time Pay is shown.
  int _payShownCount = 0;

  /// Each time Home opens To spend.
  int _toSpendCount = 0;

  @override
  void initState() {
    super.initState();
    // Before anything is written, so the tabs' first load is never taken as
    // newer than it is.
    _loadedFrom;
    // A payment may have been interrupted when the app last stopped.
    widget.payments.recover();
    widget.payments.settledByMessage.addListener(_refreshTabs);
    // What a text settled needs no reminder.
    widget.payments.settledByMessage.addListener(_syncReminders);
    widget.ledger.reportingCurrency = _reporting.code;
    _reporting.addListener(_keepReportingCurrency);
    _reporting.addListener(_refreshTabs);
    widget.monthStart?.addListener(_refreshTabs);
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

  void _keepReportingCurrency() =>
      widget.ledger.reportingCurrency = _reporting.code;

  @override
  void dispose() {
    widget.payments.settledByMessage.removeListener(_refreshTabs);
    widget.payments.settledByMessage.removeListener(_syncReminders);
    _reporting.removeListener(_keepReportingCurrency);
    _reporting.removeListener(_refreshTabs);
    widget.monthStart?.removeListener(_refreshTabs);
    widget.ratesUpdated?.removeListener(_refreshTabs);
    WidgetsBinding.instance.removeObserver(this);
    _tabIn.dispose();
    for (final replay in _replays) {
      replay.dispose();
    }
    for (final scroller in _scrollers) {
      scroller.dispose();
    }
    super.dispose();
  }

  void _refreshTabs() => setState(() {
    _settingsCount++;
    _reload(_index);
  });

  /// Plays a newly chosen tab in.
  late final AnimationController _tabIn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 1,
  );

  /// Which side the new tab comes from: the right for one further along.
  double _tabFrom = 0;

  /// One per tab, to play its motion again each time it's shown.
  final List<MotionReplay> _replays = [
    for (var i = 0; i < 5; i++) MotionReplay(),
  ];

  void _select(int index) {
    if (index == _index) return;
    setState(() {
      _tabFrom = index > _index ? 1 : -1;
      _index = index;
      if (_loadedFrom[index] != _source()) _reload(index);
      if (index == _payIndex) _payShownCount++;
    });
    if (MediaQuery.disableAnimationsOf(context)) {
      _tabIn.value = 1;
    } else {
      // Starts once the tab is drawn, so the time it takes to load isn't
      // taken from the slide.
      _tabIn.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _tabIn.forward(from: 0);
      });
    }
    _replays[index].replay();
  }

  /// A tap in the bar: the tab, from the top.
  void _tapTab(int index) {
    final scroller = _scrollers[index];
    if (scroller.hasClients) {
      if (index == _index) {
        scroller.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOutCubic,
        );
      } else {
        scroller.jumpTo(0);
      }
    }
    _select(index);
  }

  void _openPay({
    bool isPaying = false,
    bool isAirtime = false,
    bool scans = false,
    Beneficiary? beneficiary,
  }) {
    _payScans = scans;
    _payIsPaying = isPaying || isAirtime;
    _payIsAirtime = isAirtime;
    _payBeneficiary = beneficiary;
    _payStartCount++;
    _select(_payIndex);
  }

  bool _hasCheckedWhatsNew = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Waits for the splash screen to go, so the sheet is seen arriving.
    final isHeld =
        context
            .dependOnInheritedWidgetOfExactType<MotionHoldScope>()
            ?.notifier
            ?.isHeld ??
        false;
    final notes = widget.whatsNew;
    if (_hasCheckedWhatsNew || isHeld || notes == null) return;
    _hasCheckedWhatsNew = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || ModalRoute.of(context)?.isCurrent == false) return;
      try {
        if (widget.ledger.whatsNew.hasSeen(notes)) return;
        // Seen once it shows, so closing the app doesn't bring it back.
        widget.ledger.whatsNew.markSeen(notes);
      } on Exception {
        return;
      }
      showWhatsNew(context, notes);
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      // Back closes the menu, then returns to Home before it leaves the app.
      canPop: _index == _homeIndex || _isMenuOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _select(_homeIndex);
      },
      child: Scaffold(
        // Each tab has its own scaffold, which makes room for the keyboard.
        resizeToAvoidBottomInset: false,
        // The bar floats, so tabs scroll under it.
        extendBody: true,
        onDrawerChanged: (isOpen) => setState(() => _isMenuOpen = isOpen),
        drawer: AppMenu(
          ledger: widget.ledger,
          payments: widget.payments,
          appLock: widget.appLock,
          appTheme: widget.appTheme,
          profileStore: widget.profileStore,
          reportingCurrency: _reporting,
          monthStart: widget.monthStart,
          privacyStore: _privacy,
          settings: widget.settings,
        ),
        body: AnimatedBuilder(
          animation: _tabIn,
          builder: (context, stack) {
            final t = Curves.easeOutCubic.transform(_tabIn.value);
            return Opacity(
              opacity: 0.3 + 0.7 * t,
              child: Transform.translate(
                offset: Offset(24 * _tabFrom * (1 - t), 0),
                child: stack,
              ),
            );
          },
          child: IndexedStack(
            index: _index,
            children: [
              for (final (index, tab) in _tabs(context).indexed)
                // Each tab's main list takes its controller.
                PrimaryScrollController(
                  controller: _scrollers[index],
                  child: MotionReplayScope(replay: _replays[index], child: tab),
                ),
            ],
          ),
        ),
        bottomNavigationBar: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TungaNavBar(
              selectedIndex: _index,
              onDestinationSelected: _tapTab,
              items: const [
                TungaNavItem('Home', Icons.home_outlined),
                TungaNavItem('Insights', Icons.bar_chart_outlined),
                TungaNavItem('Pay', Icons.send_outlined, isMain: true),
                TungaNavItem('Activity', Icons.schedule_outlined),
                TungaNavItem('Budgets', Icons.pie_chart_outline),
              ],
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _tabs(BuildContext context) => [
    HomeScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      onSendMoney: _openPay,
      onSendTo: (beneficiary) => _openPay(beneficiary: beneficiary),
      onPay: () => _openPay(isPaying: true),
      onScanQr: () => _openPay(isPaying: true, scans: true),
      onAirtime: () => _openPay(isAirtime: true),
      onProfile: () async {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ProfileScreen(
              appLock: widget.appLock,
              appTheme: widget.appTheme,
              reportingCurrency: _reporting,
              monthStart: widget.monthStart,
              plans: widget.ledger.plans,
              discovery: widget.ledger.discovery,
              places: widget.ledger.places,
              placeReader: widget.payments.placeReader,
              privacyStore: _privacy,
            ),
          ),
        );
        // Balances may have been hidden or shown there.
        if (mounted) _refreshTabs();
      },
      onViewActivities: () => _select(_activitiesIndex),
      onViewToSpend: () {
        _toSpendCount++;
        _select(_insightsIndex);
      },
      privacyStore: _privacy,
      refreshCount: _refreshes[0],
      reportingCurrency: _reporting.code,
      monthStart: widget.monthStart,
    ),
    InsightsScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      privacyStore: _privacy,
      reportingCurrency: _reporting.code,
      refreshCount: _refreshes[1],
      showTab: InsightsTab.toSpend,
      showTabCount: _toSpendCount,
    ),
    SendMoneyScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      refreshCount: _refreshes[2],
      isPaying: _payIsPaying,
      startBeneficiary: _payBeneficiary,
      startsAirtime: _payIsAirtime,
      startsScan: _payScans,
      scanner: widget.scanner,
      profileStore: widget.profileStore,
      startCount: _payStartCount,
      shownCount: _payShownCount,
    ),
    ActivitiesScreen(
      showsCalendar: true,
      ledger: widget.ledger,
      payments: widget.payments,
      refreshCount: _refreshes[3],
    ),
    BudgetsScreen(
      ledger: widget.ledger,
      payments: widget.payments,
      privacyStore: _privacy,
      refreshCount: _refreshes[4],
    ),
  ];
}

/// [_store], saying when balances are hidden or shown.
class _WatchedPrivacyStore implements BalancePrivacyStore {
  _WatchedPrivacyStore(this._store, this._onChange);

  final BalancePrivacyStore _store;
  final VoidCallback _onChange;

  @override
  Future<bool> isHidden() => _store.isHidden();

  @override
  Future<void> setHidden(bool isHidden) {
    _onChange();
    return _store.setHidden(isHidden);
  }
}
