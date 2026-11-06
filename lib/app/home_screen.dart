import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../accounts/account_detail_screen.dart';
import '../accounts/account_form_screen.dart';
import '../accounts/account_labels.dart';
import '../accounts/accounts_screen.dart';
import '../accounts/amount_row.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_form_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/ranga_theme.dart';
import '../transactions/add_transaction_screen.dart';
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
    required this.onProfile,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.refreshCount = 0,
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final VoidCallback onSendMoney;
  final ValueChanged<Beneficiary> onSendTo;
  final VoidCallback onPay;
  final VoidCallback onProfile;
  final BalancePrivacyStore privacyStore;

  /// When this changes, the screen loads its data again.
  final int refreshCount;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const int _carouselSize = 5;
  static const int _quickSendSize = 5;

  List<TrackedAccount> _accounts = const [];
  List<Beneficiary> _recipients = const [];
  Map<String, int> _netWorth = const {};
  Map<String, int> _assets = const {};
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
    if (oldWidget.refreshCount != widget.refreshCount) _load();
  }

  void _load() {
    final accounts = widget.ledger.accounts();
    _accounts = [
      ...accounts.where((account) => account.isFavorite),
      ...accounts.where((account) => !account.isFavorite),
    ].take(_carouselSize).toList();
    _netWorth = widget.ledger.netWorth();
    _assets = widget.ledger.totalBalance();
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
        title: SvgPicture.asset(
          'assets/brand/ranga-wordmark.svg',
          height: 28,
          semanticsLabel: 'Ranga',
        ),
        actions: [
          const _HeaderButton(
            icon: Icons.notifications_none,
            tooltip: 'Notifications',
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
            _NetWorthCard(
              netWorth: _netWorth,
              assets: _assets,
              isHidden: _isHidden,
              onTogglePrivacy: _togglePrivacy,
            ),
            gap,
            _SectionHeading(
              'Accounts',
              onViewAll: () => _push(AccountsScreen(ledger: widget.ledger)),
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
              onSendTo: widget.onSendTo,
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
                  const _QuickAction(
                    label: 'Airtime',
                    icon: Icons.phone_outlined,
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
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      icon: Icon(icon),
      style: IconButton.styleFrom(
        backgroundColor: RangaColors.iconTint,
        foregroundColor: RangaColors.darkEvergreen,
        disabledBackgroundColor: RangaColors.iconTint.withValues(alpha: 0.4),
        disabledForegroundColor: RangaColors.darkEvergreen.withValues(
          alpha: 0.4,
        ),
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
          ),
          icon: const Icon(Icons.chevron_right),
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

  final Map<String, int> netWorth;
  final Map<String, int> assets;
  final bool isHidden;
  final VoidCallback onTogglePrivacy;

  String _money(int minor, String currency) =>
      isHidden ? '$currency ••••••' : formatMoney(minor, currency);

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final totals = netWorth.isEmpty ? const {'RWF': 0} : netWorth;
    final currencies = totals.keys;
    return Material(
      color: RangaColors.primary,
      borderRadius: BorderRadius.circular(RangaSpacing.cardRadius + 4),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          // The corner shapes, in solid colors.
          const Positioned(
            right: -30,
            bottom: -70,
            child: _Circle(diameter: 150, color: RangaColors.heroShapeLight),
          ),
          const Positioned(
            right: 50,
            bottom: -60,
            child: _Circle(diameter: 100, color: RangaColors.heroShapeDark),
          ),
          Padding(
            padding: const EdgeInsets.all(RangaSpacing.screen + 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Flexible(
                            child: Text(
                              'Net worth',
                              style: text.titleSmall?.copyWith(
                                color: Colors.white,
                              ),
                            ),
                          ),
                          const SizedBox(width: RangaSpacing.base),
                          const Tooltip(
                            message: 'Assets minus liabilities',
                            triggerMode: TooltipTriggerMode.tap,
                            child: Icon(
                              Icons.info_outline,
                              size: 18,
                              color: Colors.white,
                            ),
                          ),
                        ],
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
                for (final entry in totals.entries)
                  _FitLine(
                    _money(entry.value, entry.key),
                    style: text.headlineMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                const SizedBox(height: RangaSpacing.screen),
                IntrinsicHeight(
                  child: Row(
                    children: [
                      Expanded(
                        child: _NetWorthPart(
                          label: 'Assets',
                          icon: Icons.arrow_upward,
                          iconColor: RangaColors.darkEvergreen,
                          iconBackground: RangaColors.assetCircle,
                          amounts: [
                            for (final currency in currencies)
                              _money(assets[currency] ?? 0, currency),
                          ],
                        ),
                      ),
                      VerticalDivider(
                        width: RangaSpacing.screen + 1,
                        color: Colors.white.withValues(alpha: 0.4),
                      ),
                      Expanded(
                        child: _NetWorthPart(
                          label: 'Liabilities',
                          icon: Icons.arrow_downward,
                          iconColor: RangaColors.error,
                          iconBackground: RangaColors.liabilityCircle,
                          amounts: [
                            for (final entry in totals.entries)
                              _money(
                                (assets[entry.key] ?? 0) - entry.value,
                                entry.key,
                              ),
                          ],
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

class _Circle extends StatelessWidget {
  const _Circle({required this.diameter, required this.color});

  final double diameter;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: diameter,
    height: diameter,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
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

class _NetWorthPart extends StatelessWidget {
  const _NetWorthPart({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.iconBackground,
    required this.amounts,
  });

  final String label;
  final IconData icon;
  final Color iconColor;
  final Color iconBackground;
  final List<String> amounts;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Row(
      children: [
        CircleAvatar(
          radius: 14,
          backgroundColor: iconBackground,
          child: Icon(icon, size: 16, color: iconColor),
        ),
        const SizedBox(width: RangaSpacing.base),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _FitLine(
                label,
                style: text.bodySmall?.copyWith(
                  color: Colors.white.withValues(alpha: 0.85),
                ),
              ),
              for (final amount in amounts)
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

/// The accounts as cards to swipe through, with the next ones peeking out.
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

class _AccountCarouselState extends State<_AccountCarousel> {
  static const double _peek = 12;

  final _controller = PageController();
  int _page = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _layer(double inset, double right, Color color) => Positioned(
    top: inset,
    bottom: inset,
    right: right,
    width: 80,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
        border: Border.all(color: RangaColors.border),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final count = widget.accounts.length;
    final page = math.min(_page, count - 1);
    final behind = math.min(count - 1 - page, 2);
    final scale = MediaQuery.textScalerOf(context).scale(1);
    // Fits the card's text: on one row, or stacked above large text sizes.
    final double height = scale > 1.5
        ? 40 + 60 * scale
        : 40 + math.max(48.0, 40 * scale);
    return Column(
      children: [
        SizedBox(
          height: height,
          child: Stack(
            children: [
              if (behind >= 2) _layer(16, 0, RangaColors.peekLilac),
              if (behind >= 1) _layer(8, _peek, RangaColors.peekBlue),
              PageView.builder(
                controller: _controller,
                itemCount: count,
                onPageChanged: (value) => setState(() => _page = value),
                itemBuilder: (context, index) => Padding(
                  padding: EdgeInsets.only(right: count > 1 ? _peek * 2 : 0),
                  child: _AccountCard(
                    account: widget.accounts[index],
                    isHidden: widget.isHidden,
                    onTap: () => widget.onOpen(widget.accounts[index]),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (count > 1) ...[
          const SizedBox(height: RangaSpacing.base + 4),
          ExcludeSemantics(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var dot = 0; dot < count; dot++)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: RangaSpacing.fine,
                    ),
                    child: _Circle(
                      diameter: 8,
                      color: dot == page
                          ? RangaColors.primary
                          : RangaColors.border,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.isHidden,
    required this.onTap,
  });

  final TrackedAccount account;
  final bool isHidden;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final subtitle = accountSubtitle(account);
    final balance = isHidden
        ? '${account.currency} ••••••'
        : formatMoney(account.balanceMinor, account.currency);
    return Card(
      margin: EdgeInsets.zero,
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
    final width = MediaQuery.textScalerOf(context).scale(54);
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
            avatar: const CircleAvatar(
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
