import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/tunga_theme.dart';
import 'beneficiary_detail_screen.dart';
import 'beneficiary_form_screen.dart';
import 'beneficiary_types.dart';
import 'destination_picker.dart';

/// The saved beneficiaries, searchable, with the most recently paid first.
///
/// With [isPicking], tapping one returns it to the screen that opened this.
class BeneficiariesScreen extends StatefulWidget {
  const BeneficiariesScreen({
    super.key,
    required this.ledger,
    this.isPicking = false,
    this.payments,
  });

  final Ledger ledger;
  final bool isPicking;

  /// Lets a beneficiary's details send money.
  final PaymentOrchestrator? payments;

  @override
  State<BeneficiariesScreen> createState() => _BeneficiariesScreenState();
}

class _BeneficiariesScreenState extends State<BeneficiariesScreen> {
  final _search = TextEditingController();
  List<Beneficiary> _active = const [];
  List<Beneficiary> _recent = const [];
  List<Beneficiary> _archived = const [];
  bool _hasAny = false;
  bool _showArchived = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _load() {
    final book = widget.ledger.beneficiaries;
    _active = book.active(search: _search.text);
    _recent = _search.text.trim().isEmpty ? book.recent() : const [];
    _archived = book.archived();
    _hasAny = book.active().isNotEmpty || _archived.isNotEmpty;
    if (_archived.isEmpty) _showArchived = false;
  }

  void _reload() => setState(_load);

  Future<void> _push(Widget screen) async {
    await Navigator.of(context)
        .push<Object?>(MaterialPageRoute(builder: (_) => screen));
    if (mounted) _reload();
  }

  void _openForm() => _push(BeneficiaryFormScreen(ledger: widget.ledger));

  Future<void> _tap(Beneficiary beneficiary) async {
    if (widget.isPicking) {
      final chosen = await chooseDestination(context, beneficiary);
      if (chosen != null && mounted) Navigator.of(context).pop(chosen);
    } else {
      _push(
        BeneficiaryDetailScreen(
          ledger: widget.ledger,
          beneficiaryId: beneficiary.id,
          payments: widget.payments,
        ),
      );
    }
  }

  void _restore(Beneficiary beneficiary) {
    try {
      widget.ledger.beneficiaries
        ..restore(beneficiary.id)
        ..linkTransactions(beneficiary.id);
      _reload();
    } on BeneficiaryException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isPicking ? 'Choose beneficiary' : 'Beneficiaries';
    final sectionStyle = TungaText.sectionTitle;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(title, style: TungaText.screenTitle),
      ),
      body: SafeArea(
        child: !_hasAny
            ? _EmptyState(onAdd: _openForm)
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  TungaSpacing.gutter,
                  TungaSpacing.base,
                  TungaSpacing.gutter,
                  TungaSpacing.screen,
                ),
                children: [
                  TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search',
                      fillColor: TungaColors.card,
                      prefixIcon: Icon(
                        Icons.search,
                        color: TungaColors.secondaryText,
                      ),
                    ),
                    onChanged: (_) => _reload(),
                  ),
                  if (_recent.isNotEmpty) ...[
                    const SizedBox(height: TungaSpacing.screen + 4),
                    Text(
                      'RECENT',
                      semanticsLabel: 'Recent',
                      style: TungaText.overline,
                    ),
                    const SizedBox(height: TungaSpacing.base + 4),
                    _RecentRow(beneficiaries: _recent, onTap: _tap),
                  ],
                  const SizedBox(height: TungaSpacing.screen + 4),
                  // Wraps onto two lines rather than overflowing at large text.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Semantics(
                        header: true,
                        child: Text('All beneficiaries', style: sectionStyle),
                      ),
                      TextButton.icon(
                        onPressed: _openForm,
                        style: TextButton.styleFrom(
                          foregroundColor: TungaColors.primary,
                          textStyle: TungaText.body,
                          minimumSize: const Size(0, TungaSpacing.tapTarget),
                          padding: const EdgeInsets.only(
                            left: TungaSpacing.base,
                          ),
                        ),
                        icon: const Icon(Icons.add, size: 20),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: TungaSpacing.fine),
                  if (_active.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: TungaSpacing.base,
                      ),
                      child: Text(
                        _search.text.trim().isEmpty
                            ? 'All of your beneficiaries are archived.'
                            : 'No beneficiaries match your search.',
                        style: TungaText.bodySmall,
                      ),
                    )
                  else
                    _BeneficiaryCard(beneficiaries: _active, onTap: _tap),
                  if (!widget.isPicking && _archived.isNotEmpty) ...[
                    const SizedBox(height: TungaSpacing.base),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: TungaColors.secondaryText,
                        ),
                        onPressed: () =>
                            setState(() => _showArchived = !_showArchived),
                        child: Text(
                          _showArchived
                              ? 'Hide archived'
                              : 'Show archived (${_archived.length})',
                        ),
                      ),
                    ),
                    if (_showArchived)
                      _BeneficiaryCard(
                        beneficiaries: _archived,
                        onTap: _tap,
                        onRestore: _restore,
                      ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(TungaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.people_outline, size: 48, color: TungaColors.primary),
            const SizedBox(height: TungaSpacing.screen),
            Text(
              'No beneficiaries yet',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: TungaSpacing.screen),
            FilledButton(
              onPressed: onAdd,
              child: const Text('Add your first beneficiary'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Recent beneficiaries as circles with their initials, scrolling sideways.
class _RecentRow extends StatelessWidget {
  const _RecentRow({required this.beneficiaries, required this.onTap});

  final List<Beneficiary> beneficiaries;
  final ValueChanged<Beneficiary> onTap;

  @override
  Widget build(BuildContext context) {
    // Grows with the text, so a name keeps its room at large sizes.
    final width = MediaQuery.textScalerOf(context).scale(72);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final beneficiary in beneficiaries)
            Semantics(
              button: true,
              label:
                  '${beneficiary.displayName}, '
                  '${beneficiary.destinationLabel}',
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
                onTap: () => onTap(beneficiary),
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: const EdgeInsets.all(TungaSpacing.fine),
                    child: Column(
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
                            initialsOf(beneficiary.displayName),
                            style: TungaText.initials,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          beneficiary.displayName.split(' ').first,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TungaText.caption.copyWith(
                            color: TungaColors.softText,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BeneficiaryCard extends StatelessWidget {
  const _BeneficiaryCard({
    required this.beneficiaries,
    this.onTap,
    this.onRestore,
  });

  final List<Beneficiary> beneficiaries;
  final ValueChanged<Beneficiary>? onTap;
  final ValueChanged<Beneficiary>? onRestore;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final beneficiary in beneficiaries) ...[
          Divider(color: TungaColors.border),
          InkWell(
            onTap: onTap == null ? null : () => onTap!(beneficiary),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 64),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 10),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: TungaColors.iconTint,
                        border: Border.all(color: TungaColors.border),
                        borderRadius: BorderRadius.circular(
                          TungaSpacing.smallRadius,
                        ),
                      ),
                      child: Icon(
                        beneficiary.partyType == PartyType.business
                            ? Icons.storefront_outlined
                            : Icons.person_outline,
                        size: 20,
                        color: TungaColors.softText,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            beneficiary.displayName,
                            style: TungaText.body.copyWith(fontSize: 16),
                          ),
                          Text(
                            beneficiary.summaryLabel,
                            style: TungaText.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (onRestore == null)
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: TungaColors.tertiaryText,
                      )
                    else
                      TextButton(
                        onPressed: () => onRestore!(beneficiary),
                        child: const Text('Restore'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
