import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../ledger/ledger.dart';
import '../payments/message_senders.dart';
import '../payments/provider_messages.dart';
import '../security/app_lock.dart';
import '../theme/ranga_theme.dart';
import '../widgets/provider_logo.dart';
import '../widgets/ranga_wordmark.dart';

/// Remembers that first-time setup is finished.
abstract class OnboardingStore {
  Future<bool> isDone();

  Future<void> markDone();
}

class SecureOnboardingStore implements OnboardingStore {
  const SecureOnboardingStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'ranga_onboarding_done_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> isDone() async => await _storage.read(key: _key) == 'yes';

  @override
  Future<void> markDone() => _storage.write(key: _key, value: 'yes');
}

/// Shows first-time setup, then [child]. Someone who already has accounts has
/// used the app before, so they go straight to [child].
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

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var isDone = true;
    try {
      isDone = await widget.store.isDone();
    } on Exception {
      // Setup is only a help, so a storage problem shouldn't stand in the way.
    }
    if (!mounted) return;
    setState(() => _isDone = isDone || widget.ledger.accounts().isNotEmpty);
  }

  Future<void> _finish() async {
    setState(() => _isDone = true);
    try {
      await widget.store.markDone();
    } on Exception {
      // Having an account skips setup next time. Without one, it just shows
      // again, which does no harm.
    }
  }

  @override
  Widget build(BuildContext context) {
    return switch (_isDone) {
      null => const Scaffold(body: SizedBox.shrink()),
      true => widget.child,
      false => OnboardingScreen(
        appLock: widget.appLock,
        messages: widget.messages,
        onFinished: _finish,
      ),
    };
  }
}

/// First-time setup: three pages on what Ranga does, then choosing whose
/// messages it reads, then the fingerprint. Both steps can be done later.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.appLock,
    required this.messages,
    required this.onFinished,
  });

  final AppLock appLock;
  final ProviderMessages messages;
  final VoidCallback onFinished;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

enum _Stage { intro, senders, fingerprint }

