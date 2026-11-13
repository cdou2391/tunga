import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show RangaBackButton;
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/ranga_theme.dart';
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
    final sectionStyle = RangaText.sectionTitle;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(title, style: RangaText.screenTitle),
      ),
      body: SafeArea(
        child: !_hasAny
            ? _EmptyState(onAdd: _openForm)
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.gutter,
                  RangaSpacing.base,
                  RangaSpacing.gutter,
                  RangaSpacing.screen,
                ),
                children: [
                  TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search',
                      fillColor: RangaColors.card,
                      prefixIcon: Icon(
                        Icons.search,
                        color: RangaColors.secondaryText,
                      ),
                    ),
                    onChanged: (_) => _reload(),
                  ),
                  if (_recent.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.screen + 4),
                    Text(
                      'RECENT',
                      semanticsLabel: 'Recent',
                      style: RangaText.overline,
                    ),
                    const SizedBox(height: RangaSpacing.base + 4),
                    _RecentRow(beneficiaries: _recent, onTap: _tap),
                  ],
                  const SizedBox(height: RangaSpacing.screen + 4),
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
                          foregroundColor: RangaColors.primary,
                          textStyle: RangaText.body,
                          minimumSize: const Size(0, RangaSpacing.tapTarget),
                          padding: const EdgeInsets.only(
                            left: RangaSpacing.base,
                          ),
                        ),
                        icon: const Icon(Icons.add, size: 20),
                        label: const Text('Add'),
                      ),
                    ],
                  ),
                  const SizedBox(height: RangaSpacing.fine),
                  if (_active.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: RangaSpacing.base,
                      ),
                      child: Text(
                        _search.text.trim().isEmpty
                            ? 'All of your beneficiaries are archived.'
                            : 'No beneficiaries match your search.',
                        style: RangaText.bodySmall,
                      ),
                    )
                  else
                    _BeneficiaryCard(beneficiaries: _active, onTap: _tap),
                  if (!widget.isPicking && _archived.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.base),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: RangaColors.secondaryText,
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
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.people_outline, size: 48, color: RangaColors.primary),
            const SizedBox(height: RangaSpacing.screen),
            Text(
              'No beneficiaries yet',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: RangaSpacing.screen),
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
                borderRadius: BorderRadius.circular(RangaSpacing.cardRadius),
                onTap: () => onTap(beneficiary),
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: const EdgeInsets.all(RangaSpacing.fine),
                    child: Column(
                      children: [
                        Container(
                          width: 52,
                          height: 52,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: RangaColors.raised,
                            shape: BoxShape.circle,
                            border: Border.all(color: RangaColors.border),
                          ),
                          child: Text(
                            initialsOf(beneficiary.displayName),
                            style: RangaText.initials,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          beneficiary.displayName.split(' ').first,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: RangaText.caption.copyWith(
                            color: RangaColors.softText,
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
          Divider(color: RangaColors.border),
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
                        color: RangaColors.iconTint,
                        border: Border.all(color: RangaColors.border),
                        borderRadius: BorderRadius.circular(
                          RangaSpacing.smallRadius,
                        ),
                      ),
                      child: Icon(
                        beneficiary.partyType == PartyType.business
                            ? Icons.storefront_outlined
                            : Icons.person_outline,
                        size: 20,
                        color: RangaColors.softText,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            beneficiary.displayName,
                            style: RangaText.body.copyWith(fontSize: 16),
                          ),
                          Text(
                            beneficiary.summaryLabel,
                            style: RangaText.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    if (onRestore == null)
                      Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: RangaColors.tertiaryText,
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
