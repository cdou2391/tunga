import 'package:flutter/material.dart';

import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/ranga_theme.dart';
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
    Widget row(LedgerCategory category) => Card(
      margin: const EdgeInsets.only(bottom: RangaSpacing.base),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        leading: Icon(
          categoryIcon(category.id, iconKey: category.iconKey),
          color: RangaColors.primary,
        ),
        title: Text(category.name),
        subtitle: category.isProtected
            ? const Text('Used when no category is chosen')
            : category.isArchived
            ? const Text('Archived')
            : null,
        trailing: Icon(
          category.isProtected ? Icons.lock_outline : Icons.chevron_right,
        ),
        onTap: category.isProtected ? null : () => _edit(kind, category),
      ),
    );
    return ListView(
      padding: const EdgeInsets.all(RangaSpacing.screen),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: RangaSpacing.base,
          children: [
            Text(
              kind == LedgerAccountKind.expense
                  ? 'Expense categories'
                  : 'Income categories',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            TextButton.icon(
              onPressed: () => _edit(kind),
              icon: const Icon(Icons.add),
              label: const Text('Add category'),
            ),
          ],
        ),
        const SizedBox(height: RangaSpacing.base),
        ...active.map(row),
        if (archived.isNotEmpty) ...[
          const SizedBox(height: RangaSpacing.base),
          TextButton.icon(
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
        title: const Text('Categories'),
        bottom: const TabBar(
          tabs: [
            Tab(text: 'Expenses'),
            Tab(text: 'Income'),
          ],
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
