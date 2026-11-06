import 'dart:async';

import 'package:flutter/material.dart';

import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../theme/ranga_theme.dart';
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
    this.messages = const AndroidProviderMessages(),
    this.messageWait = const Duration(seconds: 90),
  });

  final PaymentOrchestrator payments;
  final String intentId;
  final ProviderMessages messages;

  /// How long to wait for the provider's message, from when the person last
  /// came back, before asking them instead.
  final Duration messageWait;

  @override
  State<PaymentStatusScreen> createState() => _PaymentStatusScreenState();
}

class _PaymentStatusScreenState extends State<PaymentStatusScreen>
    with WidgetsBindingObserver {
  late PaymentIntent _intent = widget.payments.get(widget.intentId);
  bool _busy = false;
  bool _readsMessages = false;
  bool _stoppedWaiting = false;
  Timer? _waitTimer;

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

  Future<void> _startWaiting() async {
    bool isEnabled;
    try {
      isEnabled = await widget.messages.isEnabled();
    } on Exception {
      isEnabled = false;
    }
    if (!mounted) return;
    setState(() => _readsMessages = isEnabled);
    _restartWaitTimer();
  }

  void _restartWaitTimer() {
    _waitTimer?.cancel();
    if (!_readsMessages || _stoppedWaiting) return;
    _waitTimer = Timer(widget.messageWait, _stopWaiting);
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
      // The person may only just have finished with the PIN prompt.
      _restartWaitTimer();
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
          title: const Text('Dial again?'),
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
              child: const Text('It didn\'t go, dial again'),
            ),
          ],
        ),
      );
      if (checked != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final intent = await widget.payments.retry(
        widget.intentId,
        personChecked: mayHaveGone,
      );
      if (mounted) setState(() => _intent = intent);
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
    final state = _StatusText.of(intent.status);
    final body = isWaiting ? null : state.body?.call(intent.provider);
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
            RangaSpacing.screen,
            RangaSpacing.base,
            RangaSpacing.screen,
            RangaSpacing.base,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: isWaiting
                ? [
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
          padding: const EdgeInsets.all(RangaSpacing.screen),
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
                  ? SizedBox.square(
                      key: const ValueKey('message-loader'),
                      dimension: 48,
                      child: Padding(
                        padding: const EdgeInsets.all(RangaSpacing.fine),
                        child: CircularProgressIndicator(
                          color: RangaColors.primary,
                          semanticsLabel: title,
                        ),
                      ),
                    )
                  : Icon(
                      state.icon,
                      key: ValueKey(state.icon),
                      size: 48,
                      color: RangaColors.primary,
                    ),
            ),
            const SizedBox(height: RangaSpacing.screen),
            Text(
              title,
              textAlign: TextAlign.center,
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            if (body != null) ...[
              const SizedBox(height: RangaSpacing.base),
              Text(
                body,
                textAlign: TextAlign.center,
                style: text.bodyMedium?.copyWith(
                  color: RangaColors.secondaryText,
                ),
              ),
            ],
            const SizedBox(height: RangaSpacing.screen),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(RangaSpacing.screen),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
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
                      },
                      label: switch (kind) {
                        DestinationKind.phone => 'Destination number',
                        DestinationKind.bankAccount => 'Account number',
                        DestinationKind.merchantCode => 'Merchant code',
                      },
                      value: kind == DestinationKind.phone
                          ? formatDestination(intent.destinationIdentifier)
                          : intent.destinationIdentifier,
                    ),
                    DetailRow(
                      icon: Icons.confirmation_number_outlined,
                      label: 'Ranga reference',
                      value: intent.reference,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _actions(PaymentIntent intent) {
    const gap = SizedBox(height: RangaSpacing.base);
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
            child: const Text('Dial again'),
          ),
          gap,
          if (mayHaveGone) ...[didGo(), gap],
          done(),
        ];
      case PaymentStatus.cancelled:
        return [didGo(), gap, done()];
      case PaymentStatus.initiationRequested:
      case PaymentStatus.userReportedCompleted:
      case PaymentStatus.confirmedByMessage:
      case PaymentStatus.completed:
      case PaymentStatus.expired:
      case PaymentStatus.reversed:
        return [done()];
    }
  }
}

class _StatusText {
  const _StatusText(this.icon, this.title, [this.body]);

  final IconData icon;
  final String title;
  final String Function(String provider)? body;

  static _StatusText of(PaymentStatus status) => switch (status) {
    PaymentStatus.initiationRequested => const _StatusText(
      Icons.hourglass_empty,
      'Not dialled yet',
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
      (_) => 'If Ranga couldn\'t dial, allow the Phone permission.',
    ),
    PaymentStatus.cancelled => const _StatusText(
      Icons.cancel_outlined,
      'Payment cancelled',
    ),
    PaymentStatus.expired => const _StatusText(
      Icons.schedule,
      'Payment expired',
    ),
    PaymentStatus.reversed => const _StatusText(Icons.undo, 'Payment reversed'),
  };
}
