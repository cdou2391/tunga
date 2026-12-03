import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../accounts/account_form_screen.dart';
import '../accounts/account_labels.dart';
import '../accounts/accounts_found.dart';
import '../accounts/accounts_screen.dart' show AccountIcon;
import '../backup/backup_screen.dart';
import '../beneficiaries/beneficiary_types.dart' show formatDestination;
import '../discovery/suggestions.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../payments/account_finder.dart';
import '../payments/message_senders.dart';
import '../payments/provider_messages.dart';
import '../payments/sms_history.dart';
import '../security/app_lock.dart';
import '../theme/tunga_theme.dart';
import '../updates/app_update_scope.dart';
import '../widgets/person_avatar.dart';
import '../widgets/provider_logo.dart';
import '../widgets/tunga_wordmark.dart';

/// Where setup was left, so it carries on there if the app closes partway.
enum OnboardingCheckpoint {
  /// In step 1, setting up accounts.
  accounts,

  /// Step 1 is behind them; the fingerprint is next.
  security,
}

/// Remembers that first-time setup is finished, where it was left, or that a
/// backup was restored partway through it.
abstract class OnboardingStore {
  Future<bool> isDone();

  Future<void> markDone();

  /// Where setup was left, or null if it hasn't reached the steps.
  Future<OnboardingCheckpoint?> checkpoint();

  Future<void> saveCheckpoint(OnboardingCheckpoint at);

  /// Whether setup restored a backup, so it carries on after the restart.
  Future<bool> wasRestored();

  Future<void> markRestored();
}

class SecureOnboardingStore implements OnboardingStore {
  const SecureOnboardingStore({this._storage = const FlutterSecureStorage()});

  static const String _key = 'tunga_onboarding_done_v1';
  static const String _restoredKey = 'tunga_onboarding_restored_v1';
  static const String _checkpointKey = 'tunga_onboarding_checkpoint_v1';

  final FlutterSecureStorage _storage;

  @override
  Future<bool> isDone() async => await _storage.read(key: _key) == 'yes';

  @override
  Future<void> markDone() => _storage.write(key: _key, value: 'yes');

  @override
  Future<OnboardingCheckpoint?> checkpoint() async => OnboardingCheckpoint
      .values
      .asNameMap()[await _storage.read(key: _checkpointKey)];

  @override
  Future<void> saveCheckpoint(OnboardingCheckpoint at) =>
      _storage.write(key: _checkpointKey, value: at.name);

  @override
  Future<bool> wasRestored() async =>
      await _storage.read(key: _restoredKey) == 'yes';

  @override
  Future<void> markRestored() =>
      _storage.write(key: _restoredKey, value: 'yes');
}

/// Shows first-time setup, then [child]. Setup that was left partway carries
/// on where it was left. Someone with accounts who never started it used the
/// app before setup existed, so they go straight to [child]. After a backup is
/// restored, setup carries on from choosing whose messages to read.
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
  OnboardingCheckpoint? _checkpoint;

  /// Setup just finished and past texts are being brought in, so Getting
  /// ready shows before the app.
  bool _isPreparing = false;

  /// What Getting ready found in the texts, to approve before the app.
  List<Suggestion> _found = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    var isDone = true;
    var wasRestored = false;
    OnboardingCheckpoint? checkpoint;
    try {
      isDone = await widget.store.isDone();
      if (!isDone) {
        wasRestored = await widget.store.wasRestored();
        checkpoint = await widget.store.checkpoint();
      }
    } on Exception {
      // Setup is only a help, so a storage problem shouldn't stand in the way.
    }
    if (!mounted) return;
    setState(() {
      _wasRestored = wasRestored;
      _checkpoint = checkpoint;
      _isDone =
          isDone ||
          (!wasRestored &&
              checkpoint == null &&
              widget.ledger.accounts().isNotEmpty);
    });
  }

  Future<void> _saveCheckpoint(OnboardingCheckpoint at) async {
    try {
      await widget.store.saveCheckpoint(at);
    } on Exception {
      // Then an unfinished setup starts again from the beginning, or is
      // skipped if accounts were added, which loses nothing.
    }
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
        onDone: (found) => setState(() {
          _isPreparing = false;
          _found = found;
        }),
      ),
      true when _found.isNotEmpty => FoundInTextsScreen(
        ledger: widget.ledger,
        found: _found,
        onDone: () => setState(() => _found = const []),
      ),
      true => widget.child,
      false => OnboardingScreen(
        ledger: widget.ledger,
        appLock: widget.appLock,
        messages: widget.messages,
        onFinished: _finish,
        onRestore: _restore,
        isAfterRestore: _wasRestored,
        resumeAt: _checkpoint,
        onCheckpoint: _saveCheckpoint,
      ),
    };
  }
}

/// First-time setup: three pages on what tunga does, then step 1, setting up
/// accounts, from texts or by hand, then step 2, the fingerprint. Both steps
/// can be done later.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({
    super.key,
    required this.ledger,
    required this.appLock,
    required this.messages,
    required this.onFinished,
    this.onRestore,
    this.isAfterRestore = false,
    this.resumeAt,
    this.onCheckpoint,
  });

  final Ledger ledger;
  final AppLock appLock;
  final ProviderMessages messages;
  final VoidCallback onFinished;

  /// Restores a backup instead of starting fresh; offered on the intro.
  final VoidCallback? onRestore;

  /// A backup was just restored: setup starts at the messages and skips
  /// setting up accounts, which came with the backup.
  final bool isAfterRestore;

  /// Where setup was left last time, to carry on there.
  final OnboardingCheckpoint? resumeAt;

  /// Told when setup reaches a step, to carry on there if the app closes.
  final ValueChanged<OnboardingCheckpoint>? onCheckpoint;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

enum _Stage {
  intro,
  setup,
  senders,
  accounts,
  manual,
  notifications,
  fingerprint,
}

/// Why accounts are being added by hand.
enum _ManualReason {
  /// They chose to.
  chosen,

  /// They went on without SMS access.
  noSms,

  /// SMS access is on, but no accounts were found in the texts.
  noneFound,
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  late _Stage _stage = widget.isAfterRestore
      ? _Stage.senders
      : switch (widget.resumeAt) {
          null => _Stage.intro,
          OnboardingCheckpoint.accounts => _Stage.setup,
          OnboardingCheckpoint.security => _Stage.fingerprint,
        };

  /// Where the intro was left, so going back from the steps returns there.
  int _introPage = 0;

  _ManualReason _manualReason = _ManualReason.chosen;

