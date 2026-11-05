import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
import '../widgets/ranga_dropdown_field.dart';
import 'payment_orchestrator.dart';
import 'payment_rail.dart';
import 'payment_review_screen.dart';
import 'payment_status.dart';
import 'payment_status_screen.dart';

/// The first step of a payment: who to pay, how much, and the category.
class SendMoneyScreen extends StatefulWidget {
  const SendMoneyScreen({
    super.key,
    required this.ledger,
    required this.payments,
    this.beneficiary,
    this.refreshCount = 0,
  });

  final Ledger ledger;
  final PaymentOrchestrator payments;

  /// Who to start with, when opened from a beneficiary.
  final Beneficiary? beneficiary;

  /// When this changes, the screen loads its data again.
  final int refreshCount;

  @override
  State<SendMoneyScreen> createState() => _SendMoneyScreenState();
}

class _SendMoneyScreenState extends State<SendMoneyScreen> {
  final _formKey = GlobalKey<FormState>();
  final _destination = TextEditingController();
  final _amount = TextEditingController();
  Beneficiary? _beneficiary;
  String? _categoryId;
  String? _sourceId;
  List<TrackedAccount> _sources = const [];
  List<PaymentIntent> _waiting = const [];

  @override
  void initState() {
    super.initState();
    _load();
    final beneficiary = widget.beneficiary;
    if (beneficiary != null) _useBeneficiary(beneficiary);
  }

