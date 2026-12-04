import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show RenderProxyBox;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../accounts/account_form_screen.dart';
import '../accounts/account_labels.dart';
import '../accounts/accounts_found.dart';
import '../accounts/accounts_screen.dart' show AccountIcon;
import '../backup/backup_screen.dart';
import '../beneficiaries/beneficiary_types.dart'
    show formatDestination, initialsOf;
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
import '../widgets/detail_rows.dart' show DetailRow;
import '../widgets/person_avatar.dart' show personColorsOf;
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

  /// What's done and what's happening, with the real counts: the accounts
  /// added, the transactions recorded from the texts so far, then the looking.
  Widget _readySteps() {
    final history = widget.history;
    final accounts = widget.ledger.accounts().length;
    final isImporting = history.isRunning && !_isLooking;
    final recorded = history.recorded;
    final imports = history.isRunning || history.last != null;
    String count(int n, String one, String many) =>
        '${_grouped(n)} ${n == 1 ? one : many}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _ReadyStep(
          label: '${count(accounts, 'account', 'accounts')} added',
          isDone: true,
        ),
        if (imports)
          isImporting
              ? _ReadyStep(
                  label: 'Importing your transactions',
                  detail: recorded == 0 ? null : '${_grouped(recorded)} so far',
                  progress: history.total == 0
                      ? null
                      : history.done / history.total,
                  isActive: true,
                )
              : _ReadyStep(
                  label:
                      '${count(recorded, 'transaction', 'transactions')} '
                      'imported',
                  isDone: true,
                ),
        _ReadyStep(label: 'Finding useful suggestions', isActive: _isLooking),
      ],
    );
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
                      builder: (context, _) => _readySteps(),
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

/// One line of Getting ready: ticked once done, with a thin bar under it
/// while it's happening, filling as texts come in, or moving, without a
/// share, where there's nothing to count. Waiting ones are quieter.
class _ReadyStep extends StatelessWidget {
  const _ReadyStep({
    required this.label,
    this.detail,
    this.progress,
    this.isDone = false,
    this.isActive = false,
  });

  final String label;
  final String? detail;
  final double? progress;
  final bool isDone;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final isWaiting = !isDone && !isActive;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: isActive,
            child: Row(
              children: [
                SizedBox.square(
                  dimension: 20,
                  child: isDone
                      ? Icon(
                          Icons.check_circle,
                          size: 20,
                          color: TungaColors.primary,
                        )
                      : Icon(
                          Icons.radio_button_unchecked,
                          size: 20,
                          color: isActive
                              ? TungaColors.primary
                              : TungaColors.tertiaryText,
                        ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    style: TungaText.bodySmall.copyWith(
                      color: isWaiting
                          ? TungaColors.tertiaryText
                          : isDone
                          ? TungaColors.text
                          : TungaColors.secondaryText,
                    ),
                  ),
                ),
                if (detail case final detail?)
                  Text(
                    detail,
                    style: TungaText.bodySmall.copyWith(
                      color: TungaColors.secondaryText,
                    ),
                  ),
              ],
            ),
          ),
          if (isActive) ...[
            const SizedBox(height: TungaSpacing.base),
            Padding(
              padding: const EdgeInsets.only(left: 30),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  // Still, without animation, when motion is turned down.
                  value: progress ?? (_isStill(context) ? 0 : null),
                  minHeight: 4,
                  color: TungaColors.primary,
                  backgroundColor: TungaColors.raised,
                ),
              ),
            ),
          ],
        ],
      ),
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
              child: _PictureSpace(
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

/// Asks the page for only [_least] height, so the picture takes the space
/// the words leave, scaled down to fit, rather than pushing them off the
/// screen. The page scrolls once even that much won't fit, as at large text.
class _PictureSpace extends SingleChildRenderObjectWidget {
  const _PictureSpace({super.child});

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPictureSpace();
}

class _RenderPictureSpace extends RenderProxyBox {
  static const double _least = 220;

  @override
  double computeMinIntrinsicHeight(double width) => _least;

  @override
  double computeMaxIntrinsicHeight(double width) => _least;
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

/// A tunga screen in miniature: laid out at a phone's width with the app's
/// own styles, then scaled into the picture. Its top shows, [scroll] pixels
/// down, and the rest fades out as if it carried on below.
class _MiniScreen extends StatelessWidget {
  const _MiniScreen({required this.child, this.scroll = 0, this.over});

  final Widget child;
  final double scroll;

  /// Drawn above the screen, such as a notification.
  final Widget? over;

  static const double width = 360;
  static const double height = 480;

  @override
  Widget build(BuildContext context) {
    final ground = TungaColors.background;
    // A set size, so nothing inside is asked how big it would like to be.
    return AspectRatio(
      aspectRatio: width / height,
      child: FittedBox(
        child: Container(
          width: width,
          height: height,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: ground,
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: TungaColors.border, width: 1.5),
          ),
          child: Stack(
            children: [
              OverflowBox(
                alignment: Alignment.topCenter,
                minHeight: 0,
                maxHeight: double.infinity,
                child: Transform.translate(
                  offset: Offset(0, -scroll),
                  child: child,
                ),
              ),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 48,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [ground.withValues(alpha: 0), ground],
                    ),
                  ),
                ),
              ),
              ?over,
            ],
          ),
        ),
      ),
    );
  }
}

