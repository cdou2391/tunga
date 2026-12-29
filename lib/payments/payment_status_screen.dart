import 'dart:async';

import 'package:flutter/material.dart';

import '../widgets/haptics.dart';
import '../beneficiaries/beneficiary_form_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../theme/tunga_theme.dart';
import '../widgets/detail_rows.dart';
import 'payment_orchestrator.dart';
import 'payment_rail.dart';
import 'payment_status.dart';
import 'provider_messages.dart';

/// Where a payment stands after dialling. Opening USSD doesn't mean the money
/// moved, so this asks the person what happened.
class PaymentStatusScreen extends StatefulWidget {
  const PaymentStatusScreen({
    super.key,
    required this.payments,
    required this.intentId,
    this.ledger,
    this.messages = const AndroidProviderMessages(),
    this.messageWait = const Duration(seconds: 90),
    this.haptics = const Haptics(),
  });

  /// Vibrates the moment the provider's text settles this payment, one way for
  /// done and another for failed, and as it's sent again.
  final Haptics haptics;

  final PaymentOrchestrator payments;
  final String intentId;

  /// Where someone paid by number can be saved as a beneficiary.
  final Ledger? ledger;
  final ProviderMessages messages;

  /// How long to wait for the provider's message before offering to send it
  /// again or answer instead, from when it was sent, wherever the person goes
  /// meanwhile. A message that comes later still counts.
  final Duration messageWait;

  @override
  State<PaymentStatusScreen> createState() => _PaymentStatusScreenState();
}