class _OnboardingScreenState extends State<OnboardingScreen> {
  _Stage _stage = _Stage.intro;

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
      ),
      _Stage.senders => _SendersStep(
        messages: widget.messages,
        onBack: () => _go(_Stage.intro),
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

// The intro.

class _Intro extends StatefulWidget {
  const _Intro({
    required this.initialPage,
    required this.onPageChanged,
    required this.onDone,
  });

  final int initialPage;
  final ValueChanged<int> onPageChanged;
  final VoidCallback onDone;

  @override
  State<_Intro> createState() => _IntroState();
}

class _IntroState extends State<_Intro> {
  static const _duration = Duration(milliseconds: 300);

  late final _pages = PageController(initialPage: widget.initialPage);
  late int _page = widget.initialPage;

  static const _actions = ['Get started', 'Next', 'Set up Ranga'];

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
                      child: RangaWordmark(height: 22),
                    )
                  : null,
              onBack: _page == 0 ? null : _back,
              trailing: TextButton(
                onPressed: widget.onDone,
                style: TextButton.styleFrom(
                  foregroundColor: RangaColors.secondaryText,
                  textStyle: RangaText.body.copyWith(fontSize: 16),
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
                        'Ranga reads payment messages from the senders you '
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
                RangaSpacing.gutter,
                0,
                RangaSpacing.gutter,
                RangaSpacing.screen,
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
        const SizedBox(height: RangaSpacing.screen),
        _Headline(title),
        const SizedBox(height: 14),
        _Message(message),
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
          Text('NET WORTH', style: RangaText.overline),
          const SizedBox(height: 10),
          const _BigFigure('754,602', size: 54),
          const SizedBox(height: 26),
          const _SampleAccount(
            logo: ProviderLogo(provider: 'MTN MoMo', size: 36),
            name: 'MTN MoMo',
            kind: 'Mobile money',
            balance: 'RWF 512,400',
          ),
          const SizedBox(height: 8),
          const _SampleAccount(
            logo: ProviderLogo(provider: 'Bank of Kigali', size: 36),
            name: 'Bank of Kigali',
            kind: 'Bank account',
            balance: 'RWF 230,000',
          ),
          const SizedBox(height: 8),
          _SampleAccount(
            logo: _IconTile(Icons.payments_outlined, size: 36),
            name: 'Cash',
            kind: 'In your wallet',
            balance: 'RWF 12,202',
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
                  style: RangaText.body.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(kind, maxLines: 1, style: RangaText.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(balance, style: RangaText.figure.copyWith(fontSize: 16)),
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
        color: RangaColors.primary,
        shape: BoxShape.circle,
      ),
    );
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The provider's SMS.
          FractionallySizedBox(
            alignment: Alignment.centerLeft,
            widthFactor: 0.85,
            child: Container(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
              decoration: BoxDecoration(
                color: RangaColors.raised,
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
                        child: Text('MTN MOMO', style: RangaText.overline),
                      ),
                      Text('now', style: RangaText.caption),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'You have paid RWF 1,500 to IREMBO Ltd. Your new balance '
                    'is RWF 743,000.',
                    style: RangaText.body.copyWith(
                      fontWeight: FontWeight.w400,
                      color: RangaColors.softText,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 12, 0, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                children: [
                  dot,
                  const SizedBox(height: 6),
                  dot,
                  const SizedBox(height: 6),
                  dot,
                ],
              ),
            ),
          ),
          // What Ranga made of it.
          _Panel(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                _IconTile(Icons.people_outline, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Family support · IREMBO Ltd',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: RangaText.body.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text.rich(
                        TextSpan(
                          children: [
                            const TextSpan(text: 'Today  '),
                            WidgetSpan(
                              alignment: PlaceholderAlignment.middle,
                              child: Icon(
                                Icons.check,
                                size: 13,
                                color: RangaColors.positive,
                              ),
                            ),
                            TextSpan(
                              text: ' Confirmed by message',
                              style: TextStyle(color: RangaColors.positive),
                            ),
                          ],
                        ),
                        style: RangaText.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '−RWF 1,500',
                  style: RangaText.figure.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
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

class _SpendingPicture extends StatelessWidget {
  const _SpendingPicture();

  static const _spent = [
    ('Rent and housing', 80000),
    ('Food and groceries', 52500),
    ('Transport', 31000),
    ('Family support', 24600),
    ('Other', 15450),
  ];

  static String _money(int amount) {
    final digits = '$amount';
    final grouped = digits.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    return 'RWF $grouped';
  }

  @override
  Widget build(BuildContext context) {
    final most = _spent.first.$2;
    final total = _spent.fold(0, (sum, row) => sum + row.$2);
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('SPENT THIS MONTH', style: RangaText.overline),
          const SizedBox(height: 10),
          _BigFigure(_money(total).substring(4), size: 40),
          const SizedBox(height: 22),
          for (final (index, (label, amount)) in _spent.indexed) ...[
            if (index > 0) const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: RangaText.body,
                  ),
                ),
                Text(
                  _money(amount),
                  style: RangaText.body.copyWith(
                    fontWeight: FontWeight.w400,
                    color: RangaColors.secondaryText,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: amount / most,
                minHeight: 7,
                backgroundColor: RangaColors.raised,
                color: index == 0
                    ? RangaColors.primary
                    : RangaColors.tertiaryText,
                borderRadius: BorderRadius.circular(4),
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
  const _BigFigure(this.digits, {required this.size});

  final String digits;
  final double size;

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      alignment: Alignment.centerLeft,
      fit: BoxFit.scaleDown,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.only(top: size * 0.12),
            child: Text(
              'RWF',
              style: RangaText.currencyPrefix.copyWith(
                fontSize: size < 50 ? 13 : 14,
                letterSpacing: 1,
              ),
            ),
          ),
          SizedBox(width: size * 0.18),
          Text(
            digits,
            style: RangaText.hero.copyWith(
              fontSize: size,
              letterSpacing: -size * 0.03,
            ),
          ),
        ],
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
                      ? RangaColors.primary
                      : RangaColors.tertiaryText.withValues(alpha: 0.5),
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

/// Whose messages Ranga reads: one switch for each provider, covering all of
/// that provider's sender IDs.
enum _SenderGroup {
  mtn('MTN MoMo', 'Payments, transfers and balances', {
    MessageSender.mMoney,
    MessageSender.momo,
  }),
  bk('Bank of Kigali', 'Account alerts', {
    MessageSender.bk,
    MessageSender.bkBank,
  });

  const _SenderGroup(this.provider, this.description, this.senders);

  final String provider;
  final String description;
  final Set<MessageSender> senders;
}

class _SendersStep extends StatefulWidget {
  const _SendersStep({
    required this.messages,
    required this.onBack,
    required this.onDone,
  });

  final ProviderMessages messages;
  final VoidCallback onBack;
  final VoidCallback onDone;

  @override
  State<_SendersStep> createState() => _SendersStepState();
}

class _SendersStepState extends State<_SendersStep> {
  final Map<_SenderGroup, bool> _isOn = {
    for (final group in _SenderGroup.values) group: true,
  };
  bool _isSaving = false;

  /// Saves the choice, then opens Android's notification access, where the
  /// person allows it. Setup carries on behind it.
  Future<void> _allow() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final source = widget.messages;
      if (source is MessageSenderSettings) {
        final settings = source as MessageSenderSettings;
        for (final group in _SenderGroup.values) {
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
    try {
      await widget.messages.openSettings();
    } on Exception {
      // It can be allowed later in Profile.
    }
    if (!mounted) return;
    setState(() => _isSaving = false);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    final anyOn = _isOn.values.any((isOn) => isOn);
    return _StepScaffold(
      step: 1,
      onBack: widget.onBack,
      actionLabel: 'Allow message access',
      onAction: anyOn && !_isSaving ? _allow : null,
      onNotNow: widget.onDone,
      children: [
        const SizedBox(height: 28),
        const Center(
          child: _Rings(icon: Icons.sms_outlined, outer: 168, tile: 72),
        ),
        const SizedBox(height: 32),
        const _Headline('Choose who\nRanga can read.'),
        const SizedBox(height: 14),
        const _Message(
          'Ranga only reads messages from the senders you turn on. You can '
          'change this anytime in Profile.',
        ),
        const SizedBox(height: 24),
        Divider(height: 1, color: RangaColors.border),
        for (final group in _SenderGroup.values) ...[
          MergeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  ProviderLogo(provider: group.provider, size: 40),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          group.provider,
                          style: RangaText.body.copyWith(fontSize: 17),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          group.description,
                          style: RangaText.bodySmall.copyWith(fontSize: 13),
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
          Divider(height: 1, color: RangaColors.border),
        ],
        const SizedBox(height: 24),
      ],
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
              child: _Rings(icon: Icons.fingerprint, outer: 220, tile: 104),
            ),
          ),
        ),
        _Headline('Lock it to you.'),
        SizedBox(height: 14),
        _Message(
          'Use your fingerprint to open Ranga, so your balances stay private.',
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
    required this.step,
    required this.onBack,
    required this.actionLabel,
    required this.onAction,
    required this.onNotNow,
    required this.children,
  });

  final int step;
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
              trailing: Padding(
                padding: const EdgeInsets.only(right: 2),
                child: Text(
                  'STEP $step OF 2',
                  semanticsLabel: 'Step $step of 2',
                  style: RangaText.overline.copyWith(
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
                RangaSpacing.gutter,
                0,
                RangaSpacing.gutter,
                RangaSpacing.base,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _MainButton(label: actionLabel, onPressed: onAction),
                  const SizedBox(height: RangaSpacing.base),
                  TextButton(
                    onPressed: onNotNow,
                    style: TextButton.styleFrom(
                      foregroundColor: RangaColors.secondaryText,
                      minimumSize: const Size.fromHeight(
                        RangaSpacing.tapTarget,
                      ),
                      textStyle: RangaText.body.copyWith(fontSize: 16),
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
        RangaSpacing.gutter,
        RangaSpacing.screen,
        RangaSpacing.gutter - 8,
        0,
      ),
      child: SizedBox(
        height: RangaSpacing.tapTarget,
        child: Row(
          children: [
            if (onBack case final onBack?)
              IconButton(
                tooltip: 'Back',
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back),
                style: IconButton.styleFrom(
                  fixedSize: const Size.square(RangaSpacing.tapTarget),
                  foregroundColor: RangaColors.text,
                  side: BorderSide(color: RangaColors.border),
                ),
              )
            else
              ?leading,
            const Spacer(),
            Flexible(
              flex: 4,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: trailing,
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
        padding: const EdgeInsets.symmetric(horizontal: RangaSpacing.gutter),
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
      style: RangaText.screenTitle.copyWith(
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
      style: RangaText.body.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w400,
        height: 1.4,
        color: RangaColors.secondaryText,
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
        textStyle: RangaText.body.copyWith(
          fontSize: 16,
          fontWeight: FontWeight.w600,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(label, textAlign: TextAlign.center)),
          if (hasArrow) ...[
            const SizedBox(width: 10),
            const Icon(Icons.arrow_forward, size: 20),
          ],
        ],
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
        color: RangaColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: RangaColors.border),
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
        color: RangaColors.raised,
        borderRadius: BorderRadius.circular(size * 0.3),
        border: Border.all(color: RangaColors.border),
      ),
      child: Icon(icon, size: size * 0.55, color: RangaColors.softText),
    );
  }
}

/// An icon in a rounded tile, inside an accent ring and a faint one.
class _Rings extends StatelessWidget {
  const _Rings({required this.icon, required this.outer, required this.tile});

  final IconData icon;
  final double outer;
  final double tile;

  @override
  Widget build(BuildContext context) {
    final inner = (outer + tile) / 2 + outer * 0.04;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: outer,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: RangaColors.primary),
              ),
            ),
            Container(
              width: inner,
              height: inner,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: RangaColors.border),
              ),
            ),
            Container(
              width: tile,
              height: tile,
              decoration: BoxDecoration(
                color: RangaColors.raised,
                borderRadius: BorderRadius.circular(tile * 0.3),
                border: Border.all(color: RangaColors.border),
              ),
              child: Icon(icon, size: tile * 0.36, color: RangaColors.primary),
            ),
          ],
        ),
      ),
    );
  }
}
