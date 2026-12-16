import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../brands/brand_icon.dart';
import '../widgets/motion.dart';
import '../fx/consolidated_total.dart';
import '../accounts/account_detail_screen.dart';
import '../accounts/account_form_screen.dart';
import '../accounts/account_labels.dart';
import '../accounts/account_open_route.dart';
import '../accounts/accounts_found.dart';
import '../accounts/accounts_screen.dart';
import '../accounts/amount_row.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_form_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../beneficiaries/destination_picker.dart';
import '../discovery/suggestions.dart';
import '../insights/month_start_setting.dart';
import '../insights/to_spend.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../notifications/service_notices_screen.dart';
import '../payments/account_finder.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/provider_messages.dart';
import '../payments/sms_history.dart';
import '../profile/message_settings_screen.dart';
import '../planned/planned_labels.dart';
import '../planned/planned_payments_screen.dart';
import '../planned/planned_types.dart';
import '../theme/tunga_theme.dart';
import '../widgets/hidden_amount.dart';
import '../updates/app_update_notice.dart';
import '../transactions/activity_labels.dart';
import '../transactions/activity_summary.dart';
import '../transactions/activity_tile.dart';
import '../transactions/add_transaction_screen.dart';
import '../transactions/transaction_detail_screen.dart';
import '../widgets/tunga_wordmark.dart';
import '../widgets/dashed_outline.dart';
import 'app_menu.dart';

/// Remembers whether balances are hidden on Home.
abstract class BalancePrivacyStore {
  Future<bool> isHidden();

  Future<void> setHidden(bool isHidden);
}

class SecureBalancePrivacyStore implements BalancePrivacyStore {
  const SecureBalancePrivacyStore({
    this._storage = const FlutterSecureStorage(),
  });

  static const String _key = 'tunga_balances_hidden_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> isHidden() async => await _storage.read(key: _key) == 'yes';

  @override
  Future<void> setHidden(bool isHidden) =>
      _storage.write(key: _key, value: isHidden ? 'yes' : 'no');
}