class _PaymentStatusScreenState extends State<PaymentStatusScreen>
    with WidgetsBindingObserver {
  late PaymentIntent _intent = widget.payments.get(widget.intentId);

  /// How this payment's way of paying is described.
  late final RailWords _words = widget.payments.wordsFor(widget.intentId);
  bool _busy = false;
  bool _readsMessages = false;

  /// Whether it knows yet if it can read texts. Until then nothing animates,
  /// so the first change, to waiting, is instant.
  bool _isReady = false;
  bool _stoppedWaiting = false;

  /// Whether the wait ran out with no message, so the person is offered to
  /// send it again or answer themselves. It keeps waiting meanwhile.
  bool _waitedLong = false;

  /// Whether the person saved who they paid from this screen.
  bool _saved = false;
  Timer? _waitTimer;
  int _secondsLeft = 0;

  /// Whether a message is expected to settle this payment by itself.
  bool get _isWaitingForMessage =>
      _readsMessages &&
      !_stoppedWaiting &&
      (_intent.status == PaymentStatus.submitted ||
          _intent.status == PaymentStatus.awaitingConfirmation) &&
      widget.payments.canSettleByMessage(_intent.id);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.payments.settledByMessage.addListener(_reload);
    _startWaiting();
  }

  /// tunga reads texts through SMS access, notification access, or both.
  Future<void> _startWaiting() async {
    var isEnabled = false;
    try {
      isEnabled = await widget.messages.isEnabled();
    } on Exception {
      // Then SMS access below.
    }
    if (!isEnabled && widget.messages is SmsInbox) {
      try {
        isEnabled = await (widget.messages as SmsInbox).hasSmsAccess();
      } on Exception {
        // Then it just asks.
      }
    }
    if (!mounted) return;
    setState(() => _readsMessages = isEnabled);
    // A frame later, so the change to waiting itself doesn't animate.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _isReady = true);
    });
    _restartWaitTimer();
  }

  void _restartWaitTimer() {
    _waitTimer?.cancel();
    if (!_readsMessages || _stoppedWaiting) return;
    final left = widget.messageWait - widget.payments.sinceSent(_intent.id);
    if (left.inSeconds < 1) {
      setState(() {
        _secondsLeft = 0;
        _waitedLong = true;
      });
      return;
    }
    _secondsLeft = left.inSeconds;
    _waitTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isWaitingForMessage) {
        timer.cancel();
      } else if (_secondsLeft <= 1) {
        timer.cancel();
        setState(() {
          _secondsLeft = 0;
          _waitedLong = true;
        });
      } else {
        setState(() => _secondsLeft--);
      }
    });
  }

  void _stopWaiting() {
    _waitTimer?.cancel();
    if (mounted) setState(() => _stoppedWaiting = true);
  }

  @override
  void dispose() {
    _waitTimer?.cancel();
    widget.payments.settledByMessage.removeListener(_reload);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// A text was applied. If it was this payment's, the phone vibrates as it
  /// shows.
  void _reload() {
    final was = _intent.status;
    setState(() => _intent = widget.payments.get(widget.intentId));
    final isWaiting =
        was == PaymentStatus.submitted ||
        was == PaymentStatus.awaitingConfirmation;
    if (!isWaiting) return;
    // Two pulses for done, one long buzz for failed, so it's felt which.
    if (_intent.status == PaymentStatus.confirmedByMessage) {
      widget.haptics.messageIdentified();
    } else if (_intent.status == PaymentStatus.failed) {
      widget.haptics.paymentFailed();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      setState(
        () => _intent = widget.payments.returnedFromRail(widget.intentId),
      );
    }
  }

  void _report(PaymentIntent Function(String id) report) {
    try {
      setState(() => _intent = report(widget.intentId));
    } on PaymentException catch (error) {
      _showError(error.message);
    }
  }

  void _showError(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  /// Corrects an earlier answer. It changes the balance, so it asks first.
  Future<void> _correctToCompleted() async {
    final intent = _intent;
    final total = formatMoney(
      intent.amountMinor + (intent.knownFeeMinor ?? 0),
      intent.currency,
    );
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Record it as paid?'),
        content: Text('$total will come off your balance.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Go back'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Record it'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      _report(widget.payments.reportCompleted);
    }
  }

  Future<void> _retry({required bool mayHaveGone}) async {
    if (_busy) return;
    if (mayHaveGone) {
      final checked = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(_words.againTitle),
          content: const Text(
            'If the last attempt went through, you\'ll pay twice.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Go back'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(_words.againConfirm),
            ),
          ],
        ),
      );
      if (checked != true || !mounted) return;
    }
    setState(() => _busy = true);
    widget.haptics.paymentStarted();
    try {
      // Android may not have said the person came back from the prompt.
      widget.payments.returnedFromRail(widget.intentId);
      final intent = await widget.payments.retry(
        widget.intentId,
        personChecked: mayHaveGone,
      );
      if (mounted) {
        setState(() {
          _intent = intent;
          _stoppedWaiting = false;
          _waitedLong = false;
        });
        _restartWaitTimer();
      }
    } on PaymentException catch (error) {
      if (mounted) _showError(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final intent = _intent;
    final isWaiting = _isWaitingForMessage;
    final state = _StatusText.of(intent.status, _words);
    final isDone = switch (intent.status) {
      PaymentStatus.userReportedCompleted ||
      PaymentStatus.confirmedByMessage ||
      PaymentStatus.completed => true,
      _ => false,
    };
    final buttons = isWaiting
        ? (_waitedLong ? _waitingActions() : const <Widget>[])
        : _actions(intent);
    // The picture changes first; the words and buttons rise in just after.
    final calm = MediaQuery.disableAnimationsOf(context) || !_isReady;
    Widget switcher(Widget child) => AnimatedSwitcher(
      duration: calm ? Duration.zero : const Duration(milliseconds: 450),
      reverseDuration: calm ? Duration.zero : const Duration(milliseconds: 150),
      switchInCurve: const Interval(0.15, 1, curve: Curves.easeOutCubic),
      // What leaves is gone in 75ms, about as what comes starts showing.
      switchOutCurve: const Interval(0.5, 1),
      layoutBuilder: (current, previous) => Stack(
        alignment: Alignment.topCenter,
        children: [...previous, ?current],
      ),
      transitionBuilder: _rise,
      child: child,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Payment',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: switcher(
          buttons.isEmpty
              ? const SizedBox(
                  key: ValueKey('no-buttons'),
                  width: double.infinity,
                )
              : Padding(
                  key: ValueKey(
                    isWaiting ? 'waited-long' : 'buttons-${intent.status.name}',
                  ),
                  padding: const EdgeInsets.fromLTRB(
                    TungaSpacing.screen,
                    TungaSpacing.base,
                    TungaSpacing.screen,
                    TungaSpacing.base,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: buttons,
                  ),
                ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.all(TungaSpacing.screen),
          children: [
            AnimatedSwitcher(
              duration: calm
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeOutCubic,
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: Tween(begin: 0.95, end: 1.0).animate(animation),
                child: FadeTransition(opacity: animation, child: child),
              ),
              // One scene for both, so the phones move rather than swap.
              child: isWaiting || isDone
                  ? _TransferScene(
                      key: const ValueKey('transfer-scene'),
                      provider: intent.provider,
                      recipient: intent.recipientName,
                      isBank:
                          intent.destinationKind == DestinationKind.bankAccount,
                      isDone: isDone,
                    )
                  : Icon(
                      state.icon,
                      key: ValueKey(state.icon),
                      size: 48,
                      color: TungaColors.primary,
                    ),
            ),
            const SizedBox(height: TungaSpacing.screen),
            switcher(
              isWaiting
                  ? _waitingContent(intent, text)
                  : isDone
                  ? _doneContent(intent, state, text)
                  : _statusContent(intent, state, text),
            ),
          ],
        ),
      ),
    );
  }

  /// Fades in as it rises a little, and fades out where it is.
  static Widget _rise(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) => Transform.translate(
            offset: Offset(
              0,
              animation.status == AnimationStatus.reverse
                  ? 0
                  : 16 * (1 - animation.value),
            ),
            child: child,
          ),
        ),
      );

  Widget _title(String title, TextTheme text, {bool large = true}) => Text(
    title,
    textAlign: TextAlign.center,
    style: (large ? text.headlineSmall : text.titleLarge)?.copyWith(
      fontWeight: FontWeight.w700,
    ),
  );

  Widget _subtitle(String body, TextTheme text) => Text(
    body,
    textAlign: TextAlign.center,
    style: text.bodyMedium?.copyWith(color: TungaColors.secondaryText),
  );

  Widget _waitingContent(PaymentIntent intent, TextTheme text) => Column(
    key: const ValueKey('waiting-content'),
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _title('Waiting for confirmation', text),
      const SizedBox(height: TungaSpacing.base),
      _subtitle(RailWords.fill(_words.finish, intent.provider), text),
      const SizedBox(height: TungaSpacing.screen),
      Center(
        child: _ExpiryPill(secondsLeft: _secondsLeft, isLate: _waitedLong),
      ),
      const SizedBox(height: TungaSpacing.screen),
      _details(intent, withAmount: true),
      const SizedBox(height: TungaSpacing.screen),
      _NoMessageHint(body: RailWords.fill(_words.noMessage, intent.provider)),
    ],
  );

  Widget _doneContent(PaymentIntent intent, _StatusText state, TextTheme text) {
    final amount = formatMoney(intent.amountMinor, intent.currency);
    final to =
        intent.recipientName ??
        displayPaymentDestination(
          intent.destinationKind,
          intent.destinationIdentifier,
        );
    final canSave = _canSave(intent) || _saved;
    return Column(
      key: const ValueKey('done-content'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(state.title, text),
        const SizedBox(height: TungaSpacing.base),
        _subtitle('You\'ve sent $amount to $to.', text),
        const SizedBox(height: TungaSpacing.screen),
        _SentCard(amount: amount),
        const SizedBox(height: TungaSpacing.screen),
        _details(intent, withAmount: false),
        if (canSave) ...[
          const SizedBox(height: TungaSpacing.screen),
          _SaveRow(
            name:
                intent.recipientName?.trim().split(RegExp(r'\s+')).first ??
                switch (intent.destinationKind) {
                  DestinationKind.merchantCode => 'this merchant',
                  DestinationKind.bankAccount => 'this account',
                  _ => 'this number',
                },
            isSaved: _saved,
            onSave: () => _save(intent),
          ),
        ],
      ],
    );
  }

  Widget _statusContent(
    PaymentIntent intent,
    _StatusText state,
    TextTheme text,
  ) {
    final body = intent.status == PaymentStatus.failed
        ? widget.payments.whyNotStarted(intent.id) ??
              state.body?.call(intent.provider)
        : state.body?.call(intent.provider);
    return Column(
      key: ValueKey('status-${intent.status.name}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _title(state.title, text, large: false),
        if (body != null) ...[
          const SizedBox(height: TungaSpacing.base),
          _subtitle(body, text),
        ],
        const SizedBox(height: TungaSpacing.screen),
        _details(intent, withAmount: true),
      ],
    );
  }

  Widget _details(PaymentIntent intent, {required bool withAmount}) {
    final kind = intent.destinationKind;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(TungaSpacing.screen),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: _withDividers([
            if (withAmount)
              DetailRow(
                icon: Icons.payments_outlined,
                label: 'Amount',
                value: formatMoney(intent.amountMinor, intent.currency),
              ),
            if (intent.knownFeeMinor != null)
              DetailRow(
                icon: Icons.receipt_long_outlined,
                label: 'Fee',
                value: formatMoney(intent.knownFeeMinor!, intent.currency),
              ),
            if (intent.recipientName != null)
              DetailRow(
                icon: Icons.person_outline,
                label: 'Paid to',
                value: intent.recipientName!,
              ),
            DetailRow(
              icon: switch (kind) {
                DestinationKind.phone => Icons.phone_outlined,
                DestinationKind.bankAccount => Icons.account_balance_outlined,
                DestinationKind.merchantCode => Icons.storefront_outlined,
                DestinationKind.airtime => Icons.phone_android_outlined,
                DestinationKind.tax => Icons.receipt_long_outlined,
              },
              label: switch (kind) {
                DestinationKind.phone => 'Destination number',
                DestinationKind.bankAccount => 'Account number',
                DestinationKind.merchantCode => 'Merchant code',
                DestinationKind.airtime => 'For',
                DestinationKind.tax => 'RRA Doc ID',
              },
              value: displayPaymentDestination(
                kind,
                intent.destinationIdentifier,
              ),
            ),
            DetailRow(
              icon: Icons.confirmation_number_outlined,
              label: 'tunga reference',
              value: intent.reference,
            ),
          ]),
        ),
      ),
    );
  }

  /// Once the wait runs out with no message.
  List<Widget> _waitingActions() => [
    FilledButton.icon(
      onPressed: _busy ? null : () => _retry(mayHaveGone: true),
      style: FilledButton.styleFrom(
        backgroundColor: TungaColors.primary,
        foregroundColor: TungaColors.onPrimary,
      ),
      icon: const Icon(Icons.refresh),
      label: Text(_words.resend),
    ),
    const SizedBox(height: TungaSpacing.base),
    OutlinedButton(onPressed: _stopWaiting, child: const Text('Answer myself')),
  ];

  /// Whether this went to a number, merchant code or bank account that isn't
  /// saved for anyone yet.
  bool _canSave(PaymentIntent intent) {
    final ledger = widget.ledger;
    return ledger != null &&
        intent.beneficiaryId == null &&
        intent.destinationAccountId == null &&
        const {
          DestinationKind.phone,
          DestinationKind.merchantCode,
          DestinationKind.bankAccount,
        }.contains(intent.destinationKind) &&
        !ledger.beneficiaries.isSaved(intent.destinationIdentifier);
  }

  Future<void> _save(PaymentIntent intent) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BeneficiaryFormScreen.paid(
          ledger: widget.ledger!,
          kind: intent.destinationKind,
          identifier: intent.destinationIdentifier,
          name: intent.recipientName,
        ),
      ),
    );
    // Once saved, the switch stays on.
    if (mounted) setState(() => _saved = saved == true || _saved);
  }

  List<Widget> _actions(PaymentIntent intent) {
    const gap = SizedBox(height: TungaSpacing.base);
    Widget done() => OutlinedButton(
      onPressed: () => Navigator.of(context).pop(),
      child: const Text('Done'),
    );
    Widget didGo() => OutlinedButton(
      onPressed: _correctToCompleted,
      child: const Text('It did go through'),
    );
    switch (intent.status) {
      case PaymentStatus.submitted:
      case PaymentStatus.awaitingConfirmation:
        return [
          FilledButton(
            onPressed: () => _report(widget.payments.reportCompleted),
            child: const Text('Yes, it went through'),
          ),
          gap,
          OutlinedButton(
            onPressed: () => _report(widget.payments.reportFailed),
            child: const Text('No, it failed'),
          ),
          gap,
          OutlinedButton(
            onPressed: () => _report(widget.payments.reportCancelled),
            child: const Text('I cancelled it'),
          ),
        ];
      case PaymentStatus.failed:
        final mayHaveGone = !widget.payments.lastAttemptCertainlyFailed(
          intent.id,
        );
        return [
          FilledButton(
            onPressed: _busy ? null : () => _retry(mayHaveGone: mayHaveGone),
            child: Text(_words.again),
          ),
          gap,
          if (mayHaveGone) ...[didGo(), gap],
          done(),
        ];
      case PaymentStatus.cancelled:
        return [didGo(), gap, done()];
      case PaymentStatus.userReportedCompleted:
      case PaymentStatus.confirmedByMessage:
      case PaymentStatus.completed:
        return [
          FilledButton.icon(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.check),
            label: const Text('Done'),
          ),
        ];
      case PaymentStatus.initiationRequested:
      case PaymentStatus.expired:
      case PaymentStatus.reversed:
        return [done()];
    }
  }
}