/// The screen's own padding, as in the app.
Widget _inset(Widget child) => Padding(
  padding: const EdgeInsets.symmetric(horizontal: TungaSpacing.gutter),
  child: child,
);

/// Where a tap lands: a ring spreading out and fading, [t] of the way.
class _Tap extends StatelessWidget {
  const _Tap(this.t, {required this.child});

  final double t;
  final Widget child;

  @override
  Widget build(BuildContext context) => Stack(
    alignment: Alignment.center,
    clipBehavior: Clip.none,
    children: [
      child,
      if (t > 0 && t < 1)
        Opacity(
          opacity: 0.3 * (1 - t),
          child: Transform.scale(
            scale: 0.4 + 0.9 * t,
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: TungaColors.primary,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
    ],
  );
}

/// A screen's main figure, as on Home: the amount large, its currency small.
class _MiniHero extends StatelessWidget {
  const _MiniHero(this.amount);

  final int amount;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: Alignment.centerLeft,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 8, right: 6),
          child: Text('RWF', style: TungaText.currencyPrefix),
        ),
        Text(_grouped(amount), maxLines: 1, style: TungaText.hero),
      ],
    ),
  );
}

/// A round outlined button, as in the screens' headers.
class _MiniRoundButton extends StatelessWidget {
  const _MiniRoundButton(this.icon, {this.size = TungaSpacing.tapTarget});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: TungaColors.border),
    ),
    child: Icon(icon, size: 20, color: TungaColors.text),
  );
}

/// Page one: Home. Net worth counts up, then MTN's text about a payment
/// arrives, and the MoMo account and net worth follow it.
class _KnowPicture extends StatelessWidget {
  const _KnowPicture();

  static const _momo = 512400;
  static const _assets = 512400 + 230000 + 12202;
  static const _paid = 8500;

  @override
  Widget build(BuildContext context) {
    return _Story(
      length: 3000,
      builder: (context, clock) {
        final counts = clock.part(100, 900);
        final arrives = clock.part(1100, 350);
        final leaves = clock.part(1900, 250, Curves.easeInCubic);
        final scroll = clock.part(1950, 450, Curves.easeInOutCubic);
        final follows = clock.part(2350, 400);
        // The MoMo card lights up as its balance changes, then settles.
        final lit = clock.part(2350, 250) * (1 - clock.part(2800, 200));
        final spent = (_paid * follows).round();
        final worth = (_assets * counts).round() - spent;
        return _In(
          clock.part(0, 500),
          child: _MiniScreen(
            scroll: 112 * scroll,
            over: Positioned(
              left: 10,
              right: 10,
              top: 10,
              child: Opacity(
                opacity: arrives * (1 - leaves),
                child: Transform.translate(
                  offset: Offset(0, -90 * (1 - arrives) - 90 * leaves),
                  child: const _SampleNotification(),
                ),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: 14),
                _inset(
                  Row(
                    children: [
                      TungaWordmark(height: 26),
                      const Spacer(),
                      const _MiniRoundButton(Icons.notifications_none),
                      const SizedBox(width: TungaSpacing.base),
                      const _MiniRoundButton(Icons.person_outline),
                    ],
                  ),
                ),
                const SizedBox(height: 22),
                _inset(
                  Row(
                    children: [
                      Expanded(
                        child: Text('NET WORTH', style: TungaText.overline),
                      ),
                      Icon(
                        Icons.visibility_outlined,
                        size: 20,
                        color: TungaColors.secondaryText,
                      ),
                      const SizedBox(width: 12),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                _inset(_MiniHero(worth)),
                const SizedBox(height: 18),
                _inset(Divider(color: TungaColors.border)),
                const SizedBox(height: 14),
                _inset(
                  IntrinsicHeight(
                    child: Row(
                      children: [
                        Expanded(child: _figure('Assets', _rwf(worth))),
                        VerticalDivider(width: 33, color: TungaColors.border),
                        Expanded(child: _figure('Liabilities', _rwf(0))),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 22),
                _inset(
                  Row(
                    children: [
                      for (final (label, icon) in const [
                        ('Send', Icons.send_outlined),
                        ('Scan QR', Icons.qr_code_scanner),
                        ('Pay', Icons.receipt_long_outlined),
                        ('Airtime', Icons.phone_outlined),
                        ('Record', Icons.add_circle_outline),
                      ])
                        Expanded(child: _MiniAction(label, icon)),
                    ],
                  ),
                ),
                const SizedBox(height: 28),
                _inset(const _MiniHeading('Accounts')),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.only(left: TungaSpacing.gutter),
                  child: IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        SizedBox(
                          width: 302,
                          child: _MiniAccountCard(
                            balance: _rwf(_momo - spent),
                            lit: lit,
                          ),
                        ),
                        const SizedBox(width: 10),
                        // The next account, waiting at the edge.
                        Expanded(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: TungaColors.card,
                              borderRadius: const BorderRadius.horizontal(
                                left: Radius.circular(TungaSpacing.cardRadius),
                              ),
                              border: Border.all(color: TungaColors.border),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var dot = 0; dot < 3; dot++)
                      Container(
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        width: dot == 0 ? 20 : 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: dot == 0
                              ? TungaColors.primary
                              : TungaColors.secondaryText.withValues(
                                  alpha: 0.35,
                                ),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 28),
                _inset(const _MiniHeading('Quick send')),
                const SizedBox(height: 12),
                _inset(
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      for (final name in const [
                        'Aline M.',
                        'Eric N.',
                        'Grace U.',
                        'Jean K.',
                      ])
                        Column(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: TungaColors.raised,
                                shape: BoxShape.circle,
                                border: Border.all(color: TungaColors.border),
                              ),
                              child: Text(
                                initialsOf(name),
                                style: TungaText.initials,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              name.split(' ').first,
                              style: TungaText.caption.copyWith(
                                color: TungaColors.softText,
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        );
      },
    );
  }

  static Widget _figure(String label, String amount) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: TungaText.caption),
      const SizedBox(height: 2),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Text(amount, maxLines: 1, style: TungaText.figure),
      ),
    ],
  );
}

/// One of Home's quick actions: an icon tile and a label.
class _MiniAction extends StatelessWidget {
  const _MiniAction(this.label, this.icon);

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: TungaColors.iconTint,
          border: Border.all(color: TungaColors.border),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 22, color: TungaColors.primary),
      ),
      const SizedBox(height: TungaSpacing.base),
      Text(
        label,
        maxLines: 1,
        style: TungaText.caption.copyWith(color: TungaColors.softText),
      ),
    ],
  );
}

/// A section's title with View all, as on Home.
class _MiniHeading extends StatelessWidget {
  const _MiniHeading(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(child: Text(title, style: TungaText.sectionTitle)),
      Text(
        'View all',
        style: TungaText.bodySmall.copyWith(color: TungaColors.secondaryText),
      ),
      Icon(Icons.chevron_right, size: 20, color: TungaColors.secondaryText),
    ],
  );
}

/// Home's card for the MoMo account, lit up [lit] as its balance changes.
class _MiniAccountCard extends StatelessWidget {
  const _MiniAccountCard({required this.balance, required this.lit});

  final String balance;
  final double lit;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    decoration: BoxDecoration(
      color: TungaColors.card,
      borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      border: Border.all(
        color: Color.lerp(TungaColors.border, TungaColors.primary, lit)!,
        width: 1 + lit,
      ),
    ),
    child: Row(
      children: [
        const ProviderLogo(provider: 'MTN MoMo'),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'MoMo',
                style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
              ),
              Text('MTN MoMo', style: TungaText.caption),
            ],
          ),
        ),
        Text(balance, style: TungaText.figure),
      ],
    ),
  );
}

