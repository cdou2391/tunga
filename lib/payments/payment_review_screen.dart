import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../widgets/haptics.dart';
import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_icons.dart';
import '../categories/category_picker.dart';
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
    this.onCategoryChanged,
    this.haptics = const Haptics(),
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final PaymentRequest request;
  final PaymentPreview preview;
  final TrackedAccount source;

  /// Called once the payment is saved, so the form can start afresh.
  final VoidCallback onSubmitted;

  /// Called when the category is changed here, so the form can keep it.
  final ValueChanged<String>? onCategoryChanged;

  /// Taps as the payment starts.
  final Haptics haptics;

  @override
  State<PaymentReviewScreen> createState() => _PaymentReviewScreenState();
}

class _PaymentReviewScreenState extends State<PaymentReviewScreen> {
  /// Created once for this review, so a double tap finds the same payment.
  final String _clientKey = const Uuid().v7();
  bool _sending = false;

  /// The payment as it stands, with any category chosen here.
  late PaymentRequest _request = widget.request;

  Future<void> _changeCategory() async {
    final chosen = await showCategoryPicker(
      context,
      categories: widget.ledger.categories(LedgerAccountKind.expense),
      currentId: _request.categoryId ?? 'category:uncategorized_expense',
    );
    if (chosen == null || !mounted) return;
    setState(() => _request = _request.withCategory(chosen));
    widget.onCategoryChanged?.call(chosen);
  }

  Future<void> _confirm() async {
    if (_sending) return;
    setState(() => _sending = true);
    await _offerPlaces();
    if (!mounted) return;
    final navigator = Navigator.of(context);
    // After any question about the place, as the payment really starts.
    widget.haptics.paymentStarted();
    try {
      final intent = widget.payments.create(_request, clientKey: _clientKey);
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
    final id = _request.categoryId;
    final category = widget.ledger.category(
      id ?? 'category:uncategorized_expense',
    );
    return category.isArchived ? '${category.name} (archived)' : category.name;
  }

  @override
  Widget build(BuildContext context) {
    final request = _request;
    final preview = widget.preview;
    final source = widget.source;
    final fee = preview.feeMinor;
    final total = request.amountMinor + (fee ?? 0);
    final confirm = preview.words.confirm.replaceAll(
      '{total}',
      formatMoney(total, preview.currency),
    );
    final category = widget.ledger.category(
      request.categoryId ?? 'category:uncategorized_expense',
    );
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Review payment', style: TungaText.screenTitle),
        actions: [
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            style: TextButton.styleFrom(
              foregroundColor: TungaColors.primary,
              textStyle: TungaText.figure,
            ),
            child: const Text('Edit'),
          ),
          const SizedBox(width: TungaSpacing.gutter - 12),
        ],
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
              _BeforeConfirm(preview: preview),
              const SizedBox(height: TungaSpacing.base + 4),
              FilledButton(
                onPressed: _sending ? null : _confirm,
                child: Text(confirm),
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
            Text(switch (request.destinationKind) {
              DestinationKind.merchantCode ||
              DestinationKind.tax => 'YOU\'RE PAYING',
              DestinationKind.airtime => 'YOU\'RE BUYING',
              _ => 'YOU\'RE SENDING',
            }, style: TungaText.overline),
            const SizedBox(height: TungaSpacing.fine),
            _Amount(minor: request.amountMinor, currency: preview.currency),
            const SizedBox(height: TungaSpacing.screen),
            _Route(request: request, preview: preview, source: source),
            const SizedBox(height: TungaSpacing.base),
            _ValueRow(
              label: 'Fee',
              value: fee == null
                  ? 'Not known'
                  : formatMoney(fee, preview.currency),
            ),
            _ValueRow(
              label: fee == null ? 'Total before fees' : 'Total',
              value: formatMoney(total, preview.currency),
              isTotal: true,
            ),
            _ValueRow(
              label: 'Category',
              showDivider: false,
              trailing: _CategoryPill(
                // A move between the person's own accounts isn't spending.
                onTap: _sending || request.destinationAccountId != null
                    ? null
                    : _changeCategory,
                name: _categoryName(),
                icon: categoryIcon(
                  request.categoryId,
                  iconKey: category.iconKey,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The amount, large, beside its accent currency.
class _Amount extends StatelessWidget {
  const _Amount({required this.minor, required this.currency});

  final int minor;
  final String currency;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: formatMoney(minor, currency),
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 8, right: 6),
              child: Text(currency, style: TungaText.currencyPrefix),
            ),
            Text(formatAmount(minor, currency), style: TungaText.hero),
          ],
        ),
      ),
    );
  }
}

/// Where the money leaves from, how it travels, and where it lands.
class _Route extends StatelessWidget {
  const _Route({
    required this.request,
    required this.preview,
    required this.source,
  });

  final PaymentRequest request;
  final PaymentPreview preview;
  final TrackedAccount source;

  static const double _avatar = 48;