  /// Senders chosen without SMS access, saved only if notification access is
  /// turned on to use them.
  Map<MessageInstitution, bool>? _unsavedSenders;

  bool get _restored => widget.isAfterRestore;

  void _go(_Stage stage) {
    setState(() => _stage = stage);
    if (stage == _Stage.setup) {
      widget.onCheckpoint?.call(OnboardingCheckpoint.accounts);
    } else if (stage == _Stage.fingerprint) {
      widget.onCheckpoint?.call(OnboardingCheckpoint.security);
    }
  }

  void _addByHand(_ManualReason reason) {
    _manualReason = reason;
    _go(_Stage.manual);
  }

  /// Notification access can stand in for SMS access, when there are senders
  /// to read.
  bool get _canOfferNotifications =>
      _unsavedSenders?.values.any((isOn) => isOn) ?? true;

  @override
  Widget build(BuildContext context) {
    return switch (_stage) {
      _Stage.intro => _Intro(
        initialPage: _introPage,
        onPageChanged: (page) => _introPage = page,
        onDone: () => _go(_restored ? _Stage.senders : _Stage.setup),
        onRestore: widget.onRestore,
      ),
      _Stage.setup => _SetupStep(
        onBack: () => _go(_Stage.intro),
        onAutomatic: () => _go(_Stage.senders),
        onManual: () => _addByHand(_ManualReason.chosen),
        onNotNow: () => _go(_Stage.fingerprint),
      ),
      _Stage.senders => _SendersStep(
        messages: widget.messages,
        onBack: () => _go(_restored ? _Stage.intro : _Stage.setup),
        onAllowed: () => _go(_restored ? _Stage.fingerprint : _Stage.accounts),
        onWithout: (unsaved) {
          _unsavedSenders = unsaved;
          if (_restored) {
            _go(
              _canOfferNotifications
                  ? _Stage.notifications
                  : _Stage.fingerprint,
            );
          } else {
            _addByHand(_ManualReason.noSms);
          }
        },
      ),
      _Stage.accounts => _AccountsStep(
        onBack: () => _go(_Stage.senders),
        onDone: () => _go(_Stage.fingerprint),
        onNoneFound: () => _addByHand(_ManualReason.noneFound),
      ),
      _Stage.manual => _ManualStep(
        ledger: widget.ledger,
        reason: _manualReason,
        onBack: () => _go(
          _manualReason == _ManualReason.chosen ? _Stage.setup : _Stage.senders,
        ),
        onDone: () => _go(_Stage.fingerprint),
        onNotifications:
            _manualReason == _ManualReason.noSms && _canOfferNotifications
            ? () => _go(_Stage.notifications)
            : null,
      ),
      _Stage.notifications => _NotificationsStep(
        messages: widget.messages,
        unsavedSenders: _unsavedSenders,
        onBack: () => _go(_restored ? _Stage.senders : _Stage.manual),
        onDone: () => _go(_Stage.fingerprint),
      ),
      _Stage.fingerprint => _FingerprintStep(
        appLock: widget.appLock,
        onBack: () => _go(_restored ? _Stage.senders : _Stage.setup),
        onDone: widget.onFinished,
      ),
    };
  }
}

/// Right after setup: past texts come in, then tunga looks through them for
/// regular income, regular payments and people paid often. It leaves with
/// what it found as soon as that's done; Go to Home leaves at once, with
/// nothing, for the import to finish in the background and Home to suggest
/// what's found.
class GettingReadyScreen extends StatefulWidget {
  const GettingReadyScreen({
    super.key,
    required this.ledger,
    required this.history,
    required this.onDone,
  });

  final Ledger ledger;
  final SmsHistoryController history;

  /// Called once, with what was found to approve.
  final ValueChanged<List<Suggestion>> onDone;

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
    final history = widget.history;
    await history.runIfNeverRun();
    await _untilImported(history);
    if (!mounted || _hasLeft) return;
    setState(() => _isLooking = true);
    // Let it say so before the looking holds up the next frame.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    if (!mounted || _hasLeft) return;
    final ledger = widget.ledger;
    _leave([
      for (final found in findSuggestions(
        ledger,
        now: DateTime.now(),
        currency: ledger.reportingCurrency,
      ))
        if (ledger.discovery.isOpen(found.key)) found,
    ]);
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