  @override
  void didUpdateWidget(SendMoneyScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount) _load();
  }

  @override
  void dispose() {
    _destination.dispose();
    _amount.dispose();
    super.dispose();
  }

  void _load() {
    _sources = [
      for (final account in widget.ledger.accounts())
        if (account.fundingProvider != null) account,
    ];
    if (!_sources.any((account) => account.id == _sourceId)) {
      _sourceId =
          _sources.where((account) => account.isFavorite).firstOrNull?.id ??
          _sources.firstOrNull?.id;
    }
    _waiting = widget.payments.waiting();
  }

  void _useBeneficiary(Beneficiary beneficiary) {
    _beneficiary = beneficiary;
    _destination.text = formatDestination(beneficiary.identifier);
  }

  Future<void> _chooseBeneficiary() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await Navigator.of(context).push<Beneficiary>(
      MaterialPageRoute(
        builder: (_) =>
            BeneficiariesScreen(ledger: widget.ledger, isPicking: true),
      ),
    );
    if (chosen == null || !mounted) return;
    setState(() => _useBeneficiary(chosen));
  }

  TrackedAccount get _source =>
      _sources.firstWhere((account) => account.id == _sourceId);

  Future<void> _continue() async {
    if (!_formKey.currentState!.validate()) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final beneficiary = _beneficiary;
    final source = _source;
    final request = PaymentRequest(
      sourceAccountId: source.id,
      destinationKind: beneficiary?.kind ?? DestinationKind.phone,
      destinationIdentifier:
          beneficiary?.identifier ?? normalizeRwandaPhone(_destination.text)!,
      amountMinor: parseAmount(_amount.text, source.currency)!,
      beneficiaryId: beneficiary?.id,
      recipientName: beneficiary?.displayName,
      categoryId: _categoryId,
    );
    final PaymentPreview preview;
    try {
      preview = widget.payments.preview(request);
    } on PaymentException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PaymentReviewScreen(
          ledger: widget.ledger,
          payments: widget.payments,
          request: request,
          preview: preview,
          sourceName: source.name,
          onSubmitted: _clear,
        ),
      ),
    );
    if (mounted) setState(_load);
  }

  void _clear() {
    _destination.clear();
    _amount.clear();
    _beneficiary = null;
    _categoryId = null;
  }

  Future<void> _openWaiting(PaymentIntent intent) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) =>
            PaymentStatusScreen(payments: widget.payments, intentId: intent.id),
      ),
    );
    if (mounted) setState(_load);
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const gap = SizedBox(height: RangaSpacing.screen);
    final isTab = widget.beneficiary == null;
    final title = Text(
      'Send money',
      style: isTab
          ? text.headlineMedium?.copyWith(fontWeight: FontWeight.w700)
          : null,
    );
    if (_sources.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: title),
        body: const SafeArea(child: _NoSource()),
      );
    }
    final categories = widget.ledger.categories(LedgerAccountKind.expense);
    final beneficiary = _beneficiary;
    return Scaffold(
      appBar: AppBar(title: title),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(RangaSpacing.screen),
            children: [
              if (_waiting.isNotEmpty) ...[
                _WaitingCard(payments: _waiting, onOpen: _openWaiting),
                gap,
              ],
              TextFormField(
                controller: _destination,
                keyboardType: TextInputType.phone,
                textInputAction: TextInputAction.next,
                decoration: InputDecoration(
                  labelText: 'Destination number',
                  helperText: beneficiary?.displayName,
                  suffixIcon: IconButton(
                    tooltip: 'Choose a saved beneficiary',
                    icon: const Icon(Icons.people_outline),
                    onPressed: _chooseBeneficiary,
                  ),
                ),
                // A typed number is no longer the chosen beneficiary.
                onChanged: (value) {
                  if (beneficiary != null &&
                      value.trim() !=
                          formatDestination(beneficiary.identifier)) {
                    setState(() => _beneficiary = null);
                  }
                },
                validator: (value) =>
                    _beneficiary != null ||
                        normalizeRwandaPhone(value ?? '') != null
                    ? null
                    : 'Enter a Rwandan mobile number, such as 0788 123 456.',
              ),
              gap,
              TextFormField(
                controller: _amount,
                keyboardType: TextInputType.number,
                textInputAction: TextInputAction.done,
                decoration: InputDecoration(
                  labelText: 'Amount',
                  prefixText: '${_source.currency} ',
                ),
                validator: (value) {
                  final text = value?.trim() ?? '';
                  if (text.isEmpty) return 'Enter an amount.';
                  final amount = parseAmount(text, _source.currency);
                  if (amount == null) {
                    return 'Enter a valid amount in ${_source.currency}.';
                  }
                  return amount == 0 ? 'Enter an amount above zero.' : null;
                },
              ),
              gap,
              RangaDropdownField<String>(
                label: 'Category',
                value: _categoryId ?? categories.last.id,
                entries: {
                  for (final category in categories) category.id: category.name,
                },
                onSelected: (value) => setState(() => _categoryId = value),
              ),
              if (_sources.length > 1) ...[
                gap,
                RangaDropdownField<String>(
                  label: 'From',
                  value: _sourceId,
                  entries: {
                    for (final account in _sources) account.id: account.name,
                  },
                  icons: {
                    for (final account in _sources)
                      account.id: account.type.icon,
                  },
                  onSelected: (value) {
                    if (value != null) setState(() => _sourceId = value);
                  },
                ),
              ],
              const SizedBox(height: RangaSpacing.screen * 1.5),
              FilledButton(onPressed: _continue, child: const Text('Continue')),
            ],
          ),
        ),
      ),
    );
  }
}

class _NoSource extends StatelessWidget {
  const _NoSource();

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.smartphone_outlined,
              size: 48,
              color: RangaColors.primary,
            ),
            const SizedBox(height: RangaSpacing.screen),
            Text(
              'Add an MTN MoMo wallet first',
              style: text.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: RangaSpacing.base),
            const Text(
              'Ranga sends money from an MTN MoMo wallet in RWF. Add one from '
              'Home.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _WaitingCard extends StatelessWidget {
  const _WaitingCard({required this.payments, required this.onOpen});

  final List<PaymentIntent> payments;
  final ValueChanged<PaymentIntent> onOpen;

  @override
  Widget build(BuildContext context) {
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (index, payment) in payments.indexed) ...[
            if (index > 0) const Divider(),
            ListTile(
              leading: const Icon(
                Icons.hourglass_empty,
                color: RangaColors.primary,
              ),
              title: Text(
                'Waiting: ${formatMoney(payment.amountMinor, payment.currency)}',
              ),
              subtitle: Text(
                payment.recipientName ??
                    formatDestination(payment.destinationIdentifier),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => onOpen(payment),
            ),
          ],
        ],
      ),
    );
  }
}
