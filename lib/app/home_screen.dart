import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../fx/consolidated_total.dart';
import '../accounts/account_detail_screen.dart';
import '../accounts/account_form_screen.dart';
import '../accounts/account_labels.dart';
import '../accounts/accounts_screen.dart';
import '../accounts/amount_row.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_form_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../beneficiaries/destination_picker.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../notifications/service_notices_screen.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/ranga_theme.dart';
import '../updates/app_update_notice.dart';
import '../transactions/activity_labels.dart';
import '../transactions/activity_summary.dart';
import '../transactions/activity_tile.dart';
import '../transactions/add_transaction_screen.dart';
import '../transactions/transaction_detail_screen.dart';
import '../widgets/ranga_wordmark.dart';
import '../widgets/person_avatar.dart';

/// Remembers whether balances are hidden on Home.
abstract class BalancePrivacyStore {
  Future<bool> isHidden();

  Future<void> setHidden(bool isHidden);
}

class SecureBalancePrivacyStore implements BalancePrivacyStore {
  const SecureBalancePrivacyStore({
    this._storage = const FlutterSecureStorage(),
  });

  static const String _key = 'ranga_balances_hidden_v1';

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
    required this.onAirtime,
    required this.onProfile,
    required this.onViewActivities,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.refreshCount = 0,
    this.reportingCurrency = 'RWF',
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final VoidCallback onSendMoney;
  final ValueChanged<Beneficiary> onSendTo;
  final VoidCallback onPay;
  final VoidCallback onAirtime;
  final VoidCallback onProfile;
  final VoidCallback onViewActivities;
  final BalancePrivacyStore privacyStore;

  /// When this changes, the screen loads its data again.
  final int refreshCount;

  /// The currency net worth is shown in.
  final String reportingCurrency;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const int _carouselSize = 5;
  static const int _quickSendSize = 5;
  static const int _recentSize = 5;

  List<TrackedAccount> _accounts = const [];
  List<Beneficiary> _recipients = const [];
  List<ActivityItem> _recent = const [];
  ConsolidatedTotal? _netWorth;
  ConsolidatedTotal? _assets;
  bool _isHidden = false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadPrivacy();
  }

  @override
  void didUpdateWidget(HomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount ||
        oldWidget.reportingCurrency != widget.reportingCurrency) {
      _load();
    }
  }

  void _load() {
    final accounts = widget.ledger.accounts();
    _accounts = [
      ...accounts.where((account) => account.isFavorite),
      ...accounts.where((account) => !account.isFavorite),
    ].take(_carouselSize).toList();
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
    final book = widget.ledger.beneficiaries;
    // The most recently paid, then anyone else who's saved.
    final recent = book.recent(limit: _quickSendSize);
    final recentIds = {for (final saved in recent) saved.id};
    _recipients = [
      ...recent,
      ...book.active().where((saved) => !recentIds.contains(saved.id)),
    ].take(_quickSendSize).toList();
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

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: RangaSpacing.screen + RangaSpacing.base);
    return Scaffold(
      appBar: AppBar(
        title: RangaWordmark(height: 28),
        actions: [
          ListenableBuilder(
            listenable: widget.ledger.serviceNotices,
            builder: (context, _) => _HeaderButton(
              icon: Icons.notifications_none,
              tooltip: 'Notifications',
              unreadCount: widget.ledger.serviceNotices.unreadCount,
              onPressed: () => _push(
                ServiceNoticesScreen(notices: widget.ledger.serviceNotices),
              ),
            ),
          ),
          const SizedBox(width: RangaSpacing.base),
          _HeaderButton(
            icon: Icons.person_outline,
            tooltip: 'Profile',
            onPressed: widget.onProfile,
          ),
          const SizedBox(width: RangaSpacing.screen),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            RangaSpacing.screen,
            RangaSpacing.base,
            RangaSpacing.screen,
            RangaSpacing.screen,
          ),
          children: [
            const AppUpdateNotice(),
            _NetWorthCard(
              netWorth: _netWorth!,
              assets: _assets!,
              isHidden: _isHidden,
              onTogglePrivacy: _togglePrivacy,
            ),
            gap,
            _SectionHeading(
              'Accounts',
              onViewAll: () => _push(
                AccountsScreen(
                  ledger: widget.ledger,
                  payments: widget.payments,
                ),
              ),
            ),
            if (_accounts.isEmpty)
              _NoAccounts(
                onAdd: () => _push(AccountFormScreen(ledger: widget.ledger)),
              )
            else
              _AccountCarousel(
                accounts: _accounts,
                isHidden: _isHidden,
                onOpen: (account) => _push(
                  AccountDetailScreen(
                    ledger: widget.ledger,
                    accountId: account.id,
                    payments: widget.payments,
                  ),
                ),
              ),
            gap,
            _SectionHeading(
              'Quick send',
              onViewAll: () => _push(
                BeneficiariesScreen(
                  ledger: widget.ledger,
                  payments: widget.payments,
                ),
              ),
            ),
            _QuickSend(
              recipients: _recipients,
              onSendTo: (recipient) async {
                final chosen = await chooseDestination(context, recipient);
                if (chosen != null && mounted) widget.onSendTo(chosen);
              },
              onAdd: () => _push(BeneficiaryFormScreen(ledger: widget.ledger)),
            ),
            gap,
            const _SectionHeading('Quick actions'),
            const SizedBox(height: RangaSpacing.base),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _QuickAction(
                    label: 'Send\nmoney',
                    icon: Icons.send_outlined,
                    onTap: widget.onSendMoney,
                  ),
                  const _QuickAction(
                    label: 'Scan QR',
                    icon: Icons.qr_code_scanner,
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
                    label: 'Add\ntransaction',
                    icon: Icons.add_circle_outline,
                    isLast: true,
                    onTap: () =>
                        _push(AddTransactionScreen(ledger: widget.ledger)),
                  ),
                ],
              ),
            ),
            gap,
            _SectionHeading(
              'Recent transactions',
              onViewAll: widget.onViewActivities,
            ),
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
          ],
        ),
      ),
    );
  }
}

