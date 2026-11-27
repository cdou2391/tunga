import 'dart:async';

import 'package:flutter/material.dart';

import '../beneficiaries/beneficiary_form_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../theme/tunga_theme.dart';
import '../widgets/detail_rows.dart';
import '../widgets/provider_logo.dart';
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
    this.messageWait = const Duration(minutes: 5),
  });

  final PaymentOrchestrator payments;
  final String intentId;

  /// Where someone paid by number can be saved as a beneficiary.
  final Ledger? ledger;
  final ProviderMessages messages;

  /// How long to wait for the provider's message before asking the person
  /// instead. A message that comes later still counts.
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
  bool _stoppedWaiting = false;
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
    _restartWaitTimer();
  }

  void _restartWaitTimer() {
    _waitTimer?.cancel();
    if (!_readsMessages || _stoppedWaiting) return;
    _secondsLeft = widget.messageWait.inSeconds;
    _waitTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isWaitingForMessage) {
        timer.cancel();
      } else if (_secondsLeft <= 1) {
        _stopWaiting();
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

  void _reload() =>
      setState(() => _intent = widget.payments.get(widget.intentId));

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
    final body = isWaiting
        ? null
        : intent.status == PaymentStatus.failed
        ? widget.payments.whyNotStarted(intent.id) ??
              state.body?.call(intent.provider)
        : state.body?.call(intent.provider);
    final title = isWaiting
        ? 'Waiting for ${intent.provider}\'s message'
        : state.title;
    final kind = intent.destinationKind;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Payment',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.screen,
            TungaSpacing.base,
            TungaSpacing.screen,
            TungaSpacing.base,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: isWaiting
                ? [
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
                    OutlinedButton(
                      onPressed: _stopWaiting,
                      child: const Text('Answer myself'),
                    ),
                  ]
                : _actions(intent),
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.all(TungaSpacing.screen),
          children: [
            AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              transitionBuilder: (child, animation) => ScaleTransition(
                scale: animation,
                child: FadeTransition(opacity: animation, child: child),
              ),
              child: isWaiting
                  ? _WaitingPicture(
                      key: const ValueKey('message-picture'),
                      provider: intent.provider,
                    )
                  : Icon(
                      state.icon,
                      key: ValueKey(state.icon),
                      size: 48,
                      color: TungaColors.primary,
                    ),
            ),
            const SizedBox(height: TungaSpacing.screen),
            Text(
              title,
              textAlign: TextAlign.center,
              style: (isWaiting ? text.headlineSmall : text.titleLarge)
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (isWaiting) ...[
              const SizedBox(height: TungaSpacing.base),
              Text(
                RailWords.fill(_words.finish, intent.provider),
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: TungaColors.secondaryText,
                ),
              ),
              const SizedBox(height: TungaSpacing.screen),
              Center(
                child: SizedBox.square(
                  dimension: 36,
                  child: CircularProgressIndicator(
                    color: TungaColors.primary,
                    semanticsLabel: title,
                  ),
                ),
              ),
              const SizedBox(height: TungaSpacing.screen),
              Center(child: _ExpiryPill(secondsLeft: _secondsLeft)),
            ],
            if (body != null) ...[
              const SizedBox(height: TungaSpacing.base),
              Text(
                body,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: TungaColors.secondaryText,
                ),
              ),
            ],
            const SizedBox(height: TungaSpacing.screen),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(TungaSpacing.screen),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _withDividers([
                    DetailRow(
                      icon: Icons.payments_outlined,
                      label: 'Amount',
                      value: formatMoney(intent.amountMinor, intent.currency),
                    ),
                    if (intent.knownFeeMinor != null)
                      DetailRow(
                        icon: Icons.receipt_long_outlined,
                        label: 'Fee',
                        value: formatMoney(
                          intent.knownFeeMinor!,
                          intent.currency,
                        ),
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
                        DestinationKind.bankAccount =>
                          Icons.account_balance_outlined,
                        DestinationKind.merchantCode =>
                          Icons.storefront_outlined,
                        DestinationKind.airtime => Icons.phone_android_outlined,
                      },
                      label: switch (kind) {
                        DestinationKind.phone => 'Destination number',
                        DestinationKind.bankAccount => 'Account number',
                        DestinationKind.merchantCode => 'Merchant code',
                        DestinationKind.airtime => 'For',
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
            ),
            if (isWaiting) ...[
              const SizedBox(height: TungaSpacing.screen),
              _NoMessageHint(
                body: RailWords.fill(_words.noMessage, intent.provider),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Whether this went to a number that isn't saved for anyone yet.
  bool _canSave(PaymentIntent intent) {
    final ledger = widget.ledger;
    return ledger != null &&
        intent.destinationKind == DestinationKind.phone &&
        intent.beneficiaryId == null &&
        ledger.beneficiaries.withPhone(intent.destinationIdentifier) == null;
  }

  Future<void> _save(PaymentIntent intent) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => BeneficiaryFormScreen(
          ledger: widget.ledger!,
          startName: intent.recipientName,
          startPhone: intent.destinationIdentifier,
        ),
      ),
    );
    // Once saved, there's nothing to offer.
    if (mounted) setState(() {});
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
          if (_canSave(intent)) ...[
            OutlinedButton.icon(
              onPressed: () => _save(intent),
              icon: const Icon(Icons.person_add_alt_outlined),
              label: const Text('Save as beneficiary'),
            ),
            gap,
          ],
          done(),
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

/// A phone showing the provider, while its prompt is open.
class _WaitingPicture extends StatelessWidget {
  const _WaitingPicture({super.key, required this.provider});

  final String provider;

  static const Color _chipText = Color(0xFF14241D);

  @override
  Widget build(BuildContext context) {
    final hasLogo = logoAssetFor(provider) != null;
    return ExcludeSemantics(
      child: SizedBox(
        height: 130,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Container(
              width: 220,
              height: 100,
              decoration: BoxDecoration(
                color: TungaColors.primary.withValues(alpha: 0.12),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(110),
                ),
              ),
            ),
            Transform.rotate(
              angle: 0.1,
              child: Container(
                width: 74,
                height: 124,
                decoration: BoxDecoration(
                  color: TungaColors.background,
                  border: Border.all(color: TungaColors.primary, width: 3),
                  borderRadius: BorderRadius.circular(14),
                ),
                alignment: Alignment.topCenter,
                padding: const EdgeInsets.only(top: TungaSpacing.base),
                child: Container(
                  width: 26,
                  height: 3,
                  decoration: BoxDecoration(
                    color: TungaColors.primary,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ),
            Align(
              alignment: const Alignment(0.16, 0.05),
              child: Container(
                padding: const EdgeInsets.all(TungaSpacing.base),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hasLogo) ...[
                      ProviderLogo(provider: provider, size: 28),
                      const SizedBox(width: TungaSpacing.base),
                    ],
                    Text(
                      hasLogo ? provider.split(' ').last : provider,
                      style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        color: _chipText,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Align(
              alignment: const Alignment(0.42, -0.85),
              child: CustomPaint(
                size: const Size.square(26),
                painter: _SparkPainter(TungaColors.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Three short lines, as if the phone just buzzed.
class _SparkPainter extends CustomPainter {
  const _SparkPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(
        Offset.zero,
        Offset(size.width * 0.12, size.height * 0.42),
        paint,
      )
      ..drawLine(
        Offset(size.width * 0.72, size.height * 0.08),
        Offset(size.width * 0.34, size.height * 0.54),
        paint,
      )
      ..drawLine(
        Offset(size.width, size.height * 0.62),
        Offset(size.width * 0.5, size.height * 0.72),
        paint,
      );
  }

  @override
  bool shouldRepaint(_SparkPainter oldDelegate) => oldDelegate.color != color;
}

class _ExpiryPill extends StatelessWidget {
  const _ExpiryPill({required this.secondsLeft});

  final int secondsLeft;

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
            'Expires in $_left',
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