List<Widget> _withDividers(List<Widget> rows) => [
  for (final (index, row) in rows.indexed) ...[
    if (index > 0) const Divider(),
    row,
  ],
];

/// Two phones, the person's on the left with the provider's name and the
/// recipient's on the right, joined by a dotted arch. While waiting, a
/// banknote travels the arch on a loop. Once done, the arch fades, the
/// recipient's phone stands up and grows, the banknote drops into it and a
/// check pops at its corner. With animations off, the note sits mid-arch and
/// the end shows at once.
class _TransferScene extends StatefulWidget {
  const _TransferScene({
    super.key,
    required this.provider,
    required this.recipient,
    required this.isDone,
    this.isBank = false,
  });

  final String provider;
  final String? recipient;
  final bool isDone;

  /// Whether it goes to a bank account, drawn as a bank rather than a phone.
  final bool isBank;

  @override
  State<_TransferScene> createState() => _TransferSceneState();
}

class _TransferSceneState extends State<_TransferScene>
    with TickerProviderStateMixin {
  // One trip along the arch.
  late final _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2600),
  );
  late final _land = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );
  bool _calm = false;

  static const _from = Offset(76, 62);
  static const _bend = Offset(171, -18);
  static const _to = Offset(266, 62);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _calm = MediaQuery.disableAnimationsOf(context);
    _sync();
  }

  @override
  void didUpdateWidget(_TransferScene old) {
    super.didUpdateWidget(old);
    if (old.isDone != widget.isDone) _sync();
  }

  void _sync() {
    if (widget.isDone) {
      _loop.stop();
      _calm ? _land.value = 1 : _land.forward();
    } else {
      _land.value = 0;
      if (_calm) {
        _loop
          ..stop()
          ..value = 0.5;
      } else if (!_loop.isAnimating) {
        _loop.repeat();
      }
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    _land.dispose();
    super.dispose();
  }

  static double _part(
    double value,
    double begin,
    double end, [
    Curve curve = Curves.easeOutCubic,
  ]) => curve.transform(((value - begin) / (end - begin)).clamp(0.0, 1.0));

  static Offset _onArc(double t) =>
      _from * ((1 - t) * (1 - t)) + _bend * (2 * (1 - t) * t) + _to * (t * t);

  /// The recipient's phone, or their bank: it stands up and grows once done,
  /// and the banknote lands in it with a check at its corner.
  Widget _destination(double land, double grow, double drop) {
    final arrived = [
      if (land > 0) ...[
        Positioned(
          top: widget.isBank ? 44 : 28,
          child: Opacity(
            opacity: _part(land, 0.28, 0.5),
            child: Transform.translate(
              offset: Offset(0, -14 * (1 - drop)),
              child: Transform.scale(
                scale: 0.6 + 0.4 * drop,
                child: const _Banknote(),
              ),
            ),
          ),
        ),
        Positioned(
          top: widget.isBank ? -6 : -13,
          right: widget.isBank ? -6 : -13,
          child: SizedBox.square(
            key: const ValueKey('done-badge'),
            dimension: 22,
            child: CustomPaint(
              painter: _CheckPainter(
                fill: TungaColors.primaryFill,
                ink: TungaColors.onPrimaryFill,
                settle: _part(land, 0.6, 0.85),
                draw: _part(land, 0.7, 0.95),
                ripple: _part(land, 0.75, 1),
              ),
            ),
          ),
        ),
      ],
    ];
    if (widget.isBank) {
      // A building doesn't lean: it only grows.
      return Positioned(
        left: 224,
        top: 80,
        child: Transform.translate(
          offset: Offset(-10 * grow, 0),
          child: Transform.scale(
            scale: 1 + 0.3 * grow,
            alignment: Alignment.bottomCenter,
            child: _Bank(
              key: const ValueKey('destination-bank'),
              children: arrived,
            ),
          ),
        ),
      );
    }
    return Positioned(
      left: 234,
      top: 72,
      child: Transform.translate(
        offset: Offset(-12 * grow, 0),
        child: Transform.rotate(
          angle: 0.14 * (1 - grow),
          alignment: Alignment.bottomCenter,
          child: Transform.scale(
            scale: 1 + 0.38 * grow,
            alignment: Alignment.bottomCenter,
            child: _Phone(
              children: [
                Positioned(
                  top: 20,
                  child: Opacity(
                    opacity: 1 - _part(land, 0, 0.25),
                    child: _Recipient(name: widget.recipient),
                  ),
                ),
                ...arrived,
              ],
            ),
          ),
        ),
      ),
    );
  }

  String get _short => widget.provider == 'Bank of Kigali'
      ? 'BK'
      : widget.provider.split(' ').last;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: 342,
        height: 196,
        child: AnimatedBuilder(
          animation: Listenable.merge([_loop, _land]),
          builder: (context, _) {
            final land = _land.value;
            final t = _loop.value;
            final grow = _part(land, 0, 0.6);
            final trip = Curves.easeInOutCubic.transform(t);
            final seen = t < 0.12
                ? t / 0.12
                : t > 0.82
                ? (1 - t) / 0.18
                : 1.0;
            final at = _onArc(trip);
            final drop = _part(land, 0.28, 0.83, Curves.easeOutBack);
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: 36,
                  bottom: 0,
                  child: Container(
                    width: 270,
                    height: 112,
                    decoration: BoxDecoration(
                      color: TungaColors.primary.withValues(alpha: 0.12),
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(135),
                      ),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Opacity(
                    opacity: 1 - _part(land, 0, 0.3),
                    child: CustomPaint(
                      painter: _DottedArcPainter(
                        from: _from,
                        bend: _bend,
                        to: _to,
                        color: TungaColors.primary.withValues(alpha: 0.6),
                        // The dots drift towards the recipient.
                        shift: (t * 2.6 / 1.2 * 20) % 10,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: 44,
                  top: 72,
                  child: Opacity(
                    opacity: 1 - 0.6 * grow,
                    child: Transform.rotate(
                      angle: -0.14,
                      alignment: Alignment.bottomCenter,
                      child: Transform.scale(
                        scale: 1 - 0.1 * grow,
                        alignment: Alignment.bottomCenter,
                        child: _Phone(
                          children: [
                            Positioned(
                              top: 34,
                              child: Container(
                                constraints: const BoxConstraints(maxWidth: 52),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(
                                    _short,
                                    maxLines: 1,
                                    textScaler: TextScaler.noScaling,
                                    style: const TextStyle(
                                      color: Color(0xFF14241D),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                    ),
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
                _destination(land, grow, drop),
                if (land == 0)
                  Positioned(
                    left: at.dx - 20,
                    top: at.dy - 12,
                    child: Opacity(
                      opacity: seen,
                      child: Transform.scale(
                        scale: 0.7 + 0.3 * seen,
                        child: const _Banknote(key: ValueKey('cash-in-flight')),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// A phone's outline with its speaker, holding [children] over its screen.
class _Phone extends StatelessWidget {
  const _Phone({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    width: 64,
    height: 112,
    decoration: BoxDecoration(
      color: TungaColors.background,
      border: Border.all(color: TungaColors.primary, width: 3),
      borderRadius: BorderRadius.circular(13),
    ),
    child: Stack(
      alignment: Alignment.topCenter,
      clipBehavior: Clip.none,
      children: [
        Positioned(
          top: 6,
          child: Container(
            width: 22,
            height: 3,
            decoration: BoxDecoration(
              color: TungaColors.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        ...children,
      ],
    ),
  );
}

/// A bank: a roof, four columns and steps, outlined like the phones, holding
/// [children] over its front.
class _Bank extends StatelessWidget {
  const _Bank({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 84,
    height: 104,
    child: CustomPaint(
      painter: _BankPainter(
        line: TungaColors.primary,
        fill: TungaColors.background,
      ),
      child: Stack(
        alignment: Alignment.topCenter,
        clipBehavior: Clip.none,
        children: children,
      ),
    ),
  );
}

class _BankPainter extends CustomPainter {
  const _BankPainter({required this.line, required this.fill});

  final Color line;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = line
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final solid = Paint()..color = fill;
    void shape(Path path) => canvas
      ..drawPath(path, solid)
      ..drawPath(path, stroke);
    RRect box(double l, double t, double r, double b) =>
        RRect.fromLTRBR(l, t, r, b, const Radius.circular(2));
    shape(
      Path()
        ..moveTo(4, 30)
        ..lineTo(42, 6)
        ..lineTo(80, 30)
        ..close(),
    );
    canvas.drawCircle(const Offset(42, 21), 3, stroke);
    shape(Path()..addRRect(box(8, 30, 76, 38)));
    for (final x in [18.0, 34.0, 50.0, 66.0]) {
      shape(Path()..addRRect(box(x - 3, 42, x + 3, 86)));
    }
    shape(Path()..addRRect(box(8, 90, 76, 96)));
    shape(Path()..addRRect(box(3, 96, 81, 102)));
  }

  @override
  bool shouldRepaint(_BankPainter old) => old.line != line || old.fill != fill;
}

/// The recipient on their phone: their initial over two lines of text.
class _Recipient extends StatelessWidget {
  const _Recipient({required this.name});

  final String? name;

  @override
  Widget build(BuildContext context) {
    final trimmed = name?.trim() ?? '';
    Widget line(double width) => Container(
      width: width,
      height: 4,
      decoration: BoxDecoration(
        color: TungaColors.border,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    return Column(
      children: [
        Container(
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: TungaColors.primary.withValues(alpha: 0.15),
            shape: BoxShape.circle,
          ),
          child: trimmed.isEmpty
              ? Icon(Icons.person, size: 15, color: TungaColors.primary)
              : Text(
                  trimmed.characters.first.toUpperCase(),
                  textScaler: TextScaler.noScaling,
                  style: TextStyle(
                    color: TungaColors.primary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
        ),
        const SizedBox(height: 6),
        line(30),
        const SizedBox(height: 6),
        line(20),
      ],
    );
  }
}

/// A small banknote: the accent fill, a darker edge and a ring in the middle.
class _Banknote extends StatelessWidget {
  const _Banknote({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 24,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: TungaColors.primaryFill,
      borderRadius: BorderRadius.circular(5),
      border: Border.all(
        color: Color.lerp(
          TungaColors.primaryFill,
          TungaColors.onPrimaryFill,
          0.35,
        )!,
        width: 2,
      ),
    ),
    child: Container(
      width: 10,
      height: 10,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: TungaColors.onPrimaryFill, width: 2),
      ),
    ),
  );
}

/// Dots every 10 pixels along a curve, moved [shift] pixels along it.
class _DottedArcPainter extends CustomPainter {
  const _DottedArcPainter({
    required this.from,
    required this.bend,
    required this.to,
    required this.color,
    required this.shift,
  });

  final Offset from;
  final Offset bend;
  final Offset to;
  final Color color;
  final double shift;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(from.dx, from.dy)
      ..quadraticBezierTo(bend.dx, bend.dy, to.dx, to.dy);
    final metric = path.computeMetrics().single;
    final paint = Paint()..color = color;
    for (var d = shift; d < metric.length; d += 10) {
      canvas.drawCircle(metric.getTangentForOffset(d)!.position, 1.4, paint);
    }
  }

  @override
  bool shouldRepaint(_DottedArcPainter old) =>
      old.shift != shift || old.color != color;
}

/// A filled circle with a check in it. [settle] grows and fades it in from
/// 85%, [draw] traces the check, and [ripple] sends one ring out as it fades.
class _CheckPainter extends CustomPainter {
  const _CheckPainter({
    required this.fill,
    required this.ink,
    required this.settle,
    required this.draw,
    required this.ripple,
  });

  final Color fill;
  final Color ink;
  final double settle;
  final double draw;
  final double ripple;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    if (ripple > 0 && ripple < 1) {
      canvas.drawCircle(
        center,
        radius * (1 + 0.6 * ripple),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = fill.withValues(alpha: 0.5 * (1 - ripple)),
      );
    }
    if (settle == 0) return;
    canvas
      ..save()
      ..translate(center.dx, center.dy)
      ..scale(0.85 + 0.15 * settle)
      ..translate(-center.dx, -center.dy)
      ..drawCircle(
        center,
        radius,
        Paint()..color = fill.withValues(alpha: fill.a * settle),
      );
    if (draw > 0) {
      final check = Path()
        ..moveTo(size.width * 0.28, size.height * 0.52)
        ..lineTo(size.width * 0.44, size.height * 0.67)
        ..lineTo(size.width * 0.73, size.height * 0.37);
      final metric = check.computeMetrics().single;
      canvas.drawPath(
        metric.extractPath(0, metric.length * draw),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = ink,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CheckPainter old) =>
      old.settle != settle ||
      old.draw != draw ||
      old.ripple != ripple ||
      old.fill != fill ||
      old.ink != ink;
}

class _ExpiryPill extends StatelessWidget {
  const _ExpiryPill({required this.secondsLeft, required this.isLate});

  final int secondsLeft;

  /// Whether the time ran out, though it's still waiting.
  final bool isLate;

  String get _left {
    final seconds = (secondsLeft % 60).toString().padLeft(2, '0');
    return '${secondsLeft ~/ 60}:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: TungaSpacing.screen,
        vertical: TungaSpacing.base,
      ),
      decoration: BoxDecoration(
        color: TungaColors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(100),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.schedule, size: 18, color: TungaColors.primary),
          const SizedBox(width: TungaSpacing.base),
          Text(
            isLate ? 'No message yet' : 'Expires in $_left',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: TungaColors.primary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

/// The amount sent, large, on the accent fill, with a soft wave behind.
class _SentCard extends StatelessWidget {
  const _SentCard({required this.amount});

  final String amount;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final ink = TungaColors.onPrimaryFill;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: TungaColors.primaryFill,
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      ),
      child: CustomPaint(
        painter: _WavePainter(color: ink),
        child: Padding(
          padding: const EdgeInsets.all(TungaSpacing.screen),
          child: Row(
            children: [
              ExcludeSemantics(
                child: Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(color: ink, shape: BoxShape.circle),
                  child: Icon(
                    Icons.check_rounded,
                    color: TungaColors.primaryFill,
                    size: 28,
                  ),
                ),
              ),
              const SizedBox(width: TungaSpacing.screen),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Sent',
                      style: text.titleSmall?.copyWith(
                        color: ink,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        amount,
                        style: text.headlineMedium?.copyWith(
                          color: ink,
                          fontWeight: FontWeight.w800,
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
    );
  }
}

/// Two soft swells rising to the card's top right corner.
class _WavePainter extends CustomPainter {
  const _WavePainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    for (final (start, alpha) in [(0.6, 0.06), (0.75, 0.1)]) {
      canvas.drawPath(
        Path()
          ..moveTo(w * start, h)
          ..cubicTo(
            w * (start + 0.14),
            h * 0.6,
            w * (start + 0.1),
            h * 0.1,
            w,
            0,
          )
          ..lineTo(w, h)
          ..close(),
        Paint()..color = color.withValues(alpha: alpha),
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) => old.color != color;
}

/// Saves who was paid. It opens the form, filled in, so the payment links to
/// them; once saved, the switch stays on.
class _SaveRow extends StatelessWidget {
  const _SaveRow({
    required this.name,
    required this.isSaved,
    required this.onSave,
  });

  final String name;
  final bool isSaved;
  final VoidCallback onSave;

  @override
  Widget build(BuildContext context) => Card(
    child: SwitchListTile(
      secondary: const RowIcon(icon: Icons.person_add_alt_outlined),
      title: Text(
        'Save $name for next time',
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(fontWeight: FontWeight.w600),
      ),
      value: isSaved,
      onChanged: isSaved ? null : (_) => onSave(),
    ),
  );
}

class _NoMessageHint extends StatelessWidget {
  const _NoMessageHint({required this.body});

  final String body;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(TungaSpacing.screen),
      decoration: BoxDecoration(
        color: TungaColors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
      ),
      child: Row(
        children: [
          Icon(Icons.info_outline, color: TungaColors.primary),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Didn\'t receive the message?',
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(body, style: text.bodySmall),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusText {
  const _StatusText(this.icon, this.title, [this.body]);

  final IconData icon;
  final String title;
  final String Function(String provider)? body;

  static _StatusText of(PaymentStatus status, RailWords words) =>
      switch (status) {
        PaymentStatus.initiationRequested => _StatusText(
          Icons.hourglass_empty,
          words.notStarted,
        ),
        PaymentStatus.submitted ||
        PaymentStatus.awaitingConfirmation => _StatusText(
          Icons.help_outline,
          'Did the payment go through?',
          (provider) => 'Check $provider\'s message.',
        ),
        PaymentStatus.userReportedCompleted => const _StatusText(
          Icons.check_circle_outline,
          'Payment recorded',
        ),
        PaymentStatus.confirmedByMessage => const _StatusText(
          Icons.check_circle_outline,
          'Payment confirmed',
        ),
        PaymentStatus.completed => const _StatusText(
          Icons.check_circle_outline,
          'Payment confirmed',
        ),
        PaymentStatus.failed => _StatusText(
          Icons.error_outline,
          'It didn\'t go through',
          (_) => words.couldNotStart,
        ),
        PaymentStatus.cancelled => const _StatusText(
          Icons.cancel_outlined,
          'Payment cancelled',
        ),
        PaymentStatus.expired => const _StatusText(
          Icons.schedule,
          'Payment expired',
        ),
        PaymentStatus.reversed => const _StatusText(
          Icons.undo,
          'Payment reversed',
        ),
      };
}
