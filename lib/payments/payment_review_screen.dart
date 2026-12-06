import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../widgets/haptics.dart';
import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_icons.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../places/place_reader.dart';
import '../theme/tunga_theme.dart';
import '../widgets/person_avatar.dart';
import '../widgets/detail_rows.dart';
import '../widgets/provider_logo.dart';
import 'payment_orchestrator.dart';
import 'payment_rail.dart';
import 'payment_status.dart';
import 'payment_status_screen.dart';

/// The last step before dialling: what will be paid, and how.
class PaymentReviewScreen extends StatefulWidget {
  const PaymentReviewScreen({
    super.key,
    required this.ledger,
    required this.payments,
    required this.request,
    required this.preview,
    required this.source,
    required this.onSubmitted,
    this.haptics = const Haptics(),
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final PaymentRequest request;
  final PaymentPreview preview;
  final TrackedAccount source;

  /// Called once the payment is saved, so the form can start afresh.
  final VoidCallback onSubmitted;

  /// Taps as the payment starts.
  final Haptics haptics;

  @override
  State<PaymentReviewScreen> createState() => _PaymentReviewScreenState();
}

class _PaymentReviewScreenState extends State<PaymentReviewScreen> {
  /// Created once for this review, so a double tap finds the same payment.
  final String _clientKey = const Uuid().v7();
  bool _sending = false;

  Future<void> _confirm() async {
    if (_sending) return;
    setState(() => _sending = true);
    await _offerPlaces();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    // After any question about the place, as the payment really starts.
    widget.haptics.paymentStarted();
    try {
      final intent = widget.payments.create(
        widget.request,
        clientKey: _clientKey,
      );
      widget.onSubmitted();
      await widget.payments.send(intent.id);
      navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PaymentStatusScreen(
            payments: widget.payments,
            intentId: intent.id,
            ledger: widget.ledger,
          ),
        ),
      );
    } on PaymentException catch (error) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  /// Before paying a merchant, offers to remember where, until it's answered.
  /// Whatever the answer, the payment goes ahead.
  Future<void> _offerPlaces() async {
    final reader = widget.payments.placeReader;
    final places = widget.ledger.places;
    if (reader == null ||
        widget.request.destinationKind != DestinationKind.merchantCode ||
        !places.shouldOffer) {
      return;
    }
    final turnOn = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remember where you pay merchants?'),
        content: const Text(
          'Pay can then suggest the merchant you\'re at. Places stay on your '
          'phone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Not now'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Turn on'),
          ),
        ],
      ),
    );
    if (turnOn != true) {
      places.declineOffer();
      return;
    }
    PlaceAccess access;
    try {
      access = await reader.ask();
    } on Exception {
      access = PlaceAccess.denied;
    }
    if (access == PlaceAccess.precise) {
      places.setOn(true);
    } else {
      // Asked and answered: Profile can turn it on later.
      places.closeOffer();
    }
  }

  String _categoryName() {
    final id = widget.request.categoryId;
    final category = widget.ledger.category(
      id ?? 'category:uncategorized_expense',
    );
    return category.isArchived ? '${category.name} (archived)' : category.name;
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final request = widget.request;
    final preview = widget.preview;
    final source = widget.source;
    final labelStyle = text.labelLarge?.copyWith(
      color: TungaColors.secondaryText,
    );
    const gap = SizedBox(height: TungaSpacing.base);
    final amount = formatMoney(request.amountMinor, preview.currency);
    final fee = preview.feeMinor;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: 64,
        leading: Center(
          child: BackButton(
            style: IconButton.styleFrom(
              backgroundColor: TungaColors.darkEvergreen,
              foregroundColor: Colors.white,
            ),
          ),
        ),
        titleSpacing: 0,
        title: Text(
          'Review payment',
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
            children: [
              FilledButton(
                onPressed: _sending ? null : _confirm,
                child: Text(widget.preview.words.confirm),
              ),
              gap,
              OutlinedButton(
                onPressed: _sending ? null : () => Navigator.of(context).pop(),
                style: OutlinedButton.styleFrom(
                  foregroundColor: TungaColors.primary,
                  side: BorderSide(color: TungaColors.primary),
                ),
                child: const Text('Edit details'),
              ),
            ],
          ),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.screen,
            TungaSpacing.fine,
            TungaSpacing.screen,
            TungaSpacing.base,
          ),
          children: [
            _RecipientCard(request: request, provider: preview.provider),
            gap,
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Amount', style: labelStyle),
                    SizedBox(
                      width: double.infinity,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          amount,
                          style: text.displaySmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            gap,
            Text('From account', style: labelStyle),
            const SizedBox(height: TungaSpacing.fine),
            _IconCard(
              icon: source.type.icon,
              isDark: true,
              logoProvider: source.institution,
              title: source.name,
              subtitle:
                  'Balance '
                  '${formatMoney(source.balanceMinor, source.currency)}',
            ),
            gap,
            Text('Payment method', style: labelStyle),
            const SizedBox(height: TungaSpacing.fine),
            _IconCard(
              icon: Icons.smartphone_outlined,
              title: preview.method,
              subtitle: preview.action,
            ),
            gap,
            _ValueRow(
              label: 'Fees',
              value: fee == null
                  ? 'Not known'
                  : formatMoney(fee, preview.currency),
            ),
            gap,
            _ValueRow(
              label: fee == null ? 'Total before fees' : 'Total',
              value: fee == null
                  ? amount
                  : formatMoney(request.amountMinor + fee, preview.currency),
              isTotal: true,
            ),
            gap,
            _ValueRow(
              label: 'Category',
              value: _categoryName(),
              icon: categoryIcon(
                request.categoryId,
                iconKey: widget.ledger
                    .category(
                      request.categoryId ?? 'category:uncategorized_expense',
                    )
                    .iconKey,
              ),
            ),
            const SizedBox(height: TungaSpacing.base + 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 20, color: TungaColors.primary),
                const SizedBox(width: TungaSpacing.base),
                Expanded(
                  child: Text(
                    widget.preview.words.beforeConfirm,
                    style: text.bodySmall?.copyWith(
                      color: TungaColors.secondaryText,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RecipientCard extends StatelessWidget {
  const _RecipientCard({required this.request, required this.provider});

  final PaymentRequest request;

  /// The provider of the source wallet, for a destination with no known one.
  final String provider;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final name = request.recipientName;
    final kind = request.destinationKind;
    final destination = displayPaymentDestination(
      kind,
      request.destinationIdentifier,
    );
    final destinationProvider =
        request.destinationProvider ??
        providerForPhone(request.destinationIdentifier) ??
        provider;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: IntrinsicHeight(
          child: Row(
            children: [
              name == null
                  ? CircleAvatar(
                      radius: 24,
                      backgroundColor: TungaColors.iconTint,
                      child: Icon(
                        kind == DestinationKind.merchantCode
                            ? Icons.storefront_outlined
                            : Icons.phone_outlined,
                        color: TungaColors.primary,
                      ),
                    )
                  : PersonAvatar(name: name),
              const VerticalDivider(width: TungaSpacing.screen * 1.5),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      name ?? destination,
                      style: text.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      name == null
                          ? destinationProvider
                          : '$destinationProvider • $destination',
                      style: text.bodySmall?.copyWith(
                        color: TungaColors.secondaryText,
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

class _IconCard extends StatelessWidget {
  const _IconCard({
    required this.icon,
    required this.title,
    this.subtitle,
    this.isDark = false,
    this.logoProvider,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool isDark;

  /// Shows this provider's logo in place of the icon, if it has one.
  final String? logoProvider;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final detail = subtitle;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            logoAssetFor(logoProvider) != null
                ? ProviderLogo(provider: logoProvider!)
                : isDark
                ? Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: TungaColors.darkEvergreen,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: Colors.white),
                  )
                : RowIcon(icon: icon, size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: text.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (detail != null)
                    // Keeps a code whole rather than breaking it.
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        detail,
                        maxLines: 1,
                        style: text.bodySmall?.copyWith(
                          color: TungaColors.secondaryText,
                        ),
                      ),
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

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.label,
    required this.value,
    this.isTotal = false,
    this.icon,
  });

  final String label;
  final String value;
  final bool isTotal;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final color = isTotal ? TungaColors.primary : TungaColors.text;
    final valueText = Text(
      value,
      style: (isTotal ? text.titleMedium : text.bodyMedium)?.copyWith(
        fontWeight: FontWeight.w700,
        color: color,
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: TungaSpacing.base + 2,
      ),
      decoration: BoxDecoration(
        color: isTotal ? TungaColors.iconTint : TungaColors.surface,
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
        border: Border.all(
          color: isTotal ? TungaColors.stackBack : TungaColors.border,
        ),
      ),
      // Wraps onto two lines rather than breaking a word at large text.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: TungaSpacing.base,
        children: [
          Text(
            label,
            style: text.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: isTotal ? TungaColors.primary : TungaColors.secondaryText,
            ),
          ),
          if (icon == null)
            valueText
          else
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: TungaColors.primary),
                const SizedBox(width: TungaSpacing.fine),
                Flexible(child: valueText),
              ],
            ),
        ],
      ),
    );
  }
}