/// The overview: net worth, accounts, and the ways into paying.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.ledger,
    required this.payments,
    required this.onSendMoney,
    required this.onSendTo,
    required this.onPay,
    required this.onScanQr,
    required this.onAirtime,
    required this.onProfile,
    required this.onViewActivities,
    this.onViewToSpend,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.refreshCount = 0,
    this.reportingCurrency = 'RWF',
    this.monthStart,
    this.messages = const AndroidProviderMessages(),
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final VoidCallback onSendMoney;
  final ValueChanged<Beneficiary> onSendTo;
  final VoidCallback onPay;

  /// Scans a merchant's QR code to pay it.
  final VoidCallback onScanQr;
  final VoidCallback onAirtime;
  final VoidCallback onProfile;
  final VoidCallback onViewActivities;

  /// Opens what's safe to spend, worked out in full.
  final VoidCallback? onViewToSpend;
  final BalancePrivacyStore privacyStore;

  /// When this changes, the screen loads its data again.
  final int refreshCount;

  /// The currency net worth is shown in.
  final String reportingCurrency;

  /// The day months start on, which planning regular income can offer to
  /// move to payday.
  final MonthStartSetting? monthStart;

  /// For allowing SMS access, when accounts are to be found in texts.
  final ProviderMessages messages;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with TickerProviderStateMixin {
  static const int _quickSendSize = 5;
  static const int _recentSize = 5;

  List<TrackedAccount> _accounts = const [];
  List<Beneficiary> _recipients = const [];
  List<ActivityItem> _recent = const [];

  /// What's safe to spend, in the first currency it's worked out in.
  ToSpendFigures? _toSpend;

  /// The planned payment to show first: the oldest overdue, or the next due.
  Occurrence? _next;
  PlannedPayment? _nextPlan;
  ConsolidatedTotal? _netWorth;
  ConsolidatedTotal? _assets;
  bool _isHidden = false;

  /// What tunga noticed that a feature could help with, if anything.
  Suggestion? _suggestion;

  /// What's below the balance and actions comes up into place once, the
  /// first time Home shows: not again on coming back, a new tab, or new data.
  late final AnimationController _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final Animation<double> _entered = CurvedAnimation(
    parent: _entrance,
    curve: Curves.easeOutCubic,
  );
  bool _hasEntered = false;

  /// Net worth counts up once, as Home first shows, alongside the rest
  /// coming in; not again on a new tab or coming back.
  late final AnimationController _count = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
  );
  late final Animation<double> _counted = CurvedAnimation(
    parent: _count,
    curve: Curves.easeOutCubic,
  );

  @override
  void initState() {
    super.initState();
    _load();
    _loadPrivacy();
  }

  @override
  void dispose() {
    _entrance.dispose();
    _count.dispose();
    super.dispose();
  }

  /// [child] fading up a little into place as Home first shows.
  Widget _rise(Widget child) => FadeTransition(
    opacity: _entered,
    child: AnimatedBuilder(
      animation: _entered,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, 8 * (1 - _entered.value)),
        child: child,
      ),
      child: child,
    ),
  );

  /// Whether past texts were being imported when last heard.
  bool _wasImporting = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Home depends on the import, so this runs as it moves along. Once it's
    // done, the totals are final, so they're shown again.
    final isImporting = SmsHistoryScope.maybeOf(context)?.isRunning ?? false;
    if (_wasImporting && !isImporting) _load();
    _wasImporting = isImporting;
    // Waits while the splash screen covers Home; with animations off, it's
    // there at once.
    final isStill = MediaQuery.disableAnimationsOf(context);
    final isHeld =
        context
            .dependOnInheritedWidgetOfExactType<MotionHoldScope>()
            ?.notifier
            ?.isHeld ??
        false;
    if (!_hasEntered && (isStill || !isHeld)) {
      _hasEntered = true;
      if (isStill) {
        _entrance.value = 1;
        _count.value = 1;
      } else {
        _entrance.forward();
        _count.forward();
      }
    }
  }

  /// Accounts in the person's texts: found straight away where SMS access is
  /// allowed, otherwise after allowing it in message settings.
  Future<void> _findAccounts() async {
    final history = SmsHistoryScope.maybeOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    var found = await history?.findAccounts() ?? const <FoundAccount>[];
    if (found.isEmpty) {
      await navigator.push<void>(
        MaterialPageRoute(
          builder: (_) => MessageSettingsScreen(messages: widget.messages),
        ),
      );
      found = await history?.findAccounts() ?? const <FoundAccount>[];
    }
    if (!mounted) return;
    if (found.isEmpty) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'No accounts found in your texts yet. You can add one yourself.',
          ),
        ),
      );
      return;
    }
    await navigator.push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            AccountsFoundScreen(found: found, ledger: widget.ledger),
      ),
    );
    if (mounted) setState(_load);
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount ||
        oldWidget.reportingCurrency != widget.reportingCurrency) {
      _load();
    }
    // Insights can hide or show balances too.
    if (oldWidget.refreshCount != widget.refreshCount) _loadPrivacy();
  }

  void _load() {
    final accounts = widget.ledger.accounts();
    _accounts = [
      ...accounts.where((account) => account.isFavorite),
      ...accounts.where((account) => !account.isFavorite),
    ];
    // In one currency, with the cached rates. What can't be converted is
    // listed rather than guessed.
    final currency = widget.reportingCurrency;
    _netWorth = consolidate(
      widget.ledger.netWorth(),
      currency,
      widget.ledger.rates,
    );
    _assets = consolidate(
      widget.ledger.totalBalance(),
      currency,
      widget.ledger.rates,
    );
    // An opening balance is where an account started, not something that
    // happened.
    _recent = widget.ledger.activities(
      types: TransactionType.values.toSet()
        ..remove(TransactionType.openingBalance),
      limit: _recentSize,
    );
    _toSpend = loadToSpend(
      widget.ledger,
      DateTime.now(),
    ).currencies.firstOrNull;
    final plans = widget.ledger.plans;
    _next = plans.next();
    _nextPlan = _next == null ? null : plans.plan(_next!.planId);
    final book = widget.ledger.beneficiaries;
    // The most paid this past month, then the most recently paid, then anyone
    // else who's saved.
    final seen = <String>{};
    _recipients = [
      ...book.mostPaid(limit: _quickSendSize),
      ...book.recent(limit: _quickSendSize),
      ...book.active(),
    ].where((saved) => seen.add(saved.id)).take(_quickSendSize).toList();
    _suggestion = homeSuggestion(
      widget.ledger,
      now: DateTime.now(),
      currency: currency,
    );
  }

  /// Opens what [suggestion] offers; saving it settles the suggestion.
  Future<void> _act(Suggestion suggestion) async {
    await openSuggestion(
      context,
      widget.ledger,
      suggestion,
      monthStart: widget.monthStart,
    );
    if (mounted) setState(_load);
  }

  /// Puts away the suggestion showing, after [answer] records why. The next
  /// one waits its turn rather than taking its place straight away.
  void _answer(void Function(String key) answer) {
    final suggestion = _suggestion;
    if (suggestion == null) return;
    answer(suggestion.key);
    setState(() => _suggestion = null);
  }

  Future<void> _loadPrivacy() async {
    try {
      final isHidden = await widget.privacyStore.isHidden();
      if (mounted) setState(() => _isHidden = isHidden);
    } on Exception {
      // Balances show if the choice can't be read.
    }
  }

  Future<void> _togglePrivacy() async {
    final isHidden = !_isHidden;
    setState(() => _isHidden = isHidden);
    try {
      await widget.privacyStore.setHidden(isHidden);
    } on Exception {
      // It still applies until the app closes.
    }
  }

  /// Opens [account], its card's balance carried into the details.
  Future<void> _openAccount(TrackedAccount account) async {
    await pushAccount<void>(
      context,
      (_) => AccountDetailScreen(
        ledger: widget.ledger,
        accountId: account.id,
        payments: widget.payments,
      ),
    );
    if (mounted) setState(_load);
  }

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    const side = TungaSpacing.gutter;
    const gap = SizedBox(height: 28);
    // Sections sit inside the gutter; the account pager runs to the right edge
    // so the next card can peek.
    Widget inset(Widget child) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: side),
      child: child,
    );
    final menu = menuButton(context);
    return Scaffold(
      appBar: AppBar(
        leading: menu,
        leadingWidth: menu == null ? null : menuButtonWidth,
        titleSpacing: menu == null ? side : 12,
        title: TungaWordmark(height: 26),
        actions: [
          ListenableBuilder(
            listenable: widget.ledger.serviceNotices,
            builder: (context, _) => _HeaderButton(
              icon: Icons.notifications_none,
              tooltip: 'Notifications',
              // Unread notices, and transactions waiting to be confirmed.
              unreadCount:
                  widget.ledger.serviceNotices.unreadCount +
                  widget.ledger.countNeedingReview() +
                  newAccountAlerts(widget.ledger).length +
                  widget.ledger.plans
                      .paymentsOpenUpTo(widget.ledger.plans.today)
                      .length +
                  widget.ledger.plans.suggestions().length +
                  widget.ledger.loanPayouts().length +
                  widget.ledger.loanCollectionOffers().length +
                  widget.ledger.budgets.overReminders().length,
              onPressed: () => _push(
                ServiceNoticesScreen(
                  notices: widget.ledger.serviceNotices,
                  ledger: widget.ledger,
                  payments: widget.payments,
                ),
              ),
            ),
          ),
          const SizedBox(width: TungaSpacing.base),
          _HeaderButton(
            icon: Icons.person_outline,
            tooltip: 'Settings',
            onPressed: widget.onProfile,
          ),
          const SizedBox(width: side),
        ],
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          // Clear of the floating bar, with content scrolling under it.
          padding: EdgeInsets.only(
            top: TungaSpacing.base,
            bottom: MediaQuery.paddingOf(context).bottom + TungaSpacing.base,
          ),
          children: [
            inset(const AppUpdateNotice()),
            // No net worth of zero before there's anything to add up.
            if (_accounts.isEmpty)
              inset(
                _StartsHere(
                  onAdd: () => _push(AccountFormScreen(ledger: widget.ledger)),
                  onFind: _findAccounts,
                ),
              )
            else ...[
              inset(
                _NetWorthHero(
                  netWorth: _netWorth!,
                  assets: _assets!,
                  isHidden: _isHidden,
                  onTogglePrivacy: _togglePrivacy,
                  counting: _counted,
                ),
              ),
              Settle(
                child: switch (_toSpend) {
                  final figures? when figures.isAvailable => Padding(
                    padding: const EdgeInsets.only(top: 18),
                    child: inset(
                      _SpendToday(
                        figures: figures,
                        isHidden: _isHidden,
                        onTap: widget.onViewToSpend,
                      ),
                    ),
                  ),
                  _ => null,
                },
              ),
              Settle(
                child: switch (SmsHistoryScope.maybeOf(context)) {
                  final history? when history.isRunning => inset(
                    _StillImporting(history: history),
                  ),
                  _ => null,
                },
              ),
            ],
            const SizedBox(height: 22),
            inset(
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _QuickAction(
                    label: 'Send',
                    icon: Icons.send_outlined,
                    onTap: widget.onSendMoney,
                  ),
                  _QuickAction(
                    label: 'Scan QR',
                    icon: Icons.qr_code_scanner,
                    onTap: widget.onScanQr,
                  ),
                  _QuickAction(
                    label: 'Pay',
                    icon: Icons.receipt_long_outlined,
                    onTap: widget.onPay,
                  ),
                  _QuickAction(
                    label: 'Airtime',
                    icon: Icons.phone_outlined,
                    onTap: widget.onAirtime,
                  ),
                  _QuickAction(
                    label: 'Record',
                    semanticLabel: 'Record a transaction',
                    icon: Icons.add_circle_outline,
                    onTap: () =>
                        _push(AddTransactionScreen(ledger: widget.ledger)),
                  ),
                ],
              ),
            ),
            // Shown at once: the balance and what can be done. The rest
            // comes up into place together, once.
            _rise(
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_accounts.isNotEmpty) ...[
                    gap,
                    inset(
                      _SectionHeading(
                        'Accounts',
                        onViewAll: () => _push(
                          AccountsScreen(
                            ledger: widget.ledger,
                            payments: widget.payments,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: TungaSpacing.base + 4),
                    Padding(
                      padding: const EdgeInsets.only(left: side),
                      child: _AccountCarousel(
                        accounts: _accounts,
                        isHidden: _isHidden,
                        rightInset: side,
                        onOpen: _openAccount,
                      ),
                    ),
                  ],
                  Settle(
                    child: switch (_suggestion) {
                      final suggestion? => Column(
                        children: [
                          gap,
                          inset(
                            SuggestionBanner(
                              suggestion: suggestion,
                              isHidden: _isHidden,
                              onAct: () => _act(suggestion),
                              onSnooze: () =>
                                  _answer(widget.ledger.discovery.snooze),
                              onDismiss: () =>
                                  _answer(widget.ledger.discovery.dismiss),
                            ),
                          ),
                        ],
                      ),
                      null => null,
                    },
                  ),
                  gap,
                  inset(
                    _SectionHeading(
                      'Quick send',
                      onViewAll: () => _push(
                        BeneficiariesScreen(
                          ledger: widget.ledger,
                          payments: widget.payments,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: TungaSpacing.base + 4),
                  _QuickSend(
                    side: side,
                    recipients: _recipients,
                    onSendTo: (recipient) async {
                      final chosen = await chooseDestination(
                        context,
                        recipient,
                      );
                      if (chosen != null && mounted) widget.onSendTo(chosen);
                    },
                    onAdd: () =>
                        _push(BeneficiaryFormScreen(ledger: widget.ledger)),
                  ),
                  gap,
                  inset(
                    _SectionHeading(
                      'Recent transactions',
                      onViewAll: widget.onViewActivities,
                    ),
                  ),
                  const SizedBox(height: TungaSpacing.fine),
                  inset(
                    _RecentTransactions(
                      items: _recent,
                      isHidden: _isHidden,
                      onOpen: (item) => _push(
                        TransactionDetailScreen(
                          ledger: widget.ledger,
                          transactionId: item.id,
                        ),
                      ),
                    ),
                  ),
                  if ((_next, _nextPlan) case (final next?, final plan?)) ...[
                    gap,
                    inset(
                      _SectionHeading(
                        'Coming up',
                        onViewAll: () => _push(
                          PlannedPaymentsScreen(
                            ledger: widget.ledger,
                            payments: widget.payments,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: TungaSpacing.fine),
                    inset(
                      _ComingUp(
                        plan: plan,
                        occurrence: next,
                        today: widget.ledger.plans.today,
                        icon: planIcon(widget.ledger, plan),
                        isHidden: _isHidden,
                        onOpen: () => _push(
                          PlanDetailScreen(
                            ledger: widget.ledger,
                            planId: plan.id,
                            payments: widget.payments,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A round outlined button in the header. With no [onPressed], it isn't
/// available yet.
class _HeaderButton extends StatelessWidget {
  const _HeaderButton({
    required this.icon,
    required this.tooltip,
    this.onPressed,
    this.unreadCount = 0,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final int unreadCount;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: unreadCount == 0
          ? Icon(icon, size: 20)
          : Semantics(
              label: '$unreadCount new',
              child: Badge.count(
                count: unreadCount,
                child: Icon(icon, size: 20),
              ),
            ),
      style: IconButton.styleFrom(
        fixedSize: const Size.square(TungaSpacing.tapTarget),
        foregroundColor: TungaColors.text,
        side: BorderSide(color: TungaColors.border),
        disabledForegroundColor: TungaColors.tertiaryText,
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title, {this.onViewAll});

  final String title;
  final VoidCallback? onViewAll;

  @override
  Widget build(BuildContext context) {
    final heading = Semantics(
      header: true,
      child: Text(title, style: TungaText.sectionTitle),
    );
    if (onViewAll == null) return heading;
    // Wraps onto two lines rather than overflowing at large text.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        heading,
        TextButton.icon(
          onPressed: onViewAll,
          iconAlignment: IconAlignment.end,
          style: TextButton.styleFrom(
            foregroundColor: TungaColors.secondaryText,
            textStyle: TungaText.bodySmall,
            minimumSize: const Size(0, TungaSpacing.tapTarget),
            padding: const EdgeInsets.only(left: TungaSpacing.base),
          ),
          // The arrow is drawn with space around it, so this brings its tip to
          // the right margin.
          icon: Transform.translate(
            offset: const Offset(6, 0),
            child: const Icon(Icons.chevron_right, size: 20),
          ),
          label: const Text('View all'),
        ),
      ],
    );
  }
}

/// Net worth on the ground: an overline, the figure beside its currency, the
/// age of any rates, then assets and liabilities in two columns.
/// What's left of today's budget, as a pill under net worth that opens the
/// full working: what was safe to spend this morning, shared over the days
/// left, less what's been spent today.
class _SpendToday extends StatelessWidget {
  const _SpendToday({
    required this.figures,
    required this.isHidden,
    required this.onTap,
  });

  final ToSpendFigures figures;
  final bool isHidden;
  final VoidCallback? onTap;

  String _money(int minor) => isHidden
      ? '${figures.currency} $hiddenAmount'
      : formatMoney(minor, figures.currency);

  @override
  Widget build(BuildContext context) {
    final shortfall = figures.shortfallMinor!;
    final left = figures.leftTodayMinor!;
    // Short is about the whole cycle; over is about today's budget.
    final isWarning = shortfall > 0 || left < 0;
    // Without a cushion or an essential budget, it leaves something out.
    final text = shortfall > 0
        ? "You're short ${_money(shortfall)}"
        : left < 0
        ? '${_money(-left)} over today'
        : 'You can spend ${figures.isProvisional ? 'about ' : ''}'
              '${_money(left)} today';
    final background = isWarning
        ? TungaColors.warningSurface
        : TungaColors.primary;
    final foreground = isWarning ? TungaColors.warningText : Colors.white;
    return Align(
      alignment: Alignment.centerLeft,
      child: Semantics(
        button: onTap != null,
        label: spokenAmount(text),
        excludeSemantics: true,
        child: PressScale(
          scale: 0.97,
          builder: (onHighlightChanged) => Material(
            color: background,
            shape: const StadiumBorder(),
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onTap,
              onHighlightChanged: onTap == null ? null : onHighlightChanged,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  minHeight: TungaSpacing.touchTarget,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (isWarning) ...[
                        Icon(Icons.error_outline, size: 18, color: foreground),
                        const SizedBox(width: 6),
                      ],
                      Flexible(
                        child: Text(
                          text,
                          style: TungaText.body.copyWith(
                            fontSize: 15,
                            color: foreground,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: 4),
                        Icon(Icons.chevron_right, size: 18, color: foreground),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NetWorthHero extends StatelessWidget {
  const _NetWorthHero({
    required this.netWorth,
    required this.assets,
    required this.isHidden,
    required this.onTogglePrivacy,
    required this.counting,
  });

  /// How far the first count up has come; done, new amounts fade in.
  final Animation<double> counting;

  final ConsolidatedTotal netWorth;
  final ConsolidatedTotal assets;
  final bool isHidden;
  final VoidCallback onTogglePrivacy;

  String _money(int minor, String currency) =>
      isHidden ? '$currency $hiddenAmount' : formatMoney(minor, currency);

  @override
  Widget build(BuildContext context) {
    final total = netWorth.total;
    final liabilities = assets.total - total;
    final missing = {...netWorth.missing, ...assets.missing}.toList()..sort();
    final ratesAsOf = netWorth.ratesAsOf;
    // Converted totals say how old their rates are, and an incomplete one says
    // what it leaves out.
    final note = missing.isNotEmpty
        ? 'Leaves out ${missing.join(', ')}: no rate yet'
        : ratesAsOf == null
        ? null
        : 'Rates from ${formatDate(ratesAsOf.toLocal())}';
    final figure = isHidden
        ? hiddenAmount
        : formatMoney(
            total.minor,
            total.currency,
          ).replaceFirst('${total.currency} ', '');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: 'Assets minus liabilities',
                triggerMode: TooltipTriggerMode.tap,
                child: Text(
                  'NET WORTH',
                  semanticsLabel: 'Net worth',
                  style: TungaText.overline,
                ),
              ),
            ),
            IconButton(
              onPressed: onTogglePrivacy,
              tooltip: isHidden ? 'Show balances' : 'Hide balances',
              icon: Icon(
                isHidden
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                size: 20,
              ),
              style: IconButton.styleFrom(
                foregroundColor: TungaColors.secondaryText,
              ),
            ),
          ],
        ),
        Semantics(
          label: spokenAmount(
            'Net worth, ${_money(total.minor, total.currency)}',
          ),
          excludeSemantics: true,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 8, right: 6),
                  child: Text(total.currency, style: TungaText.currencyPrefix),
                ),
                // Shown as it is, and fading into a new amount when it
                // changes; hiding or showing balances is at once.
                if (isHidden)
                  Text(figure, maxLines: 1, style: TungaText.hero)
                else
                  AnimatedBuilder(
                    animation: counting,
                    builder: (context, _) {
                      String shown(int minor) => formatMoney(
                        minor,
                        total.currency,
                      ).replaceFirst('${total.currency} ', '');
                      Text draw(String text) =>
                          Text(text, maxLines: 1, style: TungaText.hero);
                      return counting.isCompleted
                          ? FigureSwap(text: shown(total.minor), draw: draw)
                          : draw(shown((total.minor * counting.value).round()));
                    },
                  ),
              ],
            ),
          ),
        ),
        if (note != null) ...[
          const SizedBox(height: TungaSpacing.fine),
          Text(note, style: TungaText.caption),
        ],
        const SizedBox(height: 18),
        Divider(color: TungaColors.border),
        const SizedBox(height: 14),
        _TwoColumns(
          left: ('Assets', _money(assets.total.minor, assets.total.currency)),
          right: (
            'Liabilities',
            _money(liabilities.minor, liabilities.currency),
          ),
        ),
      ],
    );
  }
}

/// Two labelled figures split by a vertical hairline.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.left, required this.right});

  final (String, String) left;
  final (String, String) right;

  @override
  Widget build(BuildContext context) {
    Widget column((String, String) part) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _FitLine(part.$1, style: TungaText.caption),
        const SizedBox(height: 2),
        _FitLine(part.$2, style: TungaText.figure),
      ],
    );
    return IntrinsicHeight(
      child: Row(
        children: [
          Expanded(child: column(left)),
          VerticalDivider(width: 33, color: TungaColors.border),
          Expanded(child: column(right)),
        ],
      ),
    );
  }
}

/// One line of text, scaled down rather than cut off when it's too wide.
class _FitLine extends StatelessWidget {
  const _FitLine(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Text(
      text,
      maxLines: 1,
      style: style,
      semanticsLabel: spokenAmount(text),
    ),
  );
}

/// Home before there are any accounts: where to begin, rather than a net
/// worth of zero.
class _StartsHere extends StatelessWidget {
  const _StartsHere({required this.onAdd, required this.onFind});

  final VoidCallback onAdd;
  final VoidCallback onFind;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: TungaSpacing.base),
        Text('Your money\nstarts here.', style: TungaText.screenTitle),
        const SizedBox(height: 10),
        Text(
          'Add the accounts you use, or let tunga find them in your payment '
          'texts.',
          style: TungaText.body.copyWith(color: TungaColors.secondaryText),
        ),
        const SizedBox(height: TungaSpacing.screen),
        FilledButton(onPressed: onAdd, child: const Text('Add an account')),
        const SizedBox(height: TungaSpacing.base),
        OutlinedButton(
          onPressed: onFind,
          child: const Text('Find accounts from SMS'),
        ),
      ],
    );
  }
}

/// While past texts are still being imported: totals will change, so they
/// aren't taken as final.
class _StillImporting extends StatelessWidget {
  const _StillImporting({required this.history});

  final SmsHistoryController history;

  @override
  Widget build(BuildContext context) {
    final total = history.total;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            total == 0
                ? 'Still importing your texts. Totals will change until '
                      'it\'s done.'
                : 'Still importing your texts: ${_count(history.done)} '
                      'of ${_count(total)}. Totals will change until '
                      'it\'s done.',
            style: TungaText.caption.copyWith(color: TungaColors.secondaryText),
          ),
          const SizedBox(height: TungaSpacing.fine),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: total == 0
                  ? (MediaQuery.disableAnimationsOf(context) ? 0 : null)
                  : history.done / total,
              minHeight: 3,
              color: TungaColors.primary,
              backgroundColor: TungaColors.raised,
            ),
          ),
        ],
      ),
    );
  }
}