  @override
  Widget build(BuildContext context) {
    final name = request.recipientName;
    final kind = request.destinationKind;
    final destination = displayPaymentDestination(
      kind,
      request.destinationIdentifier,
    );
    final destinationProvider =
        request.destinationProvider ??
        providerForPhone(request.destinationIdentifier) ??
        preview.provider;
    final fee = preview.feeMinor;
    final nameStyle = TungaText.sectionTitle.copyWith(
      fontWeight: FontWeight.w700,
    );
    return Container(
      padding: const EdgeInsets.all(TungaSpacing.screen),
      decoration: BoxDecoration(
        color: TungaColors.card,
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius + 8),
        border: Border.all(color: TungaColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox.square(
                dimension: _avatar,
                child: logoAssetFor(source.institution) != null
                    ? ProviderLogo(provider: source.institution!, size: _avatar)
                    : RowIcon(icon: source.type.icon, size: _avatar),
              ),
              const SizedBox(width: TungaSpacing.base + 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('FROM', style: TungaText.overline),
                    Text(source.name, style: nameStyle),
                  ],
                ),
              ),
              const SizedBox(width: TungaSpacing.base),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${formatMoney(source.balanceMinor, source.currency)} now',
                      textAlign: TextAlign.end,
                      style: TungaText.bodySmall,
                    ),
                    // What's left is only known once the fee is.
                    if (fee != null)
                      Text(
                        '${formatMoney(source.balanceMinor - request.amountMinor - fee, source.currency)} after',
                        textAlign: TextAlign.end,
                        style: TungaText.figure.copyWith(fontSize: 14),
                      ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            children: [
              SizedBox(
                width: _avatar,
                height: 56,
                child: CustomPaint(
                  painter: _DottedLine(color: TungaColors.primary),
                ),
              ),
              const SizedBox(width: TungaSpacing.base + 4),
              Flexible(child: _MethodChip(method: preview.method)),
            ],
          ),
          Row(
            children: [
              SizedBox.square(
                dimension: _avatar,
                child: kind == DestinationKind.tax
                    ? RowIcon(icon: Icons.receipt_long_outlined, size: _avatar)
                    : name == null
                    ? RowIcon(
                        icon: kind == DestinationKind.merchantCode
                            ? Icons.storefront_outlined
                            : Icons.phone_outlined,
                        size: _avatar,
                      )
                    : PersonAvatar(name: name, radius: _avatar / 2),
              ),
              const SizedBox(width: TungaSpacing.base + 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('TO', style: TungaText.overline),
                    Text(name ?? destination, style: nameStyle),
                    Text(
                      kind == DestinationKind.tax
                          ? 'Tax · Doc ID $destination'
                          : name == null
                          ? destinationProvider
                          : '$destinationProvider · $destination',
                      style: TungaText.bodySmall,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The dotted line from the account paying to who's paid.
class _DottedLine extends CustomPainter {
  const _DottedLine({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final x = size.width / 2;
    for (var y = 8.0; y < size.height - 6; y += 9) {
      canvas.drawLine(Offset(x, y), Offset(x, y + 3), paint);
    }
  }

  @override
  bool shouldRepaint(_DottedLine oldDelegate) => oldDelegate.color != color;
}

/// How the money moves, such as `via eKash · USSD`.
class _MethodChip extends StatelessWidget {
  const _MethodChip({required this.method});

  /// As a rail describes it, such as `eKash via USSD`.
  final String method;

  @override
  Widget build(BuildContext context) {
    final parts = method.split(' via ');
    final label = parts.length == 2
        ? 'via ${parts[0]} · ${parts[1]}'
        : 'via $method';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: TungaColors.raised,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.smartphone_outlined,
            size: 16,
            color: TungaColors.softText,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(label, style: TungaText.chip.copyWith(fontSize: 14)),
          ),
        ],
      ),
    );
  }
}

class _ValueRow extends StatelessWidget {
  const _ValueRow({
    required this.label,
    this.value,
    this.trailing,
    this.isTotal = false,
    this.showDivider = true,
  });

  final String label;
  final String? value;
  final Widget? trailing;
  final bool isTotal;
  final bool showDivider;

  @override
  Widget build(BuildContext context) {
    final style = isTotal
        ? TungaText.sectionTitle.copyWith(fontWeight: FontWeight.w700)
        : TungaText.body.copyWith(color: TungaColors.secondaryText);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base + 4),
      decoration: showDivider
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: TungaColors.border)),
            )
          : null,
      // Wraps onto two lines rather than breaking a word at large text.
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: TungaSpacing.base,
        runSpacing: TungaSpacing.fine,
        children: [
          Text(label, style: style),
          trailing ?? Text(value!, style: isTotal ? style : TungaText.figure),
        ],
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({required this.name, required this.icon, this.onTap});

  final String name;
  final IconData icon;

  /// Opens the choice of category; null when it can't change here.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: onTap == null ? null : 'Category: $name. Change category',
      excludeSemantics: onTap != null,
      child: Material(
        color: Colors.transparent,
        shape: StadiumBorder(side: BorderSide(color: TungaColors.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: EdgeInsets.fromLTRB(14, 8, onTap == null ? 14 : 10, 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: TungaColors.primary),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      name,
                      style: TungaText.figure.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: 4),
                    Icon(
                      Icons.keyboard_arrow_down,
                      size: 20,
                      color: TungaColors.softText,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// What happens on confirming: the code a USSD payment dials, or how
/// another rail goes on.
class _BeforeConfirm extends StatelessWidget {
  const _BeforeConfirm({required this.preview});

  final PaymentPreview preview;

  @override
  Widget build(BuildContext context) {
    final words = preview.words.beforeConfirm;
    final code = preview.action;
    final at = words.indexOf('{code}');
    final style = TungaText.bodySmall;
    final InlineSpan message = at < 0
        ? TextSpan(text: words)
        : code == null
        ? const TextSpan(text: 'Your phone will dial the payment code.')
        : TextSpan(
            children: [
              TextSpan(text: words.substring(0, at)),
              TextSpan(
                text: code,
                style: TextStyle(
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                  color: TungaColors.text,
                ),
              ),
              TextSpan(text: words.substring(at + '{code}'.length)),
            ],
          );
    return Container(
      padding: const EdgeInsets.all(TungaSpacing.base + 4),
      decoration: BoxDecoration(
        color: TungaColors.raised,
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius + 4),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lock_outline, size: 20, color: TungaColors.softText),
          const SizedBox(width: TungaSpacing.base),
          Expanded(child: Text.rich(message, style: style)),
        ],
      ),
    );
  }
}
