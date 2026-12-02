import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../accounts/accounts_found.dart';
import '../backup/backup_screen.dart';
import '../discovery/suggestions.dart';
import '../ledger/ledger.dart';
import '../payments/account_finder.dart';
import '../payments/message_senders.dart';
import '../payments/provider_messages.dart';
import '../payments/sms_history.dart';
import '../security/app_lock.dart';
import '../theme/tunga_theme.dart';
import '../updates/app_update_scope.dart';
import '../widgets/provider_logo.dart';
import '../widgets/tunga_wordmark.dart';

/// Remembers that first-time setup is finished, or that a backup was restored
/// partway through it.
abstract class OnboardingStore {
  Future<bool> isDone();

  Future<void> markDone();

  /// Whether setup restored a backup, so it carries on after the restart.
  Future<bool> wasRestored();

  Future<void> markRestored();
}

class SecureOnboardingStore implements OnboardingStore {
  const SecureOnboardingStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'tunga_onboarding_done_v1';
  static const String _restoredKey = 'tunga_onboarding_restored_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> isDone() async => await _storage.read(key: _key) == 'yes';

  @override
  Future<void> markDone() => _storage.write(key: _key, value: 'yes');

  @override
  Future<bool> wasRestored() async =>
      await _storage.read(key: _restoredKey) == 'yes';

  @override
  Future<void> markRestored() =>
      _storage.write(key: _restoredKey, value: 'yes');
}

/// Shows first-time setup, then [child]. Someone who already has accounts has
/// used the app before, so they go straight to [child], unless setup restored
/// a backup: then it carries on from choosing whose messages to read.
class OnboardingGate extends StatefulWidget {
  const OnboardingGate({
    super.key,
    required this.ledger,
    required this.appLock,
    required this.store,
    required this.messages,
    required this.child,
  });

  final Ledger ledger;
  final AppLock appLock;
  final OnboardingStore store;
  final ProviderMessages messages;
  final Widget child;

  @override
  State<OnboardingGate> createState() => _OnboardingGateState();
}

class _OnboardingGateState extends State<OnboardingGate> {
  bool? _isDone;
  bool _wasRestored = false;

  /// Setup just finished and past texts are being brought in, so Getting
  /// ready shows before the app.
  bool _isPreparing = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var isDone = true;
    var wasRestored = false;
    try {
      isDone = await widget.store.isDone();
      if (!isDone) wasRestored = await widget.store.wasRestored();
    } on Exception {
      // Setup is only a help, so a storage problem shouldn't stand in the way.
    }
    if (!mounted) return;
    setState(() {
      _wasRestored = wasRestored;
      _isDone = isDone || (!wasRestored && widget.ledger.accounts().isNotEmpty);
    });
  }

  Future<void> _restore() async {
    final restarter = AppUpdateScope.maybeOf(context)?.restarter;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => restarter == null
            ? BackupScreen(
                ledger: widget.ledger,
                isRestoreOnly: true,
                onRestoring: _markRestored,
              )
            : BackupScreen(
                ledger: widget.ledger,
                isRestoreOnly: true,
                onRestoring: _markRestored,
                restarter: restarter,
              ),
      ),
    );
  }

  Future<void> _markRestored() async {
    try {
      await widget.store.markRestored();
    } on Exception {
      // Without it, the restored accounts skip setup, as for anyone with
      // accounts; texts can still be turned on in Settings.
    }
  }

  Future<void> _finish() async {
    final prepares = await _canReadPastTexts();
    if (!mounted) return;
    setState(() {
      _isDone = true;
      _isPreparing = prepares;
    });
    try {
      await widget.store.markDone();
    } on Exception {
      // Having an account skips setup next time. Without one, it just shows
      // again, which does no harm.
    }
  }

  /// Whether past texts can come in: tunga may read them and there's an
  /// account for them to go to.
  Future<bool> _canReadPastTexts() async {
    final history = SmsHistoryScope.maybeOf(context);
    if (history == null ||
        !history.isAvailable ||
        widget.ledger.accounts().isEmpty) {
      return false;
    }
    if (widget.messages case final SmsInbox inbox) {
      try {
        return await inbox.hasSmsAccess();
      } on Exception {
        return false;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return switch (_isDone) {
      null => const Scaffold(body: SizedBox.shrink()),
      true when _isPreparing => GettingReadyScreen(
        ledger: widget.ledger,
        history: SmsHistoryScope.maybeOf(context)!,
        onDone: () => setState(() => _isPreparing = false),
      ),
      true => widget.child,
      false => OnboardingScreen(
        appLock: widget.appLock,
        messages: widget.messages,
        onFinished: _finish,
        onRestore: _restore,
        isAfterRestore: _wasRestored,
      ),
    };
  }
}

/// First-time setup: three pages on what tunga does, then choosing whose
/// messages it reads, then the fingerprint. Both steps can be done later.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.appLock,
    required this.messages,
    required this.onFinished,
    this.onRestore,
    this.isAfterRestore = false,
  });

  final AppLock appLock;
  final ProviderMessages messages;
  final VoidCallback onFinished;

  /// Restores a backup instead of starting fresh; offered on the intro.
  final VoidCallback? onRestore;

  /// A backup was just restored: setup starts at the messages and skips
  /// finding accounts, which came with the backup.
  final bool isAfterRestore;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