  void _leave([List<Suggestion> found = const []]) {
    if (_hasLeft || !mounted) return;
    _hasLeft = true;
    widget.onDone(found);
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
                    child: _Headline('Getting your money\norganised.'),
                  ),
                  const SizedBox(height: 14),
                  const _Reveal(
                    delay: Duration(milliseconds: 300),
                    child: _Message(
                      'We\'re bringing your transactions together and finding '
                      'useful ways to help you manage your money.',
                    ),
                  ),
                  const SizedBox(height: 26),
                  _Reveal(
                    delay: const Duration(milliseconds: 400),
                    child: ListenableBuilder(
                      listenable: widget.history,
                      builder: (context, _) => _ReadyProgress(
                        label: _isLooking
                            ? 'Finding useful suggestions'
                            : 'Importing your transactions',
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
                onPressed: () => _leave(),
                style: TextButton.styleFrom(
                  foregroundColor: TungaColors.secondaryText,
                  minimumSize: const Size.fromHeight(TungaSpacing.tapTarget),
                  textStyle: TungaText.body.copyWith(fontSize: 16),
                ),
                child: const Text('Go to Home'),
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

// What was found in the texts.

/// After Getting ready: what was found in the texts, a screen for each kind,
/// regular income, regular payments and people paid often. Each starts
/// ticked, to add with one tap, or can be opened to change first. Unticked
/// ones, and screens put off, are left for Home to suggest later.
class FoundInTextsScreen extends StatefulWidget {
  const FoundInTextsScreen({
    super.key,
    required this.ledger,
    required this.found,
    required this.onDone,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final List<Suggestion> found;
  final VoidCallback onDone;
  final DateTime Function() now;

  @override
  State<FoundInTextsScreen> createState() => _FoundInTextsScreenState();
}

class _FoundInTextsScreenState extends State<FoundInTextsScreen> {
  late final List<SuggestionKind> _kinds = [
    for (final kind in SuggestionKind.values)
      if (widget.found.any((found) => found.kind == kind)) kind,
  ];
  int _page = 0;

  void _next() {
    if (_page == _kinds.length - 1) {
      widget.onDone();
    } else {
      setState(() => _page++);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = _kinds[_page];
    return _FoundPage(
      key: ValueKey(kind),
      ledger: widget.ledger,
      kind: kind,
      found: [
        for (final found in widget.found)
          if (found.kind == kind) found,
      ],
      now: widget.now,
      onDone: _next,
    );
  }
}

class _FoundPage extends StatefulWidget {
  const _FoundPage({
    super.key,
    required this.ledger,
    required this.kind,
    required this.found,
    required this.now,
    required this.onDone,
  });

  final Ledger ledger;
  final SuggestionKind kind;
  final List<Suggestion> found;
  final DateTime Function() now;
  final VoidCallback onDone;

  @override
  State<_FoundPage> createState() => _FoundPageState();
}

class _FoundPageState extends State<_FoundPage> {
  late final Set<String> _ticked = {
    for (final found in widget.found) found.key,
  };

  /// Added through the form, changed first.
  final Set<String> _added = {};

  bool get _isPeople => widget.kind == SuggestionKind.saveRecipient;

  List<Suggestion> get _toAdd => [
    for (final found in widget.found)
      if (_ticked.contains(found.key) && !_added.contains(found.key)) found,
  ];

  Future<void> _change(Suggestion found) async {
    if (_added.contains(found.key)) return;
    final saved = await openSuggestion(
      context,
      widget.ledger,
      found,
      now: widget.now,
    );
    if (saved && mounted) setState(() => _added.add(found.key));
  }

  void _add() {
    var failed = 0;
    for (final found in _toAdd) {
      try {
        addSuggestion(widget.ledger, found, now: widget.now);
      } on Exception {
        // Left as a suggestion, for Home to offer later.
        failed++;
      }
    }
    if (failed > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            failed == 1
                ? 'Couldn\'t add 1 of them. tunga will suggest it later.'
                : 'Couldn\'t add $failed of them. tunga will suggest them '
                      'later.',
          ),
        ),
      );
    }
    widget.onDone();
  }

  String get _actionLabel {
    final count = _toAdd.length;
    if (count == 0 && _added.isNotEmpty) return 'Continue';
    if (_isPeople) return count == 1 ? 'Save 1 person' : 'Save $count people';
    return count == 1 ? 'Add 1 plan' : 'Add $count plans';
  }

  @override
  Widget build(BuildContext context) {
    final (title, message) = switch (widget.kind) {
      SuggestionKind.planIncome => (
        'Your regular\nincome.',
        'We found money you receive every month. Plan it to know what\'s '
            'coming, and when.',
      ),
      SuggestionKind.planPayment => (
        'Your regular\npayments.',
        'We found payments you make every month. Plan them to get a '
            'reminder before each is due.',
      ),
      SuggestionKind.saveRecipient => (
        'People you\npay often.',
        'Save them to pay them faster next time.',
      ),
    };
    final toAdd = _toAdd;
    return _StepScaffold(
      actionLabel: _actionLabel,
      onAction: toAdd.isNotEmpty
          ? _add
          : _added.isNotEmpty
          ? widget.onDone
          : null,
      onNotNow: widget.onDone,
      children: [
        const SizedBox(height: 28),
        _Reveal(child: _Headline(title)),
        const SizedBox(height: 14),
        _Reveal(
          delay: const Duration(milliseconds: 100),
          child: _Message('$message Tap one to change it first.'),
        ),
        const SizedBox(height: 20),
        Divider(height: 1, color: TungaColors.border),
        for (final (index, found) in widget.found.indexed) ...[
          _Reveal(
            delay: Duration(milliseconds: 200 + index * 80),
            from: const Offset(24, 0),
            child: _FoundRow(
              found: found,
              isTicked: _ticked.contains(found.key),
              isAdded: _added.contains(found.key),
              onTicked: (isTicked) => setState(
                () => isTicked
                    ? _ticked.add(found.key)
                    : _ticked.remove(found.key),
              ),
              onTap: () => _change(found),
            ),
          ),
          Divider(height: 1, color: TungaColors.border),
        ],
        if (!_isPeople) ...[
          const SizedBox(height: 16),
          Text(
            'Amounts and days are estimates from your texts. You can change '
            'them anytime.',
            style: TungaText.bodySmall.copyWith(
              color: TungaColors.tertiaryText,
            ),
          ),
        ],
        const SizedBox(height: 24),
      ],
    );
  }
}

/// One thing found, with what was seen, and a tick or, once added, a check.
class _FoundRow extends StatelessWidget {
  const _FoundRow({
    required this.found,
    required this.isTicked,
    required this.isAdded,
    required this.onTicked,
    required this.onTap,
  });

  final Suggestion found;
  final bool isTicked;
  final bool isAdded;
  final ValueChanged<bool> onTicked;
  final VoidCallback onTap;

  String get _detail {
    final times = found.times;
    if (times != null) {
      final number = formatDestination(found.phone!);
      final paid = 'Paid $times times lately';
      return found.name == number ? paid : '$number · ${paid.toLowerCase()}';
    }
    final about = 'About ${formatMoney(found.amountMinor!, found.currency!)}';
    final day = found.usualDay;
    return day == null ? about : '$about · around the ${ordinalDay(day)}';
  }

  @override
  Widget build(BuildContext context) {
    final icon = switch (found.kind) {
      SuggestionKind.planIncome => Icons.south_west,
      SuggestionKind.planPayment => Icons.event_repeat_outlined,
      SuggestionKind.saveRecipient => Icons.person_outline,
    };
    return MergeSemantics(
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              _IconTile(icon, size: 40),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      found.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TungaText.body.copyWith(fontSize: 17),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _detail,
                      style: TungaText.bodySmall.copyWith(fontSize: 13),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isAdded)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Icon(
                    Icons.check_circle,
                    color: TungaColors.positive,
                    semanticLabel: 'Added',
                  ),
                )
              else
                Checkbox(
                  value: isTicked,
                  semanticLabel: 'Add ${found.name}',
                  onChanged: (isTicked) => onTicked(isTicked ?? false),
                ),
            ],
          ),
        ),
      ),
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
                    picture: _KnowPicture(),
                    title: 'All your money,\nin one place.',
                    message:
                        'See your MoMo, bank and cash balances together. Your '
                        'payment messages can keep your transactions up to '
                        'date automatically.',
                  ),
                  _IntroPage(
                    picture: _MovePicture(),
                    title: 'Make payments\nmore easily.',
                    message:
                        'Send money, save the people you pay often and keep '
                        'track of your payments in one place.',
                  ),
                  _IntroPage(
                    picture: _ControlPicture(),
                    title: 'Know what you\ncan afford.',
                    message:
                        'Plan your bills, manage your spending and know how '
                        'much you can spend without affecting your '
                        'commitments.',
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

/// A picture in the space above, then what it's about. Tapping the picture
/// plays its story again; it changes nothing real.
class _IntroPage extends StatefulWidget {
  const _IntroPage({
    required this.picture,
    required this.title,
    required this.message,
  });

  final Widget picture;
  final String title;
  final String message;

  @override
  State<_IntroPage> createState() => _IntroPageState();
}

class _IntroPageState extends State<_IntroPage> {
  int _plays = 0;

  @override
  Widget build(BuildContext context) {
    return _FillOrScroll(
      children: [
        // A picture, so it keeps its size at large text, and scales down
        // where the screen is short.
        Expanded(
          child: Center(
            child: MediaQuery.withNoTextScaling(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: () => setState(() => _plays++),
                child: RepaintBoundary(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      width: math.min(
                        MediaQuery.sizeOf(context).width -
                            2 * TungaSpacing.gutter,
                        420,
                      ),
                      child: KeyedSubtree(
                        key: ValueKey(_plays),
                        child: widget.picture,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: TungaSpacing.screen),
        _Reveal(
          delay: const Duration(milliseconds: 150),
          child: _Headline(widget.title),
        ),
        const SizedBox(height: 14),
        _Reveal(
          delay: const Duration(milliseconds: 250),
          child: _Message(widget.message),
        ),
        const SizedBox(height: 26),
      ],
    );
  }
}

/// Where a picture's story is, in milliseconds from its start.
class _Clock {
  const _Clock(this.ms);

  final double ms;

  /// How far along a part starting at [start] and lasting [length] is, eased,
  /// from 0 to 1.
  double part(int start, int length, [Curve curve = Curves.easeOutCubic]) =>
      curve.transform(((ms - start) / length).clamp(0.0, 1.0));
}

/// Plays a picture's story once, rebuilding it with the [_Clock]. With less
/// motion asked for, it shows how the story ends. Nothing repeats, so nothing
/// runs once it's over or the page is gone.
class _Story extends StatefulWidget {
  const _Story({required this.length, required this.builder});

  final int length;
  final Widget Function(BuildContext context, _Clock clock) builder;

  @override
  State<_Story> createState() => _StoryState();
}

class _StoryState extends State<_Story> with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.length),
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
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AnimatedBuilder(
      animation: _controller,
      builder: (context, _) =>
          widget.builder(context, _Clock(_controller.value * widget.length)),
    ),
  );
}

/// Shows [child] [t] of the way in: fading up from [from].
class _In extends StatelessWidget {
  const _In(this.t, {this.from = const Offset(0, 14), required this.child});

  final double t;
  final Offset from;
  final Widget child;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: t,
    child: Transform.translate(offset: from * (1 - t), child: child),
  );
}

String _rwf(int amount) => 'RWF ${_grouped(amount)}';

/// Page one: three balances add up to one total, then a payment text turns
/// into a transaction and both the account and the total follow it.
class _KnowPicture extends StatelessWidget {
  const _KnowPicture();

  static const _accounts = [
    ('MTN MoMo', 'Mobile money', 512400),
    ('Bank of Kigali', 'Bank account', 230000),
    ('Cash', 'In your wallet', 12202),
  ];
  static const _paid = 8500;

  @override
  Widget build(BuildContext context) {
    return _Story(
      length: 2700,
      builder: (context, clock) {
        final total = clock.part(300, 900);
        final text = clock.part(1300, 400);
        final turns = clock.part(2000, 350);
        final follows = clock.part(2100, 500);
        // The MoMo card lights up as its balance changes, then settles.
        final lit = clock.part(2100, 250) * (1 - clock.part(2600, 100));
        final spent = (_paid * follows).round();
        final sum = _accounts.fold(0, (sum, account) => sum + account.$3);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _In(total, child: Text('TOTAL BALANCE', style: TungaText.overline)),
            const SizedBox(height: 8),
            Opacity(
              opacity: total,
              child: _BigFigure((sum * total).round() - spent, size: 44),
            ),
            const SizedBox(height: 18),
            for (final (index, (name, kind, balance)) in _accounts.indexed) ...[
              if (index > 0) const SizedBox(height: 6),
              _In(
                clock.part(const [0, 110, 190][index], 450),
                from: const Offset(0, 20),
                child: _SampleAccount(
                  logo: index == 2
                      ? _IconTile(Icons.payments_outlined, size: 32)
                      : ProviderLogo(provider: name, size: 32),
                  name: name,
                  kind: kind,
                  balance: _rwf(index == 0 ? balance - spent : balance),
                  lit: index == 0 ? lit : 0,
                ),
              ),
            ],
            const SizedBox(height: 14),
            Stack(
              children: [
                Opacity(
                  opacity: text * (1 - turns),
                  child: Transform.translate(
                    offset: Offset(-24 * (1 - text), 0),
                    child: const _SampleText(),
                  ),
                ),
                Positioned.fill(
                  child: Opacity(
                    opacity: turns,
                    child: Transform.scale(
                      scale: 0.94 + 0.06 * turns,
                      child: const _SampleTransaction(),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SampleAccount extends StatelessWidget {
  const _SampleAccount({
    required this.logo,
    required this.name,
    required this.kind,
    required this.balance,
    this.lit = 0,
  });

  final Widget logo;
  final String name;
  final String kind;
  final String balance;

  /// How much it's lit up, from 0 to 1, as its balance changes.
  final double lit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: TungaColors.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Color.lerp(TungaColors.border, TungaColors.primary, lit)!,
          width: 1 + lit,
        ),
      ),
      child: Row(
        children: [
          logo,
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  style: TungaText.body.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  kind,
                  maxLines: 1,
                  style: TungaText.bodySmall.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          Text(balance, style: TungaText.figure.copyWith(fontSize: 15)),
        ],
      ),
    );
  }
}

/// MTN's text about the payment, made up.
class _SampleText extends StatelessWidget {
  const _SampleText();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: TungaColors.raised,
        borderRadius: const BorderRadius.only(
          topLeft: Radius.circular(18),
          topRight: Radius.circular(18),
          bottomRight: Radius.circular(18),
          bottomLeft: Radius.circular(4),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('M-MONEY', style: TungaText.overline)),
              Text('now', style: TungaText.caption),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'You have paid RWF 8,500 to City Market. Your new balance is '
            'RWF 503,900.',
            style: TungaText.bodySmall.copyWith(
              color: TungaColors.softText,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

/// What tunga made of the text.
class _SampleTransaction extends StatelessWidget {
  const _SampleTransaction();

  @override
  Widget build(BuildContext context) {
    return _Panel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          _IconTile(Icons.shopping_cart_outlined, size: 36),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Groceries · City Market',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TungaText.body.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text.rich(
                  TextSpan(
                    children: [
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
                  maxLines: 1,
                  style: TungaText.bodySmall.copyWith(fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            '−${_rwf(8500)}',
            style: TungaText.figure.copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// Page two: choosing someone, an amount and the MoMo account to pay from,
/// then the payment on its way. It shows as confirmed only once MTN's message
/// arrives, as in the app.
class _MovePicture extends StatefulWidget {
  const _MovePicture();

  @override
  State<_MovePicture> createState() => _MovePictureState();
}

class _MovePictureState extends State<_MovePicture> {
  static const _people = ['Eric', 'Aline', 'Jean', 'Grace'];
  static const _amount = 25000;

  /// Who's chosen; tapping another person chooses them.
  int _chosen = 0;

  @override
  Widget build(BuildContext context) {
    return _Story(
      length: 2900,
      builder: (context, clock) {
        final ring = clock.part(450, 250);
        final amount = clock.part(650, 600);
        final from = clock.part(900, 400);
        final sending = clock.part(1300, 600, Curves.easeInOutCubic);
        final waiting = clock.part(1300, 300);
        final confirmed = clock.part(2400, 350);
        final person = _people[_chosen];
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('SEND TO', style: TungaText.overline),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final (index, name) in _people.indexed)
                  _In(
                    clock.part(const [0, 90, 160, 220][index], 400),
                    child: GestureDetector(
                      onTap: () => setState(() => _chosen = index),
                      child: Column(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                width: 2,
                                color: index == _chosen
                                    ? TungaColors.primary.withValues(
                                        alpha: ring,
                                      )
                                    : Colors.transparent,
                              ),
                            ),
                            child: PersonAvatar(name: name, radius: 22),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            name,
                            style: TungaText.bodySmall.copyWith(
                              fontSize: 12,
                              color: index == _chosen
                                  ? TungaColors.text
                                  : TungaColors.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _In(amount, child: Text('AMOUNT', style: TungaText.overline)),
            const SizedBox(height: 6),
            Opacity(
              opacity: amount,
              child: _BigFigure((_amount * amount).round(), size: 40),
            ),
            const SizedBox(height: 14),
            _In(
              from,
              child: _Panel(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    const ProviderLogo(provider: 'MTN MoMo', size: 32),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'From MTN MoMo',
                        style: TungaText.body.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    // The money heads to the person chosen.
                    SizedBox(
                      width: 72,
                      height: 12,
                      child: Stack(
                        alignment: Alignment.centerLeft,
                        children: [
                          Container(height: 2, color: TungaColors.border),
                          Container(
                            height: 2,
                            width: 72 * sending,
                            color: TungaColors.primary,
                          ),
                          Positioned(
                            left: 60 * sending,
                            child: Opacity(
                              opacity: sending == 0 ? 0 : 1,
                              child: Container(
                                width: 12,
                                height: 12,
                                decoration: BoxDecoration(
                                  color: TungaColors.primary,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PersonAvatar(name: person, radius: 14),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Stack(
              children: [
                Opacity(
                  opacity: waiting * (1 - confirmed),
                  child: _SampleStatus(
                    icon: Icons.hourglass_empty,
                    color: TungaColors.secondaryText,
                    title: 'Waiting for MTN MoMo\'s message',
                    detail: 'Finish with your PIN on MTN\'s screen.',
                  ),
                ),
                Positioned.fill(
                  child: Opacity(
                    opacity: confirmed,
                    child: _SampleStatus(
                      icon: Icons.check_circle_outline,
                      color: TungaColors.positive,
                      title: 'Payment confirmed',
                      detail: 'M-Money\'s message says $person was paid.',
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SampleStatus extends StatelessWidget {
  const _SampleStatus({
    required this.icon,
    required this.color,
    required this.title,
    required this.detail,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: TungaColors.raised,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TungaText.body.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(detail, style: TungaText.bodySmall.copyWith(fontSize: 12)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Page three: what's in the accounts, less each commitment, leaves what's
/// safe to spend, as tunga works it out. Each is counted once.
class _ControlPicture extends StatefulWidget {
  const _ControlPicture();

  @override
  State<_ControlPicture> createState() => _ControlPictureState();
}

class _ControlPictureState extends State<_ControlPicture> {
  static const _available = 750000;
  static const _commitments = [
    ('Rent', 'Planned payment', 300000),
    ('Loan repayment', 'Planned payment', 150000),
    ('Food', 'Essential budget', 120000),
    ('School fees', 'Goal', 55000),
  ];
  static const _shades = [1.0, 0.7, 0.48, 0.3];

  /// The commitment tapped, to pick out its share.
  int? _picked;

  @override
  Widget build(BuildContext context) {
    return _Story(
      length: 2300,
      builder: (context, clock) {
        final head = clock.part(0, 500);
        final shares = [
          for (final start in const [500, 700, 860, 980])
            clock.part(start, 450),
        ];
        final setAside = _commitments.indexed.fold(
          0,
          (sum, item) => sum + (item.$2.$3 * shares[item.$1]).round(),
        );
        final safe = (_available * head).round() - setAside;
        final safeShows = clock.part(400, 400);
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _In(
              head,
              child: Row(
                children: [
                  Expanded(
                    child: Text('IN YOUR ACCOUNTS', style: TungaText.overline),
                  ),
                  Text(
                    _rwf((_available * head).round()),
                    style: TungaText.figure.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Opacity(
              opacity: head,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 12,
                  child: Stack(
                    children: [
                      Container(color: TungaColors.raised),
                      Row(
                        children: [
                          for (final (index, (_, _, amount))
                              in _commitments.indexed)
                            Expanded(
                              // At least 1, as 0 isn't a share; a 750,000th is too thin to see.
                              flex: math.max(
                                1,
                                (amount * shares[index]).round(),
                              ),
                              child: Container(
                                color: TungaColors.primary.withValues(
                                  alpha:
                                      _shades[index] *
                                      (_picked == null || _picked == index
                                          ? 1
                                          : 0.3),
                                ),
                              ),
                            ),
                          // What's left, safe to spend.
                          Expanded(
                            flex: _available - setAside,
                            child: const SizedBox(),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 10),
            for (final (index, (name, kind, amount)) in _commitments.indexed)
              _In(
                shares[index],
                from: const Offset(16, 0),
                child: GestureDetector(
                  onTap: () =>
                      setState(() => _picked = _picked == index ? null : index),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: TungaColors.primary.withValues(
                              alpha: _shades[index],
                            ),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                name,
                                style: TungaText.body.copyWith(
                                  fontSize: 15,
                                  fontWeight: _picked == index
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                ),
                              ),
                              Text(
                                kind,
                                style: TungaText.bodySmall.copyWith(
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '−${_rwf(amount)}',
                          style: TungaText.figure.copyWith(fontSize: 15),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Divider(height: 1, color: TungaColors.border),
            const SizedBox(height: 12),
            _In(
              safeShows,
              child: Text(
                'SAFE TO SPEND',
                style: TungaText.overline.copyWith(color: TungaColors.primary),
              ),
            ),
            const SizedBox(height: 6),
            Opacity(
              opacity: safeShows,
              child: _BigFigure(safe < 0 ? 0 : safe, size: 36),
            ),
          ],
        );
      },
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
              style: TungaText.currencyPrefix.copyWith(
                fontSize: size < 50 ? 13 : 14,
                letterSpacing: 1,
              ),
            ),
          ),
          SizedBox(width: size * 0.18),
          Text(
            _grouped(amount),
            style: TungaText.hero.copyWith(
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

/// Step 1 begins with how to set up accounts: from texts, or by hand.
class _SetupStep extends StatelessWidget {
  const _SetupStep({
    required this.onBack,
    required this.onAutomatic,
    required this.onManual,
    required this.onNotNow,
  });

  final VoidCallback onBack;
  final VoidCallback onAutomatic;
  final VoidCallback onManual;
  final VoidCallback onNotNow;

  @override
  Widget build(BuildContext context) {
    return _StepScaffold(
      step: 1,
      onBack: onBack,
      onNotNow: onNotNow,
      children: [
        const SizedBox(height: 28),
        const _Reveal(child: _Headline('Set up your\naccounts.')),
        const SizedBox(height: 14),
        const _Reveal(
          delay: Duration(milliseconds: 100),
          child: _Message('Choose how you want to start tracking your money.'),
        ),
        const SizedBox(height: 28),
        _Reveal(
          delay: const Duration(milliseconds: 200),
          child: _Choice(
            icon: Icons.sms_outlined,
            title: 'Find accounts automatically',
            description:
                'Use your payment messages to find your accounts and record '
                'your transactions.',
            isRecommended: true,
            onTap: onAutomatic,
          ),
        ),
        const SizedBox(height: 12),
        _Reveal(
          delay: const Duration(milliseconds: 300),
          child: _Choice(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Add accounts yourself',
            description:
                'Enter your accounts and balances without giving access to '
                'your messages.',
            onTap: onManual,
          ),
        ),
        const SizedBox(height: 24),
      ],
    );
  }
}

/// Saves which senders tunga reads; false if that failed.
Future<bool> _saveSenders(
  ProviderMessages messages,
  Map<MessageInstitution, bool> isOn,
) async {
  if (messages is! MessageSenderSettings) return true;
  final settings = messages as MessageSenderSettings;
  try {
    for (final group in MessageInstitution.values) {
      for (final sender in group.senders) {
        await settings.setSenderEnabled(sender, isOn[group] ?? false);
      }
    }
  } on Exception {
    return false;
  }
  return true;
}

class _SendersStep extends StatefulWidget {
  const _SendersStep({
    required this.messages,
    required this.onBack,
    required this.onAllowed,
    required this.onWithout,
  });

  final ProviderMessages messages;
  final VoidCallback onBack;

  /// The senders are saved and tunga can read the texts on the phone.
  final VoidCallback onAllowed;

  /// Going on without SMS access, with the senders chosen if they weren't
  /// saved, or null if they were.
  final ValueChanged<Map<MessageInstitution, bool>?> onWithout;

  @override
  State<_SendersStep> createState() => _SendersStepState();
}

class _SendersStepState extends State<_SendersStep> {
  final Map<MessageInstitution, bool> _isOn = {
    for (final group in MessageInstitution.values) group: true,
  };
  bool _isSaving = false;

  /// Saves the choice, then asks for SMS access with Android's own dialog.
  /// Refusing is respected: nothing else is asked for.
  Future<void> _allow() async {
    if (_isSaving) return;
    setState(() => _isSaving = true);
    final messenger = ScaffoldMessenger.of(context);
    if (!await _saveSenders(widget.messages, _isOn)) {
      if (mounted) setState(() => _isSaving = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn\'t save that. Try again.')),
      );
      return;
    }
    var allowed = false;
    if (widget.messages case final SmsInbox inbox) {
      try {
        allowed = await inbox.requestSmsAccess() == SmsAccess.granted;
      } on Exception {
        // Taken as refused.
      }
    }
    if (!mounted) return;
    setState(() => _isSaving = false);
    allowed ? widget.onAllowed() : widget.onWithout(null);
  }

  @override
  Widget build(BuildContext context) {
    final anyOn = _isOn.values.any((isOn) => isOn);
    return _StepScaffold(
      step: 1,
      onBack: widget.onBack,
      actionLabel: 'Allow SMS access',
      onAction: anyOn && !_isSaving ? _allow : null,
      notNowLabel: 'Continue without SMS access',
      onNotNow: _isSaving ? null : () => widget.onWithout(Map.of(_isOn)),
      children: [
        const SizedBox(height: 28),
        const _Reveal(child: _Headline('Track your money\nautomatically.')),
        const SizedBox(height: 14),
        const _Reveal(
          delay: Duration(milliseconds: 100),
          child: _Message(
            'Choose the payment messages tunga should use to update your '
            'balances and transactions.',
          ),
        ),
        const SizedBox(height: 20),
        const _Reveal(
          delay: Duration(milliseconds: 200),
          child: _Disclosure(
            title: 'How tunga uses your SMS',
            points: [
              (
                Icons.sms_outlined,
                'With your permission, tunga checks your SMS from the last 6 '
                    'months, and new ones as they arrive, even when the app '
                    'is closed, to find payment messages from the providers '
                    'you turn on.',
              ),
              (
                Icons.filter_alt_outlined,
                'Texts from other senders are ignored and never kept.',
              ),
              (
                Icons.lock_outline,
                'Your financial information stays encrypted on your phone. '
                    'Your messages are not sent to a server.',
              ),
              (Icons.tune, 'You can change this anytime in Settings.'),
            ],
          ),
        ),
        const SizedBox(height: 20),
        Divider(height: 1, color: TungaColors.border),
        for (final (index, group) in MessageInstitution.values.indexed) ...[
          _Reveal(
            delay: Duration(milliseconds: 300 + index * 100),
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
                          Text(
                            'Texts from ${group.senderNames}',
                            style: TungaText.bodySmall.copyWith(
                              fontSize: 13,
                              color: TungaColors.tertiaryText,
                            ),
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
/// person ticks. With none found, they can add accounts by hand.
class _AccountsStep extends StatefulWidget {
  const _AccountsStep({
    required this.onBack,
    required this.onDone,
    required this.onNoneFound,
  });

  final VoidCallback onBack;
  final VoidCallback onDone;
  final VoidCallback onNoneFound;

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
      widget.onNoneFound();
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
      return Scaffold(
        body: Center(
          child: Semantics(
            liveRegion: true,
            label: 'Looking for your accounts',
            child: const _Rings(
              icon: Icons.account_balance_wallet_outlined,
              outer: 168,
              tile: 72,
            ),
          ),
        ),
      );
    }
    final count = choices.found.length;
    return ListenableBuilder(
      listenable: choices,
      builder: (context, _) {
        return _StepScaffold(
          step: 1,
          onBack: widget.onBack,
          actionLabel: addLabel(choices),
          onAction: choices.chosen.isEmpty ? null : _add,
          onNotNow: widget.onDone,
          children: [
            const SizedBox(height: 28),
            _Reveal(
              child: _Headline(
                count == 1
                    ? 'We found\n1 account.'
                    : 'We found\n$count accounts.',
              ),
            ),
            const SizedBox(height: 14),
            const _Reveal(
              delay: Duration(milliseconds: 100),
              child: _Message(
                'Choose the accounts you want to add. Balances are the latest '
                'ones in your texts, not live from your bank.',
              ),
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

/// Adding accounts by hand, with the account form used everywhere else, and
/// each added account shown as it will appear.
class _ManualStep extends StatefulWidget {
  const _ManualStep({
    required this.ledger,
    required this.reason,
    required this.onBack,
    required this.onDone,
    this.onNotifications,
  });

  final Ledger ledger;
  final _ManualReason reason;
  final VoidCallback onBack;
  final VoidCallback onDone;

  /// Offers notification access instead of SMS access.
  final VoidCallback? onNotifications;

  @override
  State<_ManualStep> createState() => _ManualStepState();
}

class _ManualStepState extends State<_ManualStep> {
  late List<(TrackedAccount, int)> _accounts = _read();

  List<(TrackedAccount, int)> _read() => [
    for (final account in widget.ledger.accounts())
      (account, widget.ledger.balanceOf(account.id)),
  ];

  Future<void> _add() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AccountFormScreen(ledger: widget.ledger),
      ),
    );
    if (added == true && mounted) setState(() => _accounts = _read());
  }

  @override
  Widget build(BuildContext context) {
    final hasAccounts = _accounts.isNotEmpty;
    final (title, message) = switch (widget.reason) {
      _ when hasAccounts => (
        _accounts.length == 1
            ? 'Your first account\nis ready.'
            : 'Your accounts\nare ready.',
        'You can add more now, or anytime from Accounts.',
      ),
      _ManualReason.noneFound => (
        'No accounts found\nin your texts.',
        'You can add your accounts yourself, with the balance each holds '
            'today.',
      ),
      _ => (
        'Add your first\naccount.',
        'You can track your money without giving tunga access to your '
            'messages.',
      ),
    };
    return _StepScaffold(
      step: 1,
      onBack: widget.onBack,
      actionLabel: hasAccounts ? 'Continue' : 'Add an account',
      onAction: hasAccounts ? widget.onDone : _add,
      notNowLabel: hasAccounts ? 'Add another account' : 'Not now',
      onNotNow: hasAccounts ? _add : widget.onDone,
      children: [
        const SizedBox(height: 28),
        if (!hasAccounts) ...[
          const Center(
            child: _Reveal(
              from: Offset.zero,
              scale: 0.8,
              child: _Rings(
                icon: Icons.account_balance_wallet_outlined,
                outer: 168,
                tile: 72,
              ),
            ),
          ),
          const SizedBox(height: 32),
        ],
        _Reveal(key: ValueKey(title), child: _Headline(title)),
        const SizedBox(height: 14),
        _Reveal(
          key: ValueKey(message),
          delay: const Duration(milliseconds: 100),
          child: _Message(message),
        ),
        const SizedBox(height: 24),
        for (final (index, (account, balance)) in _accounts.indexed) ...[
          if (index > 0) const SizedBox(height: 8),
          _Reveal(
            key: ValueKey(account.id),
            delay: const Duration(milliseconds: 150),
            scale: 0.94,
            child: _AddedAccount(account: account, balanceMinor: balance),
          ),
        ],
        if (!hasAccounts && widget.onNotifications != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: widget.onNotifications,
              style: TextButton.styleFrom(
                foregroundColor: TungaColors.primary,
                textStyle: TungaText.body,
                minimumSize: const Size(0, TungaSpacing.touchTarget),
                padding: EdgeInsets.zero,
              ),
              child: const Text('Use payment notifications instead'),
            ),
          ),
        const SizedBox(height: 24),
      ],
    );
  }
}

/// An account just added, as a row with its balance and a tick.
class _AddedAccount extends StatelessWidget {
  const _AddedAccount({required this.account, required this.balanceMinor});

  final TrackedAccount account;
  final int balanceMinor;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: _Panel(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            AccountIcon(account: account, background: TungaColors.raised),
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
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    accountSubtitle(account),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TungaText.bodySmall,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatMoney(balanceMinor, account.currency),
              style: TungaText.figure.copyWith(fontSize: 16),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.check_circle,
              size: 20,
              color: TungaColors.positive,
              semanticLabel: 'Added',
            ),
          ],
        ),
      ),
    );
  }
}

/// Notification access, explained, as a separate choice for someone who went
/// on without SMS access. Never opened without them asking.
class _NotificationsStep extends StatefulWidget {
  const _NotificationsStep({
    required this.messages,
    required this.unsavedSenders,
    required this.onBack,
    required this.onDone,
  });

  final ProviderMessages messages;

  /// Senders chosen but not yet saved, saved when this is turned on.
  final Map<MessageInstitution, bool>? unsavedSenders;
  final VoidCallback onBack;
  final VoidCallback onDone;

  @override
  State<_NotificationsStep> createState() => _NotificationsStepState();
}

class _NotificationsStepState extends State<_NotificationsStep> {
  bool _isBusy = false;

  Future<void> _turnOn() async {
    if (_isBusy) return;
    setState(() => _isBusy = true);
    final messenger = ScaffoldMessenger.of(context);
    final unsaved = widget.unsavedSenders;
    if (unsaved != null && !await _saveSenders(widget.messages, unsaved)) {
      if (mounted) setState(() => _isBusy = false);
      messenger.showSnackBar(
        const SnackBar(content: Text('Couldn\'t save that. Try again.')),
      );
      return;
    }
    try {
      await widget.messages.openSettings();
    } on Exception {
      // It can be turned on later in Settings.
    }
    if (!mounted) return;
    setState(() => _isBusy = false);
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return _StepScaffold(
      step: 1,
      onBack: widget.onBack,
      actionLabel: 'Open notification settings',
      onAction: _isBusy ? null : _turnOn,
      onNotNow: widget.onDone,
      children: const [
        SizedBox(height: 28),
        Center(
          child: _Reveal(
            from: Offset.zero,
            scale: 0.8,
            child: _Rings(
              icon: Icons.notifications_none_outlined,
              outer: 168,
              tile: 72,
            ),
          ),
        ),
        SizedBox(height: 32),
        _Reveal(
          delay: Duration(milliseconds: 150),
          child: _Headline('Use payment\nnotifications instead.'),
        ),
        SizedBox(height: 14),
        _Reveal(
          delay: Duration(milliseconds: 250),
          child: _Message(
            'tunga can record new payments from the notifications your SMS '
            'app shows, for the providers you chose.',
          ),
        ),
        SizedBox(height: 20),
        _Reveal(
          delay: Duration(milliseconds: 350),
          child: _Disclosure(
            title: 'Before you turn it on',
            points: [
              (
                Icons.history,
                'Texts you received before can\'t be read this way, so past '
                    'transactions won\'t be added.',
              ),
              (
                Icons.notifications_outlined,
                'Android lets tunga see your notifications. tunga ignores '
                    'everything except messages from the providers you chose '
                    'in your SMS app.',
              ),
              (
                Icons.schedule,
                'Payments are recorded while tunga is running. Ones that '
                    'arrive while it\'s fully closed may be missed.',
              ),
              (
                Icons.tune,
                'You can turn this off anytime in your phone\'s settings.',
              ),
            ],
          ),
        ),
        SizedBox(height: 24),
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
    final problem = switch (result) {
      AppLockChange.changed || AppLockChange.refused => null,
      AppLockChange.noFingerprint =>
        'This phone has no fingerprint set up. Add one in your phone\'s '
            'settings, or choose Not now.',
      AppLockChange.lockedOut =>
        'Too many tries. Wait a moment, then try again.',
      AppLockChange.notSaved => 'Couldn\'t save that. Try again.',
    };
    if (result == AppLockChange.changed) {
      widget.onDone();
    } else if (problem != null) {
      messenger.showSnackBar(SnackBar(content: Text(problem)));
    }
  }

  @override
  Widget build(BuildContext context) {
    return _StepScaffold(
      step: 2,
      onBack: widget.onBack,
      actionLabel: 'Enable fingerprint lock',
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
          child: _Headline('Keep your money\nprivate.'),
        ),
        SizedBox(height: 14),
        _Reveal(
          delay: Duration(milliseconds: 300),
          child: _Message(
            'Use your fingerprint to protect access to tunga. Your data is '
            'already encrypted on your phone; this stops other people '
            'opening the app.',
          ),
        ),
        SizedBox(height: 26),
      ],
    );
  }
}

/// A setup step: back and the step number above, the main action, if there
/// is one, and a quieter way on below.
class _StepScaffold extends StatelessWidget {
  const _StepScaffold({
    this.step,
    this.onBack,
    this.actionLabel,
    this.onAction,
    this.notNowLabel = 'Not now',
    required this.onNotNow,
    required this.children,
  });

  /// Which numbered step it is, when it is one.
  final int? step;
  final VoidCallback? onBack;
  final String? actionLabel;
  final VoidCallback? onAction;
  final String notNowLabel;
  final VoidCallback? onNotNow;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final actionLabel = this.actionLabel;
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
                  if (actionLabel != null) ...[
                    _MainButton(label: actionLabel, onPressed: onAction),
                    const SizedBox(height: TungaSpacing.base),
                  ],
                  TextButton(
                    onPressed: onNotNow,
                    style: TextButton.styleFrom(
                      foregroundColor: TungaColors.secondaryText,
                      minimumSize: const Size.fromHeight(
                        TungaSpacing.tapTarget,
                      ),
                      textStyle: TungaText.body.copyWith(fontSize: 16),
                    ),
                    child: Text(notNowLabel, textAlign: TextAlign.center),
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

/// One way to set up, as a card to tap.
class _Choice extends StatelessWidget {
  const _Choice({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.isRecommended = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;
  final bool isRecommended;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: TungaColors.card,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: isRecommended ? TungaColors.primary : TungaColors.border,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              _IconTile(icon, size: 44),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isRecommended) ...[
                      Text(
                        'RECOMMENDED',
                        semanticsLabel: 'Recommended.',
                        style: TungaText.overline.copyWith(
                          color: TungaColors.primary,
                        ),
                      ),
                      const SizedBox(height: 4),
                    ],
                    Text(
                      title,
                      style: TungaText.body.copyWith(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(description, style: TungaText.bodySmall),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Icon(Icons.chevron_right, color: TungaColors.secondaryText),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a permission lets tunga do, point by point, before it's asked for.
class _Disclosure extends StatelessWidget {
  const _Disclosure({required this.title, required this.points});

  final String title;
  final List<(IconData, String)> points;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: TungaColors.raised,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
          ),
          for (final (icon, text) in points) ...[
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, size: 18, color: TungaColors.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    text,
                    style: TungaText.bodySmall.copyWith(
                      color: TungaColors.softText,
                      height: 1.4,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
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
  const _Entrance({this.delay = Duration.zero, required this.builder});

  static const Duration duration = Duration(milliseconds: 560);

  final Duration delay;
  final Widget Function(BuildContext context, double t) builder;

  @override
  State<_Entrance> createState() => _EntranceState();
}

class _EntranceState extends State<_Entrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: widget.delay + _Entrance.duration,
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    curve: Interval(
      widget.delay.inMicroseconds /
          (widget.delay + _Entrance.duration).inMicroseconds,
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
    super.key,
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