/// The accounts, one card at a time, with the next one's edge peeking in at
/// the right. Swiping slides the top card away and brings the next one in,
/// showing its details as it arrives.
class _AccountCarousel extends StatefulWidget {
  const _AccountCarousel({
    required this.accounts,
    required this.isHidden,
    required this.onOpen,
    required this.rightInset,
  });

  final List<TrackedAccount> accounts;
  final bool isHidden;

  final ValueChanged<TrackedAccount> onOpen;

  /// The gutter on the right, which the last card stops at.
  final double rightInset;

  @override
  State<_AccountCarousel> createState() => _AccountCarouselState();
}

class _AccountCarouselState extends State<_AccountCarousel>
    with SingleTickerProviderStateMixin {
  /// How much narrower the top card is than the space, when another follows.
  static const double _peek = 24;

  /// The space between one card and the next.
  static const double _gap = 12;

  /// The most dots shown under the cards, so many accounts still fit a row.
  static const int _maxDots = 7;

  static final SpringDescription _spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 170,
    ratio: 0.8,
  );

  /// Which card is on top: 1.5 is halfway from the second to the third.
  late final AnimationController _position = AnimationController.unbounded(
    vsync: this,
  );

  int get _lastPage => widget.accounts.length - 1;

  @override
  void didUpdateWidget(_AccountCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_position.value > _lastPage) {
      _position.stop();
      _position.value = _lastPage.toDouble();
    }
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  void _drag(DragUpdateDetails details, double cardWidth) {
    _position.stop();
    _position.value = (_position.value - details.primaryDelta! / cardWidth)
        .clamp(0.0, _lastPage.toDouble());
  }

  void _release(DragEndDetails details, double cardWidth) {
    final pagesPerSecond = -details.primaryVelocity! / cardWidth;
    final from = _position.value;
    // A quick flick moves on even when the card has barely moved.
    final target = (from + pagesPerSecond * 0.2)
        .round()
        .clamp(from.floor(), from.ceil())
        .clamp(0, _lastPage);
    _settle(target, pagesPerSecond);
  }

  void _settle(int target, [double velocity = 0]) {
    final end = target.toDouble();
    if (MediaQuery.disableAnimationsOf(context)) {
      _position.value = end;
      return;
    }
    _position
        .animateWith(SpringSimulation(_spring, _position.value, end, velocity))
        .then((_) {
          // The spring stops very close to its end, so finish exactly on it.
          if (mounted) _position.value = end;
        });
  }

  /// One card, placed by [distance]: how far it is from being on top. Below
  /// zero it's on its way out to the left, and above zero it's waiting to the
  /// right.
  Widget _card(TrackedAccount account, double distance, double cardWidth) {
    final isLeaving = distance < 0;
    final step = cardWidth + _gap;
    // Details appear in the last part of the way in, so a card waiting at
    // the edge is only an edge.
    final detail = isLeaving ? 1.0 : (1 - distance / 0.6).clamp(0.0, 1.0);
    final card = _AccountCard(
      // The same card stays the same as it moves, so nothing restarts.
      key: ValueKey(account.id),
      account: account,
      isHidden: widget.isHidden,
      detail: detail,
      onTap: distance == 0 ? () => widget.onOpen(account) : null,
    );
    return Positioned(
      left: 0,
      top: 0,
      bottom: 0,
      width: cardWidth,
      child: Opacity(
        opacity: isLeaving ? (1 + distance).clamp(0.0, 1.0) : 1,
        child: Transform.translate(
          offset: Offset(distance * step, 0),
          child: IgnorePointer(ignoring: distance != 0, child: card),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.accounts.length;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // 72 tall at normal text, and taller rather than cut off at large text.
    final double height = scale > 1.5
        ? 32 + 60 * scale
        : 24 + math.max(48.0, 40 * scale);
    return LayoutBuilder(
      builder: (context, constraints) {
        // The space runs to the screen's edge; the top card stops at the
        // gutter, short of it by the peek when another card follows.
        final space = constraints.maxWidth - widget.rightInset;
        return AnimatedBuilder(
          animation: _position,
          builder: (context, _) {
            final position = _position.value;
            final page = position.round();
            // Many accounts show a window of dots around the one on top.
            final firstDot = (page - _maxDots ~/ 2).clamp(
              0,
              math.max(0, count - _maxDots),
            );
            final following = (_lastPage - position).clamp(0.0, 1.0);
            final cardWidth = space - _peek * following;
            final visible = <Widget>[
              for (var index = count - 1; index >= 0; index--)
                if (index - position > -1 && index - position < 2)
                  _card(widget.accounts[index], index - position, cardWidth),
            ];
            return Column(
              children: [
                Semantics(
                  container: true,
                  value: '${page + 1} of $count',
                  onScrollLeft: page < _lastPage
                      ? () => _settle(page + 1)
                      : null,
                  onScrollRight: page > 0 ? () => _settle(page - 1) : null,
                  child: GestureDetector(
                    onHorizontalDragUpdate: count > 1
                        ? (details) => _drag(details, cardWidth)
                        : null,
                    onHorizontalDragEnd: count > 1
                        ? (details) => _release(details, cardWidth)
                        : null,
                    child: SizedBox(
                      height: height,
                      width: double.infinity,
                      child: Stack(clipBehavior: Clip.none, children: visible),
                    ),
                  ),
                ),
                if (count > 1) ...[
                  const SizedBox(height: TungaSpacing.base + 4),
                  Padding(
                    padding: EdgeInsets.only(right: widget.rightInset),
                    child: ExcludeSemantics(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          for (
                            var dot = firstDot;
                            dot < firstDot + math.min(count, _maxDots);
                            dot++
                          )
                            _Dot(
                              nearness: (1 - (position - dot).abs()).clamp(
                                0.0,
                                1.0,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        );
      },
    );
  }
}

/// A dot that stretches into an accent bar as its account comes to the top.
class _Dot extends StatelessWidget {
  const _Dot({required this.nearness});

  final double nearness;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: 3),
    width: 6 + 14 * nearness,
    height: 6,
    decoration: BoxDecoration(
      color: Color.lerp(
        TungaColors.secondaryText.withValues(alpha: 0.35),
        TungaColors.primary,
        nearness,
      ),
      borderRadius: BorderRadius.circular(3),
    ),
  );
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    super.key,
    required this.account,
    required this.isHidden,
    required this.detail,
    required this.onTap,
  });

  final TrackedAccount account;
  final bool isHidden;

  /// How much of the card's details show, from 0 to 1.
  final double detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final isStill = MediaQuery.disableAnimationsOf(context);
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      side: BorderSide(color: TungaColors.border),
    );
    // A card waiting at the edge is only an edge, so it has nothing to read.
    if (detail == 0) {
      return Material(color: TungaColors.card, shape: shape);
    }
    final subtitle = accountSubtitle(account);
    final balance = isHidden
        ? '${account.currency} $hiddenAmount'
        : formatMoney(account.balanceMinor, account.currency);
    final amount = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerRight,
      // A new balance fades in where the old one was; hiding is at once.
      child: isHidden
          ? Text(balance, maxLines: 1, style: TungaText.figure)
          : FigureSwap(
              text: balance,
              alignment: Alignment.centerRight,
              draw: (text) => Text(text, maxLines: 1, style: TungaText.figure),
            ),
    );
    // Settles in a little under a finger, and back when it lets go or the
    // touch turns into a swipe.
    return PressScale(
      builder: (onHighlightChanged) => Material(
        color: TungaColors.card,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: Semantics(
          button: true,
          label: spokenAmount('${account.name}, $subtitle, $balance'),
          excludeSemantics: true,
          child: InkWell(
            onTap: onTap,
            onHighlightChanged: onTap == null ? null : onHighlightChanged,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Center(
                child: Opacity(
                  opacity: detail,
                  child: AmountRow(
                    details: Row(
                      children: [
                        AccountIcon(
                          account: account,
                          background: TungaColors.iconTint,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                account.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TungaText.body.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                subtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TungaText.caption,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    // The card on top, showing its balance, carries it into
                    // the details; with animations off, nothing flies.
                    amount: onTap != null && !isHidden && !isStill
                        ? AccountBalanceHero(
                            accountId: account.id,
                            figure: Text(
                              balance,
                              maxLines: 1,
                              style: TungaText.figure,
                            ),
                            child: amount,
                          )
                        : amount,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Saved recipients as circles, scrolling sideways, then a way to add one.
class _QuickSend extends StatelessWidget {
  const _QuickSend({
    required this.side,
    required this.recipients,
    required this.onSendTo,
    required this.onAdd,
  });

  final double side;
  final List<Beneficiary> recipients;
  final ValueChanged<Beneficiary> onSendTo;
  final VoidCallback onAdd;

  static const double _diameter = 52;

  @override
  Widget build(BuildContext context) {
    // Grows with the text, so a name keeps its room at large sizes.
    final width = MediaQuery.textScalerOf(context).scale(68);
    Widget circle({
      required Widget avatar,
      required String label,
      required String semantics,
      required VoidCallback onTap,
    }) => Semantics(
      button: true,
      label: semantics,
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: TungaSpacing.fine),
            child: Column(
              children: [
                avatar,
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TungaText.caption.copyWith(
                    color: TungaColors.softText,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.symmetric(horizontal: side - 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final recipient in recipients)
            circle(
              avatar: Container(
                width: _diameter,
                height: _diameter,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: TungaColors.raised,
                  shape: BoxShape.circle,
                  border: Border.all(color: TungaColors.border),
                ),
                child: Text(
                  initialsOf(recipient.displayName),
                  style: TungaText.initials,
                ),
              ),
              label: recipient.displayName.split(' ').first,
              semantics:
                  '${recipient.displayName}, ${recipient.destinationLabel}',
              onTap: () => onSendTo(recipient),
            ),
          circle(
            avatar: DashedOutline(
              color: TungaColors.secondaryText,
              radius: _diameter / 2,
              child: SizedBox.square(
                dimension: _diameter,
                child: Icon(Icons.add, color: TungaColors.primary),
              ),
            ),
            label: 'Add',
            semantics: 'Add',
            onTap: onAdd,
          ),
        ],
      ),
    );
  }
}

class _RecentTransactions extends StatelessWidget {
  const _RecentTransactions({
    required this.items,
    required this.isHidden,
    required this.onOpen,
  });

  final List<ActivityItem> items;
  final bool isHidden;
  final ValueChanged<ActivityItem> onOpen;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base),
        child: Text('No transactions yet.', style: TungaText.bodySmall),
      );
    }
    final now = DateTime.now();
    // Flat rows, each under a hairline.
    return Column(
      children: [
        for (final item in items) ...[
          Divider(color: TungaColors.border),
          ActivityTile(
            icon: itemIcon(item),
            leading: itemLeading(item),
            title: itemListTitle(item),
            subtitle: withConversion(
              formatActivityWhen(item.occurredAt, now),
              item,
            ),
            status: item.needsReview ? 'Check this' : evidenceLabel(item),
            isWarning: item.needsReview,
            amount: isHidden ? hiddenAmount : itemAmount(item),
            isPositive: itemIsPositive(item),
            padding: const EdgeInsets.symmetric(vertical: 12),
            onTap: () => onOpen(item),
          ),
        ],
      ],
    );
  }
}

/// One of the quick actions: an icon tile and a label. With no [onTap], it
/// isn't available yet, and shows a dashed outline.
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.label,
    required this.icon,
    this.onTap,
    this.semanticLabel,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final String? semanticLabel;

  static const double _tile = 52;

  @override
  Widget build(BuildContext context) {
    final isAvailable = onTap != null;
    final radius = BorderRadius.circular(TungaSpacing.tileRadius);
    final glyph = Icon(
      icon,
      size: 22,
      color: isAvailable ? TungaColors.primary : TungaColors.tertiaryText,
    );
    final tile = isAvailable
        ? Container(
            width: _tile,
            height: _tile,
            decoration: BoxDecoration(
              color: TungaColors.iconTint,
              border: Border.all(color: TungaColors.border),
              shape: BoxShape.circle,
            ),
            child: glyph,
          )
        : DashedOutline(
            color: TungaColors.tertiaryText,
            radius: _tile / 2,
            child: SizedBox.square(dimension: _tile, child: glyph),
          );
    return Expanded(
      child: Semantics(
        button: true,
        enabled: isAvailable,
        label: semanticLabel ?? label,
        excludeSemantics: true,
        // Smaller than a card, so it settles a little further.
        child: PressScale(
          scale: 0.95,
          builder: (onHighlightChanged) => InkWell(
            onTap: onTap,
            onHighlightChanged: isAvailable ? onHighlightChanged : null,
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: TungaSpacing.fine),
              child: Column(
                children: [
                  tile,
                  const SizedBox(height: TungaSpacing.base),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      label,
                      maxLines: 1,
                      style: TungaText.caption.copyWith(
                        color: isAvailable
                            ? TungaColors.softText
                            : TungaColors.tertiaryText,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The planned payment to deal with first: what, when, and how much.
class _ComingUp extends StatelessWidget {
  const _ComingUp({
    required this.plan,
    required this.occurrence,
    required this.today,
    required this.icon,
    required this.isHidden,
    required this.onOpen,
  });

  final PlannedPayment plan;
  final Occurrence occurrence;
  final IconData icon;
  final DateTime today;

  final bool isHidden;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final amount = isHidden
        ? '${occurrence.currency} $hiddenAmount'
        : formatMoney(occurrence.remainingMinor, occurrence.currency);
    return ActivityTile(
      // Lines up with the other sections, as Recent transactions does.
      padding: const EdgeInsets.symmetric(vertical: 12),
      icon: icon,
      leading: switch (planBrand(plan)) {
        final brand? when brand.hasMark => BrandIcon(brand: brand),
        _ => null,
      },
      title: plan.title,
      subtitle: occurrenceLabel(occurrence, today),
      isWarning: occurrence.status == OccurrenceStatus.overdue,
      amount: amount,
      isPositive: false,
      onTap: onOpen,
    );
  }
}

/// A count, such as `1,240`.
String _count(int n) =>
    '$n'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