enum _Stage { intro, senders, accounts, fingerprint }

class _OnboardingScreenState extends State<OnboardingScreen> {
  late _Stage _stage = widget.isAfterRestore ? _Stage.senders : _Stage.intro;

  /// Where the intro was left, so going back from the steps returns there.
  int _introPage = 0;

  void _go(_Stage stage) => setState(() => _stage = stage);

  @override
  Widget build(BuildContext context) {
    return switch (_stage) {
      _Stage.intro => _Intro(
        initialPage: _introPage,
        onPageChanged: (page) => _introPage = page,
        onDone: () => _go(_Stage.senders),
        onRestore: widget.onRestore,
      ),
      _Stage.senders => _SendersStep(
        messages: widget.messages,
        onBack: () => _go(_Stage.intro),
        onDone: (canRead) => _go(
          canRead && !widget.isAfterRestore
              ? _Stage.accounts
              : _Stage.fingerprint,
        ),
      ),
      _Stage.accounts => _AccountsStep(
        onBack: () => _go(_Stage.senders),
        onDone: () => _go(_Stage.fingerprint),
      ),
      _Stage.fingerprint => _FingerprintStep(
        appLock: widget.appLock,
        onBack: () => _go(_Stage.senders),
        onDone: widget.onFinished,
      ),
    };
  }
}

/// Right after setup: past texts come in, then tunga looks through them for
/// what it could help with, so Home opens with everything in place. Start now
/// leaves it to finish in the background.
class GettingReadyScreen extends StatefulWidget {
  const GettingReadyScreen({
    super.key,
    required this.ledger,
    required this.history,
    required this.onDone,
    this.minimum = const Duration(milliseconds: 2400),
  });

  final Ledger ledger;
  final SmsHistoryController history;
  final VoidCallback onDone;

  /// Shown at least this long, so it can be read rather than flash by.
  final Duration minimum;

  @override
  State<GettingReadyScreen> createState() => _GettingReadyScreenState();
}

class _GettingReadyScreenState extends State<GettingReadyScreen> {
  bool _isLooking = false;
  bool _hasLeft = false;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  Future<void> _prepare() async {
    final shown = Stopwatch()..start();
    final history = widget.history;
    await history.runIfNeverRun();
    await _untilImported(history);
    if (!mounted || _hasLeft) return;
    setState(() => _isLooking = true);
    // Let it say so before the looking holds up the next frame.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted || _hasLeft) return;
    // Picks the one Home will show, if there's anything worth suggesting.
    homeSuggestion(
      widget.ledger,
      now: DateTime.now(),
      currency: widget.ledger.reportingCurrency,
    );
    final rest = widget.minimum - shown.elapsed;
    if (rest > Duration.zero) await Future<void>.delayed(rest);
    _leave();
  }

  Future<void> _untilImported(SmsHistoryController history) async {
    if (!history.isRunning) return;
    final done = Completer<void>();
    void check() {
      if (!history.isRunning && !done.isCompleted) done.complete();
    }

    history.addListener(check);
    await done.future;
    history.removeListener(check);
  }

