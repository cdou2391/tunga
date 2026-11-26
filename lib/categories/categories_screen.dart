import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/tunga_theme.dart';
import '../widgets/dashed_outline.dart';
import 'category_form_screen.dart';
import 'category_icons.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key, required this.ledger});
  final Ledger ledger;

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  bool _showArchived = false;

  Future<void> _edit(LedgerAccountKind kind, [LedgerCategory? category]) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => CategoryFormScreen(
          ledger: widget.ledger,
          kind: kind,
          categoryId: category?.id,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Widget _list(LedgerAccountKind kind) {
    final all = widget.ledger.categories(kind, includeArchived: true);
    final active = all.where((c) => !c.isArchived);
    final archived = all.where((c) => c.isArchived).toList();
    Widget row(LedgerCategory category) => Column(
      children: [
        Divider(color: TungaColors.border),
        _CategoryRow(
          category: category,
          onTap: category.isProtected ? null : () => _edit(kind, category),
        ),
      ],
    );
    return ListView(
      padding: const EdgeInsets.fromLTRB(
        TungaSpacing.gutter,
        TungaSpacing.screen,
        TungaSpacing.gutter,
        TungaSpacing.screen,
      ),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: TungaSpacing.base,
          children: [
            Text(
              kind == LedgerAccountKind.expense
                  ? 'Expense categories'
                  : 'Income categories',
              style: TungaText.sectionTitle,
            ),
            TextButton.icon(
              onPressed: () => _edit(kind),
              style: TextButton.styleFrom(
                foregroundColor: TungaColors.primary,
                textStyle: TungaText.body,
                minimumSize: const Size(0, TungaSpacing.tapTarget),
                padding: const EdgeInsets.only(left: TungaSpacing.base),
              ),
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Add category'),
            ),
          ],
        ),
        const SizedBox(height: TungaSpacing.base),
        // The protected one, Uncategorized, comes last.
        ...active.where((c) => !c.isProtected).map(row),
        ...active.where((c) => c.isProtected).map(row),
        if (archived.isNotEmpty) ...[
          Divider(color: TungaColors.border),
          const SizedBox(height: TungaSpacing.base),
          TextButton.icon(
            style: TextButton.styleFrom(
              foregroundColor: TungaColors.secondaryText,
              textStyle: TungaText.body,
            ),
            onPressed: () => setState(() => _showArchived = !_showArchived),
            icon: Icon(_showArchived ? Icons.expand_less : Icons.expand_more),
            label: Text(
              '${_showArchived ? 'Hide' : 'Show'} archived categories (${archived.length})',
            ),
          ),
          if (_showArchived) ...archived.map(row),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    child: Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Categories', style: TungaText.screenTitle),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(TungaSpacing.touchTarget + 18),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              TungaSpacing.gutter,
              TungaSpacing.base,
              TungaSpacing.gutter,
              TungaSpacing.base,
            ),
            // A surface track with the open kind on a lighter segment.
            child: Container(
              padding: const EdgeInsets.all(1),
              decoration: BoxDecoration(
                color: TungaColors.card,
                borderRadius: BorderRadius.circular(TungaSpacing.tapTarget / 2),
                border: Border.all(color: TungaColors.border),
              ),
              child: TabBar(
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                // The tab answers at 48dp; its segment shows a little inside.
                indicatorPadding: const EdgeInsets.all(2),
                indicator: BoxDecoration(
                  color: TungaColors.segmentSelected,
                  border: Border.all(color: TungaColors.primary),
                  borderRadius: BorderRadius.circular(
                    TungaSpacing.tapTarget / 2,
                  ),
                ),
                labelColor: TungaColors.text,
                unselectedLabelColor: TungaColors.secondaryText,
                labelStyle: TungaText.chip.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                unselectedLabelStyle: TungaText.chip,
                tabs: const [
                  Tab(height: TungaSpacing.touchTarget, text: 'Expenses'),
                  Tab(height: TungaSpacing.touchTarget, text: 'Income'),
                ],
              ),
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: TabBarView(
          children: [
            _list(LedgerAccountKind.expense),
            _list(LedgerAccountKind.income),
          ],
        ),
      ),
    ),
  );
}

/// A category as a flat row: its icon tile, name and a chevron. The protected
/// one has a dashed tile and a lock instead, as it can't be changed.
class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, required this.onTap});

  final LedgerCategory category;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
      categoryIcon(category.id, iconKey: category.iconKey),
      size: 20,
      color: category.isProtected
          ? TungaColors.secondaryText
          : TungaColors.primary,
    );
    final tile = category.isProtected
        ? DashedOutline(
            color: TungaColors.tertiaryText,
            radius: TungaSpacing.smallRadius,
            child: SizedBox.square(dimension: 40, child: icon),
          )
        : Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: TungaColors.iconTint,
              border: Border.all(color: TungaColors.border),
              borderRadius: BorderRadius.circular(TungaSpacing.smallRadius),
            ),
            child: icon,
          );
    final note = category.isProtected
        ? 'Used when no category is chosen'
        : category.isArchived
        ? 'Archived'
        : null;
    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base),
          child: Row(
            children: [
              tile,
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      category.name,
                      style: TungaText.body.copyWith(fontSize: 16),
                    ),
                    if (note != null) Text(note, style: TungaText.caption),
                  ],
                ),
              ),
              Icon(
                category.isProtected ? Icons.lock_outline : Icons.chevron_right,
                size: 20,
                color: TungaColors.tertiaryText,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