/// MTN's text about the payment as it arrives on the phone, made up.
class _SampleNotification extends StatelessWidget {
  const _SampleNotification();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        // Solid, so the screen doesn't show through.
        color: Color.alphaBlend(TungaColors.card, TungaColors.background),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: TungaColors.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(
              alpha: TungaColors.isDark ? 0.5 : 0.12,
            ),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: TungaColors.primary,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.sms_outlined,
              size: 18,
              color: TungaColors.onPrimary,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: 'M-Money',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: TungaColors.text,
                        ),
                      ),
                      const TextSpan(text: ' · now'),
                    ],
                  ),
                  style: TungaText.caption,
                ),
                const SizedBox(height: 2),
                Text(
                  'You have paid RWF 8,500 to City Market. Your new balance '
                  'is RWF 503,900.',
                  style: TungaText.bodySmall.copyWith(
                    color: TungaColors.softText,
                    height: 1.35,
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

/// Page two: Pay. A saved person is chosen and a suggested amount tapped,
/// then the payment's screen waits for MTN's message, and shows it as
/// confirmed only once the message arrives, as in the app.
class _MovePicture extends StatelessWidget {
  const _MovePicture();

  static const _person = 'Eric N.';
  static const _amount = 25000;

  @override
  Widget build(BuildContext context) {
    return _Story(
      length: 3000,
      builder: (context, clock) {
        final chosen = clock.part(550, 250);
        final typed = clock.part(1150, 200);
        final scrolls = clock.part(800, 300, Curves.easeInOutCubic);
        // Forward to the payment's screen, which comes in from the right.
        final onward = clock.part(1600, 450, Curves.easeInOutCubic);
        final confirmed = clock.part(2500, 350);
        return _In(
          clock.part(0, 500),
          child: _MiniScreen(
            child: Stack(
              children: [
                if (onward < 1)
                  Opacity(
                    opacity: 1 - onward,
                    child: Transform.translate(
                      offset: Offset(-60 * onward, -48 * scrolls),
                      child: _MiniPay(
                        chosen: chosen,
                        typed: typed,
                        tapsPerson: clock.part(450, 450),
                        tapsAmount: clock.part(1100, 450),
                      ),
                    ),
                  ),
                if (onward > 0)
                  Opacity(
                    opacity: onward,
                    child: Transform.translate(
                      offset: Offset(60 * (1 - onward), 0),
                      child: _MiniPaymentStatus(
                        confirmed: confirmed,
                        dots: clock.ms / 1200 % 1,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The Pay screen, sending money from MoMo: [chosen] of the way to the person
/// being chosen, and [typed] to the amount.
class _MiniPay extends StatelessWidget {
  const _MiniPay({
    required this.chosen,
    required this.typed,
    required this.tapsPerson,
    required this.tapsAmount,
  });

  final double chosen;
  final double typed;
  final double tapsPerson;
  final double tapsAmount;

  @override
  Widget build(BuildContext context) {
    final person = personColorsOf(_MovePicture._person);
    final amountStyle = TungaText.amount.copyWith(
      color: Color.lerp(TungaColors.tertiaryText, TungaColors.text, typed),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 64,
          child: _inset(
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Pay', style: TungaText.screenTitle),
            ),
          ),
        ),
        _inset(
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: TungaColors.card,
              borderRadius: BorderRadius.circular(TungaSpacing.touchTarget / 2),
              border: Border.all(color: TungaColors.border),
            ),
            child: Row(
              children: [
                for (final (label, isSelected) in const [
                  ('Send money', true),
                  ('Pay', false),
                ])
                  Expanded(
                    child: Container(
                      height: TungaSpacing.tapTarget,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: isSelected ? TungaColors.segmentSelected : null,
                        shape: StadiumBorder(
                          side: isSelected
                              ? BorderSide(color: TungaColors.primary)
                              : BorderSide.none,
                        ),
                      ),
                      child: Text(
                        label,
                        style: TungaText.chip.copyWith(
                          color: isSelected
                              ? TungaColors.text
                              : TungaColors.secondaryText,
                          fontWeight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        _inset(
          Row(
            children: [
              for (final (index, (label, icon, isSelected)) in const [
                ('Momo', Icons.smartphone_outlined, true),
                ('eKash', Icons.account_balance_outlined, false),
              ].indexed) ...[
                if (index > 0) const SizedBox(width: TungaSpacing.base),
                Expanded(child: _MiniOption(label, icon, isSelected)),
              ],
            ],
          ),
        ),
        const SizedBox(height: 14),
        _inset(
          Container(
            decoration: BoxDecoration(
              color: TungaColors.card,
              borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
              border: Border.all(color: TungaColors.border),
            ),
            child: Column(
              children: [
                _MiniPayRow(
                  tile: const ProviderLogo(provider: 'MTN MoMo', size: 36),
                  label: 'FROM',
                  value: 'MoMo',
                  trailing: Row(
                    children: [
                      Text(_rwf(503900), style: TungaText.bodySmall),
                      const SizedBox(width: TungaSpacing.fine),
                      Icon(
                        Icons.keyboard_arrow_down,
                        color: TungaColors.secondaryText,
                      ),
                    ],
                  ),
                ),
                Divider(height: 1, color: TungaColors.border),
                _Tap(
                  tapsPerson,
                  child: Stack(
                    children: [
                      Opacity(
                        opacity: chosen,
                        child: _MiniPayRow(
                          tile: _MiniTile(
                            color: person.background,
                            child: Text(
                              initialsOf(_MovePicture._person),
                              style: TungaText.initials.copyWith(
                                fontSize: 13,
                                color: person.foreground,
                              ),
                            ),
                          ),
                          label: 'TO',
                          value: _MovePicture._person,
                          detail: 'MTN MoMo • +250 780 000 002',
                          trailing: Row(
                            children: [
                              Text(
                                'Change',
                                style: TungaText.chip.copyWith(
                                  color: TungaColors.primary,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.north_east,
                                size: 16,
                                color: TungaColors.primary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      Positioned.fill(
                        child: Opacity(
                          opacity: 1 - chosen,
                          child: _MiniPayRow(
                            tile: _MiniTile(
                              color: TungaColors.iconTint,
                              child: Icon(
                                Icons.phone_outlined,
                                size: 18,
                                color: TungaColors.primary,
                              ),
                            ),
                            label: 'TO',
                            isActive: true,
                            value: '07X XXX XXXX',
                            valueColor: TungaColors.tertiaryText,
                            trailing: Icon(
                              Icons.people_outline,
                              color: TungaColors.secondaryText,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 22),
        Text('AMOUNT', textAlign: TextAlign.center, style: TungaText.overline),
        const SizedBox(height: TungaSpacing.fine),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text('RWF', style: TungaText.currencyPrefix),
            const SizedBox(width: TungaSpacing.base),
            Text(
              typed < 0.5 ? '0' : _grouped(_MovePicture._amount),
              style: amountStyle,
            ),
            const SizedBox(width: TungaSpacing.fine),
            Container(
              width: 2,
              height: amountStyle.fontSize! * 1.05,
              color: TungaColors.primary,
            ),
          ],
        ),
        const SizedBox(height: 14),
        _inset(
          Row(
            children: [
              for (final (index, amount) in const [
                5000,
                10000,
                25000,
                50000,
              ].indexed) ...[
                if (index > 0) const SizedBox(width: TungaSpacing.base),
                Expanded(
                  child: amount == _MovePicture._amount
                      ? _Tap(tapsAmount, child: _MiniChip(amount, typed))
                      : _MiniChip(amount, 0),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 40),
      ],
    );
  }
}

/// A choice such as Momo or eKash, as on Pay.
class _MiniOption extends StatelessWidget {
  const _MiniOption(this.label, this.icon, this.isSelected);

  final String label;
  final IconData icon;
  final bool isSelected;

  @override
  Widget build(BuildContext context) => Container(
    height: TungaSpacing.tapTarget,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: TungaColors.card,
      borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
      border: Border.all(
        color: isSelected ? TungaColors.primary : TungaColors.border,
      ),
    ),
    child: Row(
      children: [
        Icon(
          icon,
          size: 18,
          color: isSelected ? TungaColors.softText : TungaColors.secondaryText,
        ),
        const SizedBox(width: TungaSpacing.base + 2),
        Expanded(
          child: Text(
            label,
            style: TungaText.body.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        Container(
          width: 16,
          height: 16,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: isSelected ? TungaColors.primary : null,
            border: isSelected
                ? null
                : Border.all(color: TungaColors.secondaryText, width: 1.5),
          ),
        ),
      ],
    ),
  );
}

/// The leading square of a row in Pay's From/To card.
class _MiniTile extends StatelessWidget {
  const _MiniTile({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: 36,
    height: 36,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: child,
  );
}

/// A row of Pay's From/To card.
class _MiniPayRow extends StatelessWidget {
  const _MiniPayRow({
    required this.tile,
    required this.label,
    required this.value,
    required this.trailing,
    this.detail,
    this.valueColor,
    this.isActive = false,
  });

  final Widget tile;
  final String label;
  final String value;
  final String? detail;
  final Color? valueColor;
  final bool isActive;
  final Widget trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    child: Row(
      children: [
        tile,
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TungaText.overline.copyWith(
                  fontSize: 10,
                  color: isActive
                      ? TungaColors.primary
                      : TungaColors.secondaryText,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TungaText.body.copyWith(
                  fontWeight: FontWeight.w600,
                  color: valueColor,
                ),
              ),
              if (detail != null) Text(detail!, style: TungaText.caption),
            ],
          ),
        ),
        trailing,
      ],
    ),
  );
}

/// One of Pay's suggested amounts, [chosen] of the way to chosen.
class _MiniChip extends StatelessWidget {
  const _MiniChip(this.amount, this.chosen);

  final int amount;
  final double chosen;

  @override
  Widget build(BuildContext context) => Container(
    height: TungaSpacing.tapTarget,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: TungaColors.raised.withValues(alpha: chosen),
      shape: StadiumBorder(
        side: BorderSide(
          color: Color.lerp(TungaColors.border, TungaColors.primary, chosen)!,
        ),
      ),
    ),
    child: Text(
      _grouped(amount),
      style: TungaText.chip.copyWith(
        color: Color.lerp(TungaColors.softText, TungaColors.text, chosen),
      ),
    ),
  );
}

/// The payment's screen: waiting for MTN's message, then [confirmed] of the
/// way to confirmed by it. [dots] turns the waiting dots, from 0 to 1.
class _MiniPaymentStatus extends StatelessWidget {
  const _MiniPaymentStatus({required this.confirmed, required this.dots});

  final double confirmed;
  final double dots;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final waiting = 1 - confirmed;
    final title = text.headlineSmall?.copyWith(fontWeight: FontWeight.w700);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: TungaSpacing.screen),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 64,
            child: Row(
              children: [
                Icon(Icons.arrow_back, color: TungaColors.text),
                const SizedBox(width: 20),
                Text(
                  'Payment',
                  style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: SizedBox(
              width: 120,
              height: 104,
              child: Stack(
                children: [
                  Align(
                    alignment: Alignment.topCenter,
                    child: Container(
                      width: 96,
                      height: 96,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: TungaColors.iconTint,
                        shape: BoxShape.circle,
                      ),
                      child: const ProviderLogo(provider: 'MTN MoMo', size: 56),
                    ),
                  ),
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Opacity(opacity: waiting, child: _MiniTyping(dots)),
                        Opacity(
                          opacity: confirmed,
                          child: Transform.scale(
                            scale: 0.6 + 0.4 * confirmed,
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: TungaColors.positive,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: TungaColors.background,
                                  width: 3,
                                ),
                              ),
                              child: Icon(
                                Icons.check,
                                size: 20,
                                color: TungaColors.onPrimary,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: TungaSpacing.screen),
          // The waiting words take more room than the title alone, so the
          // card moves up once they've gone.
          ClipRect(
            child: Align(
              alignment: Alignment.topCenter,
              heightFactor: 1 - 0.68 * confirmed,
              child: Stack(
                alignment: Alignment.topCenter,
                children: [
                  Opacity(
                    opacity: waiting,
                    child: Column(
                      children: [
                        Text(
                          'Waiting for MTN MoMo\'s message',
                          textAlign: TextAlign.center,
                          style: title,
                        ),
                        const SizedBox(height: TungaSpacing.base),
                        Text(
                          'Enter your PIN in the MTN MoMo prompt to complete the '
                          'payment.',
                          textAlign: TextAlign.center,
                          style: text.bodyMedium?.copyWith(
                            color: TungaColors.secondaryText,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Opacity(
                    opacity: confirmed,
                    child: Text(
                      'Payment confirmed',
                      textAlign: TextAlign.center,
                      style: title,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: TungaSpacing.screen),
          Card(
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              child: Column(
                children: [
                  DetailRow(
                    icon: Icons.payments_outlined,
                    label: 'Amount',
                    value: _rwf(_MovePicture._amount),
                  ),
                  Divider(color: TungaColors.border),
                  const DetailRow(
                    icon: Icons.person_outline,
                    label: 'Paid to',
                    value: _MovePicture._person,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}

/// The waiting screen's message bubble, its dots rising in turn through
/// [phase].
class _MiniTyping extends StatelessWidget {
  const _MiniTyping(this.phase);

  final double phase;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
    decoration: BoxDecoration(
      color: TungaColors.primary,
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(16),
        topRight: Radius.circular(16),
        bottomRight: Radius.circular(16),
        bottomLeft: Radius.circular(4),
      ),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < 3; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Builder(
            builder: (context) {
              final pulse = math.max(
                0.0,
                math.sin(((phase - i / 6) % 1) * 2 * math.pi),
              );
              return Transform.translate(
                offset: Offset(0, -2.5 * pulse),
                child: Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: TungaColors.onPrimary.withValues(
                      alpha: 0.45 + 0.55 * pulse,
                    ),
                    shape: BoxShape.circle,
                  ),
                ),
              );
            },
          ),
        ],
      ],
    ),
  );
}

/// Page three: Insights, To spend. What's recorded, less planned payments and
/// goals, essential budgets and a safety cushion, leaves what's safe to spend.
/// Each is counted once, as tunga works it out.
class _ControlPicture extends StatelessWidget {
  const _ControlPicture();

  static const _recorded = 750000;

  /// Planned payments and goals (rent 300,000, a loan repayment 150,000 and
  /// school fees 55,000), essential budgets, then the safety cushion.
  static const _planned = 505000;
  static const _essential = 120000;
  static const _cushion = 25000;
  static const _days = 20;

  @override
  Widget build(BuildContext context) {
    return _Story(
      length: 2400,
      builder: (context, clock) {
        // Down a little to the bar and what each part is, then each is
        // taken off.
        final scroll = clock.part(450, 400, Curves.easeInOutCubic);
        final planned = clock.part(900, 450);
        final essential = clock.part(1100, 400);
        final cushion = clock.part(1300, 350);
        final settled = clock.part(1650, 350);
        final aside =
            (_planned * planned + _essential * essential + _cushion * cushion)
                .round();
        final safe = _recorded - aside;
        // Safe to spend, essential budgets, the cushion, then planned and
        // goals, as on the screen; each grows in as it's taken off.
        final parts = [
          (safe, TungaColors.primary, 1.0),
          (_essential, TungaColors.text, essential),
          (_cushion, TungaColors.tertiaryText, cushion),
          (_planned, TungaColors.secondaryText, planned),
        ];
        return _In(
          clock.part(0, 500),
          child: _MiniScreen(
            scroll: 76 * scroll,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  height: 72,
                  child: _inset(
                    Row(
                      children: [
                        Expanded(
                          child: Text('Insights', style: TungaText.screenTitle),
                        ),
                        const _MiniRoundButton(
                          Icons.visibility_outlined,
                          size: TungaSpacing.tapTarget + 4,
                        ),
                      ],
                    ),
                  ),
                ),
                _inset(const _MiniTabs()),
                const SizedBox(height: 26),
                _inset(Text('SAFE TO SPEND', style: TungaText.overline)),
                _inset(_MiniHero(safe)),
                const SizedBox(height: TungaSpacing.base + 4),
                _inset(
                  Opacity(
                    opacity: settled,
                    child: Wrap(
                      spacing: TungaSpacing.base,
                      runSpacing: TungaSpacing.base,
                      children: [
                        _MiniPill(
                          '${_rwf((_recorded - _planned - _essential - _cushion) ~/ _days)} a day',
                          isFilled: true,
                        ),
                        const _MiniPill('until 31 Dec · $_days days'),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 24),
                _inset(
                  SizedBox(
                    height: 10,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (index, (minor, colour, shown))
                            in parts.indexed)
                          if (shown > 0) ...[
                            if (index > 0) const SizedBox(width: 3),
                            Expanded(
                              // Never so thin it disappears, as on the screen.
                              flex: (minor * shown * 1000 / _recorded)
                                  .round()
                                  .clamp(8, 1000),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: colour,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                          ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: TungaSpacing.base),
                _inset(
                  Text(
                    'of ${_rwf(_recorded)} recorded',
                    style: TungaText.bodySmall.copyWith(
                      color: TungaColors.secondaryText,
                    ),
                  ),
                ),
                const SizedBox(height: TungaSpacing.base + 4),
                for (final pair in [
                  [
                    ('Safe to spend', safe, TungaColors.primary, 1.0),
                    (
                      'Essential budgets',
                      _essential,
                      TungaColors.text,
                      essential,
                    ),
                  ],
                  [
                    (
                      'Safety cushion',
                      _cushion,
                      TungaColors.tertiaryText,
                      cushion,
                    ),
                    (
                      'Planned and goals',
                      _planned,
                      TungaColors.secondaryText,
                      planned,
                    ),
                  ],
                ])
                  _inset(
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (index, (label, minor, colour, shown))
                            in pair.indexed) ...[
                          if (index > 0)
                            const SizedBox(width: TungaSpacing.base),
                          Expanded(
                            child: _In(
                              shown,
                              from: const Offset(0, 8),
                              child: _MiniLegend(
                                label: label,
                                amount: _rwf(minor),
                                colour: colour,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Insights' tabs, To spend chosen.
class _MiniTabs extends StatelessWidget {
  const _MiniTabs();

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: TungaColors.raised,
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.all(3),
      child: Row(
        children: [
          for (final tab in const ['Month', 'Trends', 'Progress', 'To spend'])
            Expanded(
              child: Container(
                height: TungaSpacing.tapTarget - 6,
                alignment: Alignment.center,
                decoration: ShapeDecoration(
                  color: tab == 'To spend' ? TungaColors.card : null,
                  shape: const StadiumBorder(),
                  shadows: tab == 'To spend'
                      ? const [
                          BoxShadow(
                            color: Color(0x14000000),
                            blurRadius: 2,
                            offset: Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  tab,
                  maxLines: 1,
                  style: TungaText.body.copyWith(
                    fontWeight: FontWeight.w600,
                    color: tab == 'To spend'
                        ? TungaColors.text
                        : TungaColors.secondaryText,
                  ),
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

/// A pill under the figure, as on To spend.
class _MiniPill extends StatelessWidget {
  const _MiniPill(this.text, {this.isFilled = false});

  final String text;
  final bool isFilled;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    decoration: ShapeDecoration(
      color: isFilled ? TungaColors.iconTint : null,
      shape: StadiumBorder(
        side: isFilled
            ? BorderSide.none
            : BorderSide(color: TungaColors.border),
      ),
    ),
    child: Text(
      text,
      style: TungaText.body.copyWith(
        color: isFilled ? TungaColors.primary : TungaColors.secondaryText,
        fontWeight: isFilled ? FontWeight.w700 : FontWeight.w500,
      ),
    ),
  );
}

/// One part of To spend's bar, named, with its amount.
class _MiniLegend extends StatelessWidget {
  const _MiniLegend({
    required this.label,
    required this.amount,
    required this.colour,
  });

  final String label;
  final String amount;
  final Color colour;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(
              color: colour,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
        const SizedBox(width: TungaSpacing.base + 2),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TungaText.bodySmall.copyWith(
                  color: TungaColors.secondaryText,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                amount,
                style: TungaText.body.copyWith(fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ],
    ),
  );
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
            picture: const _AutomaticPicture(),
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
            picture: const _ManualPicture(),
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

  /// How many texts there are, once they've been read.
  int? _texts;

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
        : await history.findAccounts(
            onTexts: (count) {
              if (mounted) setState(() => _texts = count);
            },
          );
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
      final texts = _texts;
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: TungaSpacing.gutter,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _SearchPicture(hasRead: texts != null),
                  const SizedBox(height: 28),
                  _ReadyStep(
                    label: texts == null
                        ? 'Looking for your accounts'
                        : 'Looking through ${_grouped(texts)} '
                              '${texts == 1 ? 'text' : 'texts'}',
                    isActive: true,
                  ),
                ],
              ),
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
                child: FittedBox(fit: BoxFit.scaleDown, child: _LockPicture()),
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
    required this.picture,
    required this.title,
    required this.description,
    required this.onTap,
    this.isRecommended = false,
  });

  final Widget picture;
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
              picture,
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
        shape: BoxShape.circle,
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
                      shape: BoxShape.circle,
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

// Setup pictures. Each plays once, after its card or step has come in, and
// shows its end with less motion asked for.

/// The frame of a choice's picture.
class _ChoiceFrame extends StatelessWidget {
  const _ChoiceFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    width: 72,
    height: 56,
    decoration: BoxDecoration(
      color: TungaColors.raised,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: TungaColors.border),
    ),
    child: child,
  );
}

/// "Find accounts automatically": a payment text passes along to an account,
/// which is ticked as found.
class _AutomaticPicture extends StatelessWidget {
  const _AutomaticPicture();

  @override
  Widget build(BuildContext context) => _Story(
    length: 1500,
    builder: (context, clock) {
      // After the card has landed.
      final dots = [for (var i = 0; i < 3; i++) clock.part(600 + i * 110, 200)];
      final account = clock.part(920, 360, Curves.easeOutBack);
      final tick = clock.part(1180, 300, Curves.easeOutBack);
      return _ChoiceFrame(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.sms_outlined, size: 20, color: TungaColors.softText),
            const SizedBox(width: 3),
            for (final dot in dots)
              Container(
                width: 3,
                height: 3,
                margin: const EdgeInsets.symmetric(horizontal: 1.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color.lerp(
                    TungaColors.border,
                    TungaColors.primary,
                    dot,
                  ),
                ),
              ),
            const SizedBox(width: 3),
            SizedBox.square(
              dimension: 26,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Transform.scale(
                    scale: 0.7 + 0.3 * account,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Color.lerp(
                          TungaColors.card,
                          TungaColors.iconTint,
                          account.clamp(0, 1),
                        ),
                        border: Border.all(color: TungaColors.border),
                      ),
                      child: Icon(
                        Icons.account_balance_wallet_outlined,
                        size: 14,
                        color: TungaColors.primary,
                      ),
                    ),
                  ),
                  Positioned(
                    right: -4,
                    bottom: -3,
                    child: Transform.scale(
                      scale: tick,
                      child: Icon(
                        Icons.check_circle,
                        size: 13,
                        color: TungaColors.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

/// "Add accounts yourself": an account's name and balance are typed in.
class _ManualPicture extends StatelessWidget {
  const _ManualPicture();

  @override
  Widget build(BuildContext context) => _Story(
    length: 1500,
    builder: (context, clock) {
      final name = clock.part(700, 380, Curves.easeOut);
      final balance = clock.part(1050, 380, Curves.easeOut);
      Widget field(double typed, double width) => Container(
        width: 46,
        height: 13,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(
          color: TungaColors.card,
          borderRadius: BorderRadius.circular(4),
          border: Border.all(color: TungaColors.border),
        ),
        child: Container(
          width: width * typed,
          height: 3,
          decoration: BoxDecoration(
            color: TungaColors.softText,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
      );
      return _ChoiceFrame(
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                field(name, 30),
                const SizedBox(height: 5),
                field(balance, 20),
              ],
            ),
            const SizedBox(width: 5),
            Icon(Icons.edit_outlined, size: 14, color: TungaColors.primary),
          ],
        ),
      );
    },
  );
}

/// The texts, waiting to be read, then, once they have been, passing into
/// an account. It moves only when the reading is really done.
class _SearchPicture extends StatelessWidget {
  const _SearchPicture({required this.hasRead});

  final bool hasRead;

  @override
  Widget build(BuildContext context) {
    final still = _isStill(context);
    Widget bubble(double width) => Container(
      width: width,
      height: 16,
      margin: const EdgeInsets.symmetric(vertical: 3),
      decoration: BoxDecoration(
        color: TungaColors.card,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: TungaColors.border),
      ),
    );
    return ExcludeSemantics(
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: hasRead ? 1 : 0),
        duration: still ? Duration.zero : const Duration(milliseconds: 700),
        curve: Curves.easeInOutCubic,
        builder: (context, t, _) => SizedBox(
          width: 200,
          height: 96,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Opacity(
                opacity: 1 - 0.6 * t,
                child: Transform.translate(
                  offset: Offset(18 * t, 0),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [bubble(64), bubble(48), bubble(56)],
                  ),
                ),
              ),
              const SizedBox(width: 22),
              Transform.scale(
                scale: 0.9 + 0.1 * t,
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Color.lerp(
                      TungaColors.raised,
                      TungaColors.iconTint,
                      t,
                    ),
                    border: Border.all(
                      color: Color.lerp(
                        TungaColors.border,
                        TungaColors.primary,
                        t,
                      )!,
                    ),
                  ),
                  child: Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 28,
                    color: TungaColors.primary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// An account card, then a lock coming down on it, and its balance hidden.
class _LockPicture extends StatelessWidget {
  const _LockPicture();

  @override
  Widget build(BuildContext context) => _Story(
    length: 1700,
    // A picture: its sample text keeps its size, and the picture shrinks to
    // fit instead.
    builder: (context, clock) =>
        MediaQuery.withNoTextScaling(child: _lockFrame(clock)),
  );

  Widget _lockFrame(_Clock clock) {
    {
      // The step brings the card in; the lock comes once it's there.
      final lock = clock.part(600, 450, Curves.easeOutBack);
      final hidden = clock.part(900, 300);
      final ring = clock.part(1050, 600, Curves.easeOut);
      return SizedBox(
        width: 240,
        height: 170,
        child: Stack(
          alignment: Alignment.center,
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 220,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: TungaColors.card,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: TungaColors.border),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: TungaColors.iconTint,
                      border: Border.all(color: TungaColors.border),
                    ),
                    child: Icon(
                      Icons.account_balance_wallet_outlined,
                      size: 20,
                      color: TungaColors.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'MoMo',
                          style: TungaText.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Stack(
                          children: [
                            Opacity(
                              opacity: 1 - hidden,
                              child: Text(
                                _rwf(503900),
                                style: TungaText.bodySmall,
                              ),
                            ),
                            Opacity(
                              opacity: hidden,
                              child: Text(
                                'RWF ••••••',
                                style: TungaText.bodySmall,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              right: 0,
              top: 8,
              child: Opacity(
                opacity: lock.clamp(0, 1),
                child: Transform.translate(
                  offset: Offset(0, -28 * (1 - lock)),
                  child: Stack(
                    alignment: Alignment.center,
                    clipBehavior: Clip.none,
                    children: [
                      // One ripple as it lands.
                      if (ring > 0 && ring < 1)
                        Container(
                          width: 52 + 40 * ring,
                          height: 52 + 40 * ring,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: TungaColors.primary.withValues(
                                alpha: 0.4 * (1 - ring),
                              ),
                              width: 2,
                            ),
                          ),
                        ),
                      Container(
                        width: 52,
                        height: 52,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: TungaColors.primary,
                          border: Border.all(
                            color: TungaColors.background,
                            width: 3,
                          ),
                        ),
                        child: Icon(
                          Icons.lock_outline,
                          size: 24,
                          color: TungaColors.onPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
  }
}