  void _leave() {
    if (_hasLeft || !mounted) return;
    _hasLeft = true;
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: _FillOrScroll(
                children: [
                  const Expanded(
                    child: Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 24),
                        child: _Reveal(
                          from: Offset.zero,
                          scale: 0.8,
                          child: _Rings(
                            icon: Icons.auto_awesome_outlined,
                            outer: 220,
                            tile: 104,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const _Reveal(
                    delay: Duration(milliseconds: 200),
                    child: _Headline('You\'re ready to\nstart using tunga.'),
                  ),
                  const SizedBox(height: 14),
                  const _Reveal(
                    delay: Duration(milliseconds: 300),
                    child: _Message(
                      'Let\'s put a few things together, then you\'ll jump '
                      'right in.',
                    ),
                  ),
                  const SizedBox(height: 26),
                  _Reveal(
                    delay: const Duration(milliseconds: 400),
                    child: ListenableBuilder(
                      listenable: widget.history,
                      builder: (context, _) => _ReadyProgress(
                        label: _isLooking
                            ? 'Looking for what could help'
                            : 'Bringing in your past texts',
                        value: _isLooking
                            ? null
                            : widget.history.total == 0
                            ? null
                            : widget.history.done / widget.history.total,
                      ),
                    ),
                  ),
                  const SizedBox(height: 26),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TungaSpacing.gutter,
                0,
                TungaSpacing.gutter,
                TungaSpacing.base,
              ),
              child: TextButton(
                onPressed: _leave,
                style: TextButton.styleFrom(
                  foregroundColor: TungaColors.secondaryText,
                  minimumSize: const Size.fromHeight(TungaSpacing.tapTarget),
                  textStyle: TungaText.body.copyWith(fontSize: 16),
                ),
                child: const Text('Start now'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What's being done, over a thin bar: filling as texts come in, moving
/// while the rest happens.
class _ReadyProgress extends StatelessWidget {
  const _ReadyProgress({required this.label, required this.value});

  final String label;
  final double? value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          liveRegion: true,
          child: Text(
            label,
            style: TungaText.bodySmall.copyWith(
              color: TungaColors.secondaryText,
            ),
          ),
        ),
        const SizedBox(height: TungaSpacing.base),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            // Still, without animation, when motion is turned down.
            value: value ?? (_isStill(context) ? 0 : null),
            minHeight: 4,
            color: TungaColors.primary,
            backgroundColor: TungaColors.raised,
          ),
        ),
      ],
    );
  }
}

// The intro.

class _Intro extends StatefulWidget {
  const _Intro({
    required this.initialPage,
    required this.onPageChanged,
    required this.onDone,
    this.onRestore,
  });

  final int initialPage;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onDone;
  final VoidCallback? onRestore;

  @override
  State<_Intro> createState() => _IntroState();
}

class _IntroState extends State<_Intro> {
  static const _duration = Duration(milliseconds: 300);

  late final _pages = PageController(initialPage: widget.initialPage);
  late int _page = widget.initialPage;

  static const _actions = ['Get started', 'Next', 'Set up tunga'];

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _next() {
    if (_page == _actions.length - 1) {
      widget.onDone();
    } else {
      _pages.nextPage(duration: _duration, curve: Curves.easeOutCubic);
    }
  }

  void _back() =>
      _pages.previousPage(duration: _duration, curve: Curves.easeOutCubic);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _TopBar(
              leading: _page == 0
                  ? const Align(
                      alignment: Alignment.centerLeft,
                      child: TungaWordmark(height: 22),
                    )
                  : null,
              onBack: _page == 0 ? null : _back,
              trailing: TextButton(
                onPressed: widget.onDone,
                style: TextButton.styleFrom(
                  foregroundColor: TungaColors.secondaryText,
                  textStyle: TungaText.body.copyWith(fontSize: 16),
                ),
                child: const Text('Skip'),
              ),
            ),
            Expanded(
              child: PageView(
                controller: _pages,
                onPageChanged: (page) {
                  setState(() => _page = page);
                  widget.onPageChanged(page);
                },
                children: const [
                  _IntroPage(
                    picture: _NetWorthPicture(),
                    title: 'All your money,\nin one place.',
                    message:
                        'MoMo, bank and cash balances side by side, adding up '
                        'to one net worth.',
                  ),
                  _IntroPage(
                    picture: _MessagePicture(),
                    title: 'It tracks itself.',
                    message:
                        'tunga reads payment messages from the senders you '
                        'choose and records each transaction for you.',
                  ),
                  _IntroPage(
                    picture: _SpendingPicture(),
                    title: 'See where it goes.',
                    message:
                        'Every transaction lands in a category, so your '
                        'spending makes sense at a glance.',
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TungaSpacing.gutter,
                0,
                TungaSpacing.gutter,
                TungaSpacing.screen,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _PageDots(count: _actions.length, current: _page),
                  const SizedBox(height: 22),
                  _MainButton(
                    label: _actions[_page],
                    hasArrow: true,
                    onPressed: _next,
                  ),
                  if (widget.onRestore case final onRestore?)
                    TextButton(
                      onPressed: onRestore,
                      style: TextButton.styleFrom(
                        foregroundColor: TungaColors.primary,
                        textStyle: TungaText.body,
                        minimumSize: const Size(0, TungaSpacing.touchTarget),
                      ),
                      child: const Text('Restore from a backup'),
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

/// A picture in the space above, then what it's about.
class _IntroPage extends StatelessWidget {
  const _IntroPage({
    required this.picture,
    required this.title,
    required this.message,
  });

  final Widget picture;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return _FillOrScroll(
      children: [
        // A picture, so it keeps its size at large text.
        Expanded(
          child: Center(child: MediaQuery.withNoTextScaling(child: picture)),
        ),
        const SizedBox(height: TungaSpacing.screen),
        _Reveal(
          delay: const Duration(milliseconds: 150),
          child: _Headline(title),
        ),
        const SizedBox(height: 14),
        _Reveal(
          delay: const Duration(milliseconds: 250),
          child: _Message(message),
        ),
        const SizedBox(height: 26),
      ],
    );
  }
}

class _NetWorthPicture extends StatelessWidget {
  const _NetWorthPicture();

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Reveal(child: Text('NET WORTH', style: TungaText.overline)),
          const SizedBox(height: 10),
          const _BigFigure(754602, size: 54),
          const SizedBox(height: 26),
          const _Reveal(
            delay: Duration(milliseconds: 300),
            from: Offset(0, 28),
            child: _SampleAccount(
              logo: ProviderLogo(provider: 'MTN MoMo', size: 36),
              name: 'MTN MoMo',
              kind: 'Mobile money',
              balance: 'RWF 512,400',
            ),
          ),
          const SizedBox(height: 8),
          const _Reveal(
            delay: Duration(milliseconds: 420),
            from: Offset(0, 28),
            child: _SampleAccount(
              logo: ProviderLogo(provider: 'Bank of Kigali', size: 36),
              name: 'Bank of Kigali',
              kind: 'Bank account',
              balance: 'RWF 230,000',
            ),
          ),
          const SizedBox(height: 8),
          _Reveal(
            delay: const Duration(milliseconds: 540),
            from: const Offset(0, 28),
            child: _SampleAccount(
              logo: _IconTile(Icons.payments_outlined, size: 36),
              name: 'Cash',
              kind: 'In your wallet',
              balance: 'RWF 12,202',
            ),
          ),
        ],
      ),
    );
  }
}

class _SampleAccount extends StatelessWidget {
  const _SampleAccount({
    required this.logo,
    required this.name,
    required this.kind,
    required this.balance,
  });

