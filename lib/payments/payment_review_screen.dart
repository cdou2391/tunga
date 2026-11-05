import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../widgets/detail_rows.dart';
import '../widgets/form_helpers.dart';
import '../widgets/ranga_dropdown_field.dart';
import 'payment_orchestrator.dart';
import 'payment_rail.dart';
import 'payment_status.dart';
import 'payment_status_screen.dart';

/// The last step before dialling: what will be paid, and what will be dialled.
class PaymentReviewScreen extends StatefulWidget {
  const PaymentReviewScreen({
    super.key,
    required this.ledger,
    required this.payments,
    required this.request,
    required this.preview,
    required this.sourceName,
    required this.onSubmitted,
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final PaymentRequest request;
  final PaymentPreview preview;
  final String sourceName;

  /// Called once the payment is saved, so the form can start afresh.
  final VoidCallback onSubmitted;

  @override
  State<PaymentReviewScreen> createState() => _PaymentReviewScreenState();
}

class _PaymentReviewScreenState extends State<PaymentReviewScreen> {
  /// Created once for this review, so a double tap finds the same payment.
  final String _clientKey = const Uuid().v7();
  final _categoryMenu = MenuController();
  bool _sending = false;
  String? _categoryId;

  Future<void> _confirm() async {
    if (_sending) return;
    setState(() => _sending = true);
    final navigator = Navigator.of(context);
    try {
      final intent = widget.payments.create(
        widget.request.withCategory(_categoryId),
        clientKey: _clientKey,
      );
      widget.onSubmitted();
      await widget.payments.send(intent.id);
      navigator.pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => PaymentStatusScreen(
            payments: widget.payments,
            intentId: intent.id,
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

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final request = widget.request;
    final preview = widget.preview;
    final action = preview.action;
    final categories = widget.ledger.categories(LedgerAccountKind.expense);
    return MenuBackGuard(
      menus: [_categoryMenu],
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            'Review payment',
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
            child: FilledButton.icon(
              onPressed: _sending ? null : _confirm,
              icon: const Icon(Icons.dialpad),
              label: const Text('Confirm and dial'),
            ),
          ),
        ),
        body: SafeArea(
          bottom: false,
          child: ListView(
            padding: const EdgeInsets.all(RangaSpacing.screen),
            children: [
              Text(
                formatMoney(request.amountMinor, preview.currency),
                textAlign: TextAlign.center,
                style: text.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: RangaSpacing.screen),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(RangaSpacing.screen),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (request.recipientName != null)
                        DetailRow(
                          icon: Icons.person_outline,
                          label: 'Paid to',
                          value: request.recipientName!,
                        ),
                      DetailRow(
                        icon: Icons.phone_outlined,
                        label: 'Destination number',
                        value: formatDestination(request.destinationIdentifier),
                      ),
                      DetailRow(
                        icon: Icons.account_balance_wallet_outlined,
                        label: 'From',
                        value: '${widget.sourceName} · ${preview.provider}',
                      ),
                      if (action != null)
                        DetailRow(
                          icon: Icons.dialpad,
                          label: 'Will dial',
                          value: action,
                          isLong: true,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: RangaSpacing.screen),
              RangaDropdownField<String>(
                label: 'Category',
                menuController: _categoryMenu,
                value: _categoryId ?? categories.last.id,
                entries: {
                  for (final category in categories) category.id: category.name,
                },
                onSelected: (value) => setState(() => _categoryId = value),
              ),
              const SizedBox(height: RangaSpacing.screen),
              Text(
                'Ranga can\'t see ${preview.provider}\'s fee, so your wallet may '
                'be charged more than this amount. You enter your PIN in '
                '${preview.provider}\'s prompt, and Ranga never sees it.',
                style: text.bodySmall?.copyWith(
                  color: RangaColors.secondaryText,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