/// A round button in the header. With no [onPressed], it isn't available yet.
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
          ? Icon(icon)
          : Semantics(
              label: '$unreadCount unread service notices',
              child: Badge.count(count: unreadCount, child: Icon(icon)),
            ),
      style: IconButton.styleFrom(
        backgroundColor: RangaColors.iconTint,
        foregroundColor: RangaColors.text,
        disabledBackgroundColor: RangaColors.iconTint.withValues(alpha: 0.4),
        disabledForegroundColor: RangaColors.text.withValues(alpha: 0.4),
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
    final heading = Text(
      title,
      style: Theme.of(context).textTheme.titleLarge
          ?.copyWith(fontWeight: FontWeight.w700),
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
            foregroundColor: RangaColors.secondaryText,
            padding: const EdgeInsets.only(left: RangaSpacing.base),
          ),
          // The arrow is drawn with space around it, so this brings its tip to
          // the right margin.
          icon: Transform.translate(
            offset: const Offset(6, 0),
            child: const Icon(Icons.chevron_right),
          ),
          label: const Text('View all'),
        ),
      ],
    );
  }
}

class _NetWorthCard extends StatelessWidget {
  const _NetWorthCard({
    required this.netWorth,
    required this.assets,
    required this.isHidden,
    required this.onTogglePrivacy,
  });

  final ConsolidatedTotal netWorth;
  final ConsolidatedTotal assets;
  final bool isHidden;
  final VoidCallback onTogglePrivacy;