  final Widget logo;
  final String name;
  final String kind;
  final String balance;

  @override
  Widget build(BuildContext context) {
    return _Panel(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
      child: Row(
        children: [
          logo,
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TungaText.body.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(kind, maxLines: 1, style: TungaText.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(balance, style: TungaText.figure.copyWith(fontSize: 16)),
        ],
      ),
    );
  }
}

class _MessagePicture extends StatelessWidget {
  const _MessagePicture();

  @override
  Widget build(BuildContext context) {
    final dot = Container(
      width: 5,
      height: 5,
      decoration: BoxDecoration(
        color: TungaColors.primary,
        shape: BoxShape.circle,
      ),
    );
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The provider's SMS.
          _Reveal(
            from: const Offset(-24, 0),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: 0.85,
              child: Container(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                decoration: BoxDecoration(
                  color: TungaColors.raised,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(20),
                    topRight: Radius.circular(20),
                    bottomRight: Radius.circular(20),
                    bottomLeft: Radius.circular(4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text('M-MONEY', style: TungaText.overline),
                        ),
                        Text('now', style: TungaText.caption),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'You have paid RWF 8,500 to City Market. Your new balance '
                      'is RWF 743,000.',
                      style: TungaText.body.copyWith(
                        fontWeight: FontWeight.w400,
                        color: TungaColors.softText,
                        height: 1.4,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 12, 0, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                children: [
                  for (final (index, delay) in const [
                    450,
                    600,
                    750,
                  ].indexed) ...[
                    if (index > 0) const SizedBox(height: 6),
                    _Reveal(
                      delay: Duration(milliseconds: delay),
                      from: const Offset(0, -6),
                      scale: 0.2,
                      child: dot,
                    ),
                  ],
                ],
              ),
            ),
          ),
          // What tunga made of it.
          _Reveal(
            delay: const Duration(milliseconds: 900),
            scale: 0.94,
            child: _Panel(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  _IconTile(Icons.shopping_cart_outlined, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Groceries · City Market',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TungaText.body.copyWith(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 3),
                        _Reveal(
                          delay: const Duration(milliseconds: 1300),
                          from: const Offset(-10, 0),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                const TextSpan(text: 'Today  '),
                                WidgetSpan(
                                  alignment: PlaceholderAlignment.middle,
                                  child: Icon(
                                    Icons.check,
                                    size: 13,
                                    color: TungaColors.positive,
                                  ),
                                ),
                                TextSpan(
                                  text: ' Confirmed by M-Money',
                                  style: TextStyle(color: TungaColors.positive),
                                ),
                              ],
                            ),
                            style: TungaText.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '−RWF 8,500',
                    style: TungaText.figure.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SpendingPicture extends StatelessWidget {
  const _SpendingPicture();

  static const _spent = [
    ('Rent and housing', 80000),
    ('Groceries', 52500),
    ('Transport', 31000),
    ('Family support', 24600),
    ('Other', 15450),
  ];

  static String _money(int amount) => 'RWF ${_grouped(amount)}';

  @override
  Widget build(BuildContext context) {
    final most = _spent.first.$2;
    final total = _spent.fold(0, (sum, row) => sum + row.$2);
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Reveal(child: Text('SPENT THIS MONTH', style: TungaText.overline)),
          const SizedBox(height: 10),
          _BigFigure(total, size: 40),
          const SizedBox(height: 22),
          for (final (index, (label, amount)) in _spent.indexed) ...[
            if (index > 0) const SizedBox(height: 18),
            _Reveal(
              delay: Duration(milliseconds: 250 + index * 110),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TungaText.body,
                    ),
                  ),
                  Text(
                    _money(amount),
                    style: TungaText.body.copyWith(
                      fontWeight: FontWeight.w400,
                      color: TungaColors.secondaryText,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            _Entrance(
              delay: Duration(milliseconds: 350 + index * 110),
              duration: const Duration(milliseconds: 900),
              builder: (context, t) => ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: amount / most * t,
                  minHeight: 7,
                  backgroundColor: TungaColors.raised,
                  color: index == 0
                      ? TungaColors.primary
                      : TungaColors.tertiaryText,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// A large amount with its small accent currency, as on Home.
class _BigFigure extends StatelessWidget {
  const _BigFigure(this.amount, {required this.size});

  final int amount;
  final double size;

  @override
  Widget build(BuildContext context) {
    return _Reveal(
      child: FittedBox(
        alignment: Alignment.centerLeft,
        fit: BoxFit.scaleDown,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: EdgeInsets.only(top: size * 0.12),
              child: Text(
                'RWF',
                style: TungaText.currencyPrefix.copyWith(
                  fontSize: size < 50 ? 13 : 14,
                  letterSpacing: 1,
                ),
              ),
            ),
            SizedBox(width: size * 0.18),
            _Entrance(
              delay: const Duration(milliseconds: 100),
              duration: const Duration(milliseconds: 1100),
              builder: (context, t) => Text(
                _grouped((amount * t).round()),
                style: TungaText.hero.copyWith(
                  fontSize: size,
                  letterSpacing: -size * 0.03,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.current});

  final int count;
  final int current;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Page ${current + 1} of $count',
      child: ExcludeSemantics(
        child: Row(
          children: [
            for (var i = 0; i < count; i++) ...[
              if (i > 0) const SizedBox(width: 6),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: i == current ? 22 : 6,
                height: 6,
                decoration: BoxDecoration(
                  color: i == current
                      ? TungaColors.primary
                      : TungaColors.tertiaryText.withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// The steps.

class _SendersStep extends StatefulWidget {
  const _SendersStep({
    required this.messages,
    required this.onBack,
    required this.onDone,
  });

  final ProviderMessages messages;
  final VoidCallback onBack;

  /// Called with whether tunga can now read the texts already on the phone.
  final ValueChanged<bool> onDone;

  @override
  State<_SendersStep> createState() => _SendersStepState();
}

class _SendersStepState extends State<_SendersStep> {
  final Map<MessageInstitution, bool> _isOn = {
    for (final group in MessageInstitution.values) group: true,
  };
  bool _isSaving = false;

  /// Saves the choice, then asks for SMS access with Android's own dialog,
  /// falling back to notification access in Android's settings.
  Future<void> _allow() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final source = widget.messages;
      if (source is MessageSenderSettings) {
        final settings = source as MessageSenderSettings;
        for (final group in MessageInstitution.values) {
          for (final sender in group.senders) {
            await settings.setSenderEnabled(sender, _isOn[group]!);
          }
        }
      }
    } on Exception {
      if (mounted) setState(() => _isSaving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn\'t save that. Try again.')),
      );
      return;
    }
    // SMS access first, with Android's own dialog. Without it, notification
    // access still lets tunga read new texts.
    var allowed = false;
    if (widget.messages case final SmsInbox inbox) {
      try {
        allowed = await inbox.requestSmsAccess() == SmsAccess.granted;
      } on Exception {
        // Then notification access below.
      }
    }
    if (!allowed) {
      try {
        await widget.messages.openSettings();
      } on Exception {
        // It can be allowed later in Profile.
      }
    }
    if (!mounted) return;
    setState(() => _isSaving = false);
    widget.onDone(allowed);
  }

  @override
  Widget build(BuildContext context) {
    final anyOn = _isOn.values.any((isOn) => isOn);
    return _StepScaffold(
      step: 1,
      onBack: widget.onBack,
      actionLabel: 'Allow message access',
      onAction: anyOn && !_isSaving ? _allow : null,
      onNotNow: () => widget.onDone(false),
      children: [
        const SizedBox(height: 28),
        const Center(
          child: _Reveal(
            from: Offset.zero,
            scale: 0.8,
            child: _Rings(icon: Icons.sms_outlined, outer: 168, tile: 72),
          ),
        ),
        const SizedBox(height: 32),
        const _Reveal(
          delay: Duration(milliseconds: 150),
          child: _Headline('Choose who\ntunga can read.'),
        ),
        const SizedBox(height: 14),
        const _Reveal(
          delay: Duration(milliseconds: 250),
          child: _Message(
            'tunga reads payment texts from the senders you turn on, such as '
            'MTN Mobile Money and Bank of Kigali, to record your transactions '
            'and balances. Other texts are never read. Everything stays '
            'encrypted on your phone and is never sent anywhere. You can '
            'change this anytime in Settings.',
          ),
        ),
        const SizedBox(height: 24),
        Divider(height: 1, color: TungaColors.border),
        for (final (index, group) in MessageInstitution.values.indexed) ...[
          _Reveal(
            delay: Duration(milliseconds: 380 + index * 120),
            from: const Offset(24, 0),
            child: MergeSemantics(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  children: [
                    ProviderLogo(provider: group.label, size: 40),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            group.label,
                            style: TungaText.body.copyWith(fontSize: 17),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            group.description,
                            style: TungaText.bodySmall.copyWith(fontSize: 13),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Switch(
                      value: _isOn[group]!,
                      onChanged: _isSaving
                          ? null
                          : (isOn) => setState(() => _isOn[group] = isOn),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Divider(height: 1, color: TungaColors.border),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

/// The accounts found in the texts already on the phone, to add the ones the
/// person ticks. With none found, setup carries straight on.
class _AccountsStep extends StatefulWidget {
  const _AccountsStep({required this.onBack, required this.onDone});

  final VoidCallback onBack;
  final VoidCallback onDone;

  @override
  State<_AccountsStep> createState() => _AccountsStepState();
}

class _AccountsStepState extends State<_AccountsStep> {
  FoundAccountChoices? _choices;
  bool _hasLooked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasLooked) return;
    _hasLooked = true;
    // After this frame, as moving on from here rebuilds setup.
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  Future<void> _look() async {
    final history = SmsHistoryScope.maybeOf(context);
    final found = history == null
        ? const <FoundAccount>[]
        : await history.findAccounts();
    if (!mounted) return;
    if (found.isEmpty) {
      widget.onDone();
      return;
    }
    setState(() => _choices = FoundAccountChoices(found));
  }

  @override
  void dispose() {
    _choices?.dispose();
    super.dispose();
  }

  void _add() {
    final history = SmsHistoryScope.maybeOf(context);
    _choices!.add(history);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final choices = _choices;
    if (choices == null) {
      return const Scaffold(
        body: Center(
          child: _Rings(
            icon: Icons.account_balance_wallet_outlined,
            outer: 168,
            tile: 72,
          ),
        ),
      );
    }
    return ListenableBuilder(
      listenable: choices,
      builder: (context, _) {
        return _StepScaffold(
          onBack: widget.onBack,
          actionLabel: addLabel(choices),
          onAction: choices.chosen.isEmpty ? null : _add,
          onNotNow: widget.onDone,
          children: [
            const SizedBox(height: 28),
            const _Reveal(child: _Headline('We found\nyour accounts.')),
            const SizedBox(height: 14),
            const _Reveal(
              delay: Duration(milliseconds: 100),
              child: _Message('From your texts. Tick the ones to add.'),
            ),
            const SizedBox(height: 24),
            _Reveal(
              delay: const Duration(milliseconds: 200),
              child: FoundAccountList(choices: choices),
            ),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

class _FingerprintStep extends StatefulWidget {
  const _FingerprintStep({
    required this.appLock,
    required this.onBack,
    required this.onDone,
  });

  final AppLock appLock;
  final VoidCallback onBack;
  final VoidCallback onDone;

  @override
  State<_FingerprintStep> createState() => _FingerprintStepState();
}

class _FingerprintStepState extends State<_FingerprintStep> {
  bool _isAsking = false;

  Future<void> _turnOn() async {
    if (_isAsking) return;
    setState(() => _isAsking = true);
    final messenger = ScaffoldMessenger.of(context);
    final result = await widget.appLock.setEnabled(true);
    if (!mounted) return;
    setState(() => _isAsking = false);
    switch (result) {
      case AppLockChange.changed:
        widget.onDone();
      case AppLockChange.noFingerprint:
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Add a fingerprint in your phone\'s settings first.'),
          ),
        );
      case AppLockChange.notSaved:
        messenger.showSnackBar(
          const SnackBar(content: Text('Couldn\'t save that. Try again.')),
        );
      case AppLockChange.refused:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return _StepScaffold(
      step: 2,
      onBack: widget.onBack,
      actionLabel: 'Turn on fingerprint',
      onAction: _isAsking ? null : _turnOn,
      onNotNow: widget.onDone,
      children: const [
        Expanded(
          child: Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: _Reveal(
                from: Offset.zero,
                scale: 0.8,
                child: _Rings(icon: Icons.fingerprint, outer: 220, tile: 104),
              ),
            ),
          ),
        ),
        _Reveal(
          delay: Duration(milliseconds: 200),
          child: _Headline('Lock it to you.'),
        ),
        SizedBox(height: 14),
        _Reveal(
          delay: Duration(milliseconds: 300),
          child: _Message(
            'Use your fingerprint to open tunga, so your balances stay private.',
          ),
        ),
        SizedBox(height: 26),
      ],
    );
  }
}

/// A setup step: back and the step number above, the main action and Not now
/// below.
class _StepScaffold extends StatelessWidget {
  const _StepScaffold({
    this.step,
    required this.onBack,
    required this.actionLabel,
    required this.onAction,
    required this.onNotNow,
    required this.children,
  });

  /// Which numbered step it is, when it is one.
  final int? step;
  final VoidCallback onBack;
  final String actionLabel;
  final VoidCallback? onAction;
  final VoidCallback onNotNow;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _TopBar(
              onBack: onBack,
              trailing: step == null
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.only(right: 2),
                      child: Text(
                        'STEP $step OF 2',
                        semanticsLabel: 'Step $step of 2',
                        style: TungaText.overline.copyWith(
                          fontSize: 13,
                          letterSpacing: 13 * 0.12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
            ),
            Expanded(child: _FillOrScroll(children: children)),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TungaSpacing.gutter,
                0,
                TungaSpacing.gutter,
                TungaSpacing.base,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _MainButton(label: actionLabel, onPressed: onAction),
                  const SizedBox(height: TungaSpacing.base),
                  TextButton(
                    onPressed: onNotNow,
                    style: TextButton.styleFrom(
                      foregroundColor: TungaColors.secondaryText,
                      minimumSize: const Size.fromHeight(
                        TungaSpacing.tapTarget,
                      ),
                      textStyle: TungaText.body.copyWith(fontSize: 16),
                    ),
                    child: const Text('Not now'),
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

// Shared pieces.

/// Back, or something else, on the left, and [trailing] on the right.
class _TopBar extends StatelessWidget {
  const _TopBar({this.leading, this.onBack, required this.trailing});

  final Widget? leading;
  final VoidCallback? onBack;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        TungaSpacing.gutter,
        TungaSpacing.screen,
        TungaSpacing.gutter - 8,
        0,
      ),
      child: SizedBox(
        height: TungaSpacing.touchTarget,
        child: Row(
          children: [
            if (onBack case final onBack?)
              IconButton(
                tooltip: 'Back',
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(TungaSpacing.tapTarget),
                  foregroundColor: TungaColors.text,
                  side: BorderSide(color: TungaColors.border),
                ),
              )
            else
              ?leading,
            // Shrinks at large text rather than overflowing.
            Expanded(
              child: Align(
                alignment: Alignment.centerRight,
                child: FittedBox(fit: BoxFit.scaleDown, child: trailing),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Fills the height, with an [Expanded] child taking what's left, or scrolls
/// when the content is taller, as at large text.
class _FillOrScroll extends StatelessWidget {
  const _FillOrScroll({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: TungaSpacing.gutter),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

class _Headline extends StatelessWidget {
  const _Headline(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TungaText.screenTitle.copyWith(
        fontSize: 32,
        height: 1.12,
        letterSpacing: -0.6,
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TungaText.body.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: TungaColors.secondaryText,
      ),
    );
  }
}

class _MainButton extends StatelessWidget {
  const _MainButton({
    required this.label,
    required this.onPressed,
    this.hasArrow = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool hasArrow;

  @override
  Widget build(BuildContext context) {
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size.fromHeight(52),
        shape: const StadiumBorder(),
        textStyle: TungaText.body.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        child: Row(
          key: ValueKey(label),
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(child: Text(label, textAlign: TextAlign.center)),
            if (hasArrow) ...[
              const SizedBox(width: 10),
              const Icon(Icons.arrow_forward, size: 20),
            ],
          ],
        ),
      ),
    );
  }
}

/// A flat, outlined panel, as the cards in the pictures.
class _Panel extends StatelessWidget {
  const _Panel({required this.padding, required this.child});

  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: TungaColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: TungaColors.border),
      ),
      child: child,
    );
  }
}

class _IconTile extends StatelessWidget {
  const _IconTile(this.icon, {required this.size});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: TungaColors.raised,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: TungaColors.border),
      ),
      child: Icon(icon, size: size * 0.55, color: TungaColors.softText),
    );
  }
}

/// An icon in a rounded tile, inside an accent ring and a faint one. The rings
/// breathe, a ripple spreads from the tile, and the tile floats.
class _Rings extends StatefulWidget {
  const _Rings({required this.icon, required this.outer, required this.tile});

  final IconData icon;
  final double outer;
  final double tile;

  @override
  State<_Rings> createState() => _RingsState();
}

class _RingsState extends State<_Rings> with SingleTickerProviderStateMixin {
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_isStill(context)) {
      _loop.stop();
    } else if (!_loop.isAnimating) {
      _loop.repeat();
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final outer = widget.outer;
    final tile = widget.tile;
    final inner = (outer + tile) / 2 + outer * 0.04;
    final still = _isStill(context);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: outer,
        child: AnimatedBuilder(
          animation: _loop,
          builder: (context, _) {
            final t = _loop.value;
            // One slow breath per loop, from -1 to 1 and back.
            final breath = still ? 0.0 : math.sin(t * 2 * math.pi);
            final spread = Curves.easeOut.transform(t);
            return Stack(
              alignment: Alignment.center,
              children: [
                if (!still)
                  _Circle(
                    size: tile + (outer - tile) * spread,
                    color: TungaColors.primary.withValues(
                      alpha: 0.5 * (1 - spread),
                    ),
                  ),
                Transform.scale(
                  scale: 1 + 0.025 * breath,
                  child: _Circle(
                    size: outer / 1.03,
                    color: TungaColors.primary.withValues(
                      alpha: 0.75 + 0.25 * breath,
                    ),
                  ),
                ),
                Transform.scale(
                  scale: 1 - 0.03 * breath,
                  child: _Circle(size: inner, color: TungaColors.border),
                ),
                Transform.translate(
                  offset: Offset(0, -3 * breath),
                  child: Container(
                    width: tile,
                    height: tile,
                    decoration: BoxDecoration(
                      color: TungaColors.raised,
                      borderRadius: BorderRadius.circular(tile * 0.3),
                      border: Border.all(color: TungaColors.border),
                    ),
                    child: Icon(
                      widget.icon,
                      size: tile * 0.36,
                      color: TungaColors.primary,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Circle extends StatelessWidget {
  const _Circle({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: color),
      ),
    );
  }
}

// Motion.

/// Whether the phone asks for less motion. Everything then shows as it ends.
bool _isStill(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Such as `754,602`.
String _grouped(int amount) =>
    '$amount'.replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');

/// Runs once from 0 to 1 after [delay], building with how far along it is.
class _Entrance extends StatefulWidget {
  const _Entrance({
    this.delay = Duration.zero,
    this.duration = const Duration(milliseconds: 560),
    required this.builder,
  });

  final Duration delay;
  final Duration duration;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.delay + widget.duration,
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay.inMicroseconds /
          (widget.delay + widget.duration).inMicroseconds,
      1,
      curve: Curves.easeOutCubic,
    ),
  );
  bool _hasStarted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_hasStarted) return;
    _hasStarted = true;
    if (_isStill(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _progress,
    builder: (context, _) => widget.builder(context, _progress.value),
  );
}

/// Fades in while moving from [from] and growing from [scale] into place.
class _Reveal extends StatelessWidget {
  const _Reveal({
    this.delay = Duration.zero,
    this.from = const Offset(0, 18),
    this.scale = 1,
    required this.child,
  });

  final Duration delay;
  final Offset from;
  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return _Entrance(
      delay: delay,
      builder: (context, t) => Opacity(
        opacity: t.clamp(0, 1),
        child: Transform.translate(
          offset: from * (1 - t),
          child: Transform.scale(scale: scale + (1 - scale) * t, child: child),
        ),
      ),
    );
  }
}
