import 'package:flutter/material.dart';

import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/ranga_theme.dart';
import 'beneficiary_detail_screen.dart';
import 'beneficiary_form_screen.dart';
import 'beneficiary_types.dart';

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

  void _tap(Beneficiary beneficiary) {
    if (widget.isPicking) {
      Navigator.of(context).pop(beneficiary);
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
      widget.ledger.beneficiaries.restore(beneficiary.id);
      _reload();
    } on BeneficiaryException catch (error) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final title = widget.isPicking ? 'Choose beneficiary' : 'Beneficiaries';
    final sectionStyle = text.titleMedium?.copyWith(
      fontWeight: FontWeight.w700,
    );
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: !_hasAny
            ? _EmptyState(onAdd: _openForm)
            : ListView(
                padding: const EdgeInsets.all(RangaSpacing.screen),
                children: [
                  TextField(
                    controller: _search,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      labelText: 'Search',
                      prefixIcon: Icon(Icons.search),
                    ),
                    onChanged: (_) => _reload(),
                  ),
                  if (_recent.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.screen),
                    Text('Recent', style: sectionStyle),
                    const SizedBox(height: RangaSpacing.base),
                    _RecentRow(beneficiaries: _recent, onTap: _tap),
                  ],
                  const SizedBox(height: RangaSpacing.screen),
                  // Wraps onto two lines rather than overflowing at large text.
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('All beneficiaries', style: sectionStyle),
                      TextButton.icon(
                        onPressed: _openForm,
                        iconAlignment: IconAlignment.end,
                        icon: const Icon(Icons.add),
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
                        style: text.bodyMedium?.copyWith(
                          color: RangaColors.secondaryText,
                        ),
                      ),
                    )
                  else
                    _BeneficiaryCard(beneficiaries: _active, onTap: _tap),
                  if (!widget.isPicking && _archived.isNotEmpty) ...[
                    const SizedBox(height: RangaSpacing.base),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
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
            const Icon(
              Icons.people_outline,
              size: 48,
              color: RangaColors.primary,
            ),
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
    final text = Theme.of(context).textTheme;
    // Grows with the text, so a name keeps its room at large sizes.
    final width = MediaQuery.textScalerOf(context).scale(76);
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
                        CircleAvatar(
                          radius: 28,
                          backgroundColor: RangaColors.iconTint,
                          child: Text(
                            beneficiary.initials,
                            style: text.titleMedium?.copyWith(
                              color: RangaColors.primary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: RangaSpacing.fine),
                        Text(
                          beneficiary.displayName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: text.bodySmall,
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
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (final (index, beneficiary) in beneficiaries.indexed) ...[
            if (index > 0) const Divider(),
            ListTile(
              leading: Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: RangaColors.iconTint,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  beneficiary.partyType == PartyType.business
                      ? Icons.storefront_outlined
                      : Icons.person_outline,
                  color: RangaColors.primary,
                ),
              ),
              title: Text(
                beneficiary.displayName,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              subtitle: Text(beneficiary.destinationLabel),
              onTap: onTap == null ? null : () => onTap!(beneficiary),
              trailing: onRestore == null
                  ? null
                  : TextButton(
                      onPressed: () => onRestore!(beneficiary),
                      child: const Text('Restore'),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}