  String _money(int minor, String currency) =>
      isHidden ? '$currency ••••••' : formatMoney(minor, currency);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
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
    final faint = Colors.white.withValues(alpha: 0.18);
    return Material(
      color: RangaColors.primaryFill,
      borderRadius: BorderRadius.circular(RangaSpacing.cardRadius + 4),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // Two waves in the corner, in solid colors: the design is flat.
          const Positioned.fill(child: CustomPaint(painter: _WavesPainter())),
          Padding(
            padding: const EdgeInsets.all(RangaSpacing.screen + 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        border: Border.all(color: faint),
                        borderRadius: BorderRadius.circular(
                          RangaSpacing.smallRadius,
                        ),
                      ),
                      child: const Icon(
                        Icons.layers_outlined,
                        color: Colors.white,
                      ),
                    ),
                    const SizedBox(width: RangaSpacing.base + 4),
                    Container(width: 1, height: 28, color: faint),
                    const SizedBox(width: RangaSpacing.base + 4),
                    Expanded(
                      child: Tooltip(
                        message: 'Assets minus liabilities',
                        triggerMode: TooltipTriggerMode.tap,
                        child: Text(
                          'Net worth',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: text.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                          ),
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
                      ),
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white.withValues(alpha: 0.15),
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: RangaSpacing.screen),
                _FitLine(
                  _money(total.minor, total.currency),
                  style: text.headlineLarge?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: RangaSpacing.fine + 2),
                Container(
                  width: 56,
                  height: 4,
                  decoration: BoxDecoration(
                    color: RangaColors.assetCircle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                if (note != null) ...[
                  const SizedBox(height: RangaSpacing.base),
                  Text(
                    note,
                    style: text.bodySmall?.copyWith(
                      color: Colors.white.withValues(alpha: 0.85),
                    ),
                  ),
                ],
                const SizedBox(height: RangaSpacing.screen + 4),
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _NetWorthPart(
                          label: 'Assets',
                          icon: Icons.arrow_upward,
                          iconColor: RangaColors.assetCircleInk,
                          iconBackground: RangaColors.assetCircle,
                          amount: _money(
                            assets.total.minor,
                            assets.total.currency,
                          ),
                        ),
                      ),
                      const SizedBox(width: RangaSpacing.base + 4),
                      Expanded(
                        child: _NetWorthPart(
                          label: 'Liabilities',
                          icon: Icons.arrow_downward,
                          iconColor: RangaColors.liabilityCircleInk,
                          iconBackground: RangaColors.liabilityCircle,
                          amount: _money(
                            liabilities.minor,
                            liabilities.currency,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The card's corner: two overlapping waves rising to the right.
class _WavesPainter extends CustomPainter {
  const _WavesPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final back = Path()
      ..moveTo(w * 0.55, h)
      ..cubicTo(w * 0.78, h * 0.96, w * 0.86, h * 0.70, w, h * 0.64)
      ..lineTo(w, h)
      ..close();
    final front = Path()
      ..moveTo(w * 0.70, h)
      ..cubicTo(w * 0.86, h * 0.97, w * 0.93, h * 0.86, w, h * 0.82)
      ..lineTo(w, h)
      ..close();
    canvas
      ..drawPath(back, Paint()..color = RangaColors.heroShapeDark)
      ..drawPath(front, Paint()..color = RangaColors.heroShapeLight);
  }

  // The colors come from the palette, which can change with the theme.
  @override
  bool shouldRepaint(_WavesPainter oldDelegate) => true;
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
    child: Text(text, maxLines: 1, style: style),
  );
}

/// Assets or liabilities: an outlined tile with a square icon.
class _NetWorthPart extends StatelessWidget {
  const _NetWorthPart({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.amount,
  });

  final String label;
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final String amount;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(RangaSpacing.base + 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
        borderRadius: BorderRadius.circular(RangaSpacing.smallRadius + 4),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconBackground,
              borderRadius: BorderRadius.circular(RangaSpacing.smallRadius - 2),
            ),
            child: Icon(icon, size: 20, color: iconColor),
          ),
          const SizedBox(width: RangaSpacing.base + 2),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _FitLine(
                  label,
                  style: text.bodySmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
                _FitLine(
                  amount,
                  style: text.titleSmall?.copyWith(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NoAccounts extends StatelessWidget {
  const _NoAccounts({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          children: [
            Text(
              'Add your first account',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: RangaSpacing.screen),
            OutlinedButton(onPressed: onAdd, child: const Text('Add account')),
          ],
        ),
      ),
    );
  }
}

/// The accounts as a deck of cards. Swiping throws the top card aside, and the
/// next one comes forward from behind, showing its details as it arrives.
class _AccountCarousel extends StatefulWidget {
  const _AccountCarousel({
    required this.accounts,
    required this.isHidden,
    required this.onOpen,
  });

  final List<TrackedAccount> accounts;
  final bool isHidden;
  final ValueChanged<TrackedAccount> onOpen;

  @override
  State<_AccountCarousel> createState() => _AccountCarouselState();
}

class _AccountCarouselState extends State<_AccountCarousel>
    with SingleTickerProviderStateMixin {
  /// How far each card behind sticks out past the one in front.
  static const double _peek = 12;

  /// Cards shown behind the top one when at rest.
  static const int _depth = 2;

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
  /// zero it's on its way out, and above zero it's waiting behind.
  Widget _card(TrackedAccount account, double distance, double cardWidth) {
    final isLeaving = distance < 0;
    final behind = isLeaving ? 0.0 : distance;
    final Matrix4 transform;
    if (isLeaving) {
      transform = Matrix4.identity()
        ..translateByDouble(distance * (cardWidth + _peek * 4), 0, 0, 1)
        ..rotateZ(distance * 0.08);
    } else {
      final scale = 1 - 0.07 * behind;
      transform = Matrix4.identity()
        ..translateByDouble(_peek * behind, 0, 0, 1)
        ..scaleByDouble(scale, scale, 1, 1);
    }
    final color = behind <= 1
        ? Color.lerp(RangaColors.surface, RangaColors.peekBlue, behind)!
        : Color.lerp(
            RangaColors.peekBlue,
            RangaColors.peekLilac,
            math.min(behind - 1, 1),
          )!;
    // Details appear in the last part of the way forward.
    final detail = ((1 - behind / 0.6)).clamp(0.0, 1.0);
    final card = _AccountCard(
      account: account,
      isHidden: widget.isHidden,
      color: color,
      detail: isLeaving ? 1 : detail,
      onTap: distance == 0 ? () => widget.onOpen(account) : null,
    );
    return Positioned(
      left: 0,
      top: 0,
      bottom: 0,
      width: cardWidth,
      child: Opacity(
        // Out on the left it fades away, and far behind it fades in.
        opacity: isLeaving
            ? (1 + distance).clamp(0.0, 1.0)
            : (_depth + 1 - distance).clamp(0.0, 1.0),
        child: Transform(
          transform: transform,
          alignment: isLeaving ? Alignment.center : Alignment.centerRight,
          child: distance == 0 ? card : IgnorePointer(child: card),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.accounts.length;
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // Fits the card's text: on one row, or stacked above large text sizes.
    final double height = scale > 1.5
        ? 40 + 60 * scale
        : 40 + math.max(48.0, 40 * scale);
    return LayoutBuilder(
      builder: (context, constraints) {
        return AnimatedBuilder(
          animation: _position,
          builder: (context, _) {
            final position = _position.value;
            final page = position.round();
            // The deck always reaches the right margin: the top card leaves
            // room for the cards behind it, and fills it when there are none.
            final peeking = (_lastPage - position).clamp(
              0.0,
              _depth.toDouble(),
            );
            final cardWidth = constraints.maxWidth - _peek * peeking;
            final visible = <Widget>[
              // Drawn from the back, so the top card ends up in front.
              for (var index = count - 1; index >= 0; index--)
                if (index - position > -1 && index - position < _depth + 1)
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
                  const SizedBox(height: RangaSpacing.base + 4),
                  ExcludeSemantics(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var dot = 0; dot < count; dot++)
                          _Dot(
                            nearness: (1 - (position - dot).abs()).clamp(
                              0.0,
                              1.0,
                            ),
                          ),
                      ],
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

/// A dot that stretches and darkens as its account comes to the top.
class _Dot extends StatelessWidget {
  const _Dot({required this.nearness});

  final double nearness;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.symmetric(horizontal: RangaSpacing.fine),
    width: 8 + 12 * nearness,
    height: 8,
    decoration: BoxDecoration(
      color: Color.lerp(RangaColors.border, RangaColors.primary, nearness),
      borderRadius: BorderRadius.circular(RangaSpacing.fine),
    ),
  );
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.isHidden,
    required this.color,
    required this.detail,
    required this.onTap,
  });

  final TrackedAccount account;
  final bool isHidden;
  final Color color;

  /// How much of the card's details show, from 0 to 1.
  final double detail;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // A card waiting behind is only an edge, so it has nothing to read.
    if (detail == 0) {
      return Card(margin: EdgeInsets.zero, color: color);
    }
    final text = Theme.of(context).textTheme;
    final subtitle = accountSubtitle(account);
    final balance = isHidden
        ? '${account.currency} ••••••'
        : formatMoney(account.balanceMinor, account.currency);
    return Card(
      margin: EdgeInsets.zero,
      color: color,
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        button: true,
        label: '${account.name}, $subtitle, $balance',
        excludeSemantics: true,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(RangaSpacing.screen),
            child: Center(
              child: Opacity(
                opacity: detail,
                child: AmountRow(
                  details: Row(
                    children: [
                      AccountIcon(
                        account: account,
                        background: RangaColors.iconTint,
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
                              style: text.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: text.bodySmall?.copyWith(
                                color: RangaColors.secondaryText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  amount: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Text(
                      balance,
                      maxLines: 1,
                      style: text.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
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
    required this.recipients,
    required this.onSendTo,
    required this.onAdd,
  });

  final List<Beneficiary> recipients;
  final ValueChanged<Beneficiary> onSendTo;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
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
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
        onTap: onTap,
        child: SizedBox(
          width: width,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: 2,
              vertical: RangaSpacing.fine,
            ),
            child: Column(
              children: [
                avatar,
                const SizedBox(height: RangaSpacing.fine),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: text.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final recipient in recipients)
            circle(
              avatar: PersonAvatar(name: recipient.displayName),
              label: recipient.displayName.split(' ').first,
              semantics:
                  '${recipient.displayName}, ${recipient.destinationLabel}',
              onTap: () => onSendTo(recipient),
            ),
          circle(
            avatar: CircleAvatar(
              radius: 24,
              backgroundColor: RangaColors.iconTint,
              child: Icon(Icons.add, color: RangaColors.primary),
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
        padding: const EdgeInsets.symmetric(vertical: RangaSpacing.base),
        child: Text(
          'No transactions yet.',
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(color: RangaColors.secondaryText),
        ),
      );
    }
    final now = DateTime.now();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (index, item) in items.indexed) ...[
            if (index > 0) const Divider(),
            ActivityTile(
              icon: itemIcon(item),
              title: itemListTitle(item),
              subtitle: withConversion(
                formatActivityWhen(item.occurredAt, now),
                item,
              ),
              status: item.evidence.label,
              amount: isHidden ? '••••••' : itemAmount(item),
              isPositive: itemIsPositive(item),
              onTap: () => onOpen(item),
            ),
          ],
        ],
      ),
    );
  }
}

/// One of the small actions. With no [onTap], it isn't available yet.
class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.label,
    required this.icon,
    this.onTap,
    this.isLast = false,
  });

  final String label;
  final IconData icon;
  final VoidCallback? onTap;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final isAvailable = onTap != null;
    return Expanded(
      child: Padding(
        padding: EdgeInsets.only(right: isLast ? 0 : RangaSpacing.fine + 2),
        child: Semantics(
          button: true,
          enabled: isAvailable,
          label: label.replaceAll('\n', ' '),
          excludeSemantics: true,
          child: Opacity(
            opacity: isAvailable ? 1 : 0.4,
            child: Material(
              color: RangaColors.iconTint,
              borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: RangaSpacing.fine,
                    vertical: RangaSpacing.base + 4,
                  ),
                  child: Column(
                    children: [
                      Icon(icon, color: RangaColors.primary),
                      const SizedBox(height: RangaSpacing.base),
                      Expanded(
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ),
                      ),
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
