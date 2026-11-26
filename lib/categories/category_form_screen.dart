import 'package:flutter/material.dart';

import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/tunga_theme.dart';
import 'category_icons.dart';

class CategoryFormScreen extends StatefulWidget {
  const CategoryFormScreen({
    super.key,
    required this.ledger,
    required this.kind,
    this.categoryId,
  });
  final Ledger ledger;
  final LedgerAccountKind kind;
  final String? categoryId;

  @override
  State<CategoryFormScreen> createState() => _CategoryFormScreenState();
}

class _CategoryFormScreenState extends State<CategoryFormScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  String _iconKey = 'category';
  LedgerCategory? _category;
  String? _error;

  @override
  void initState() {
    super.initState();
    final id = widget.categoryId;
    if (id != null) {
      _category = widget.ledger.category(id);
      _name.text = _category!.name;
      _iconKey = _category!.iconKey;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() {
    if (!_form.currentState!.validate()) return;
    try {
      final id = widget.categoryId;
      if (id == null) {
        widget.ledger.createCategory(
          name: _name.text,
          kind: widget.kind,
          iconKey: _iconKey,
        );
      } else {
        widget.ledger.updateCategory(
          categoryId: id,
          name: _name.text,
          iconKey: _iconKey,
        );
      }
      Navigator.of(context).pop();
    } on LedgerException catch (error) {
      setState(() => _error = error.message);
    }
  }

  Future<void> _archiveOrRestore() async {
    final category = _category!;
    if (!category.isArchived) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Archive category?'),
          content: Text(
            '“${category.name}” will be hidden from new selections. '
            'Existing transactions and saved payments will keep it.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Archive'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    try {
      if (category.isArchived) {
        widget.ledger.restoreCategory(category.id);
      } else {
        widget.ledger.archiveCategory(category.id);
      }
      if (mounted) Navigator.of(context).pop();
    } on LedgerException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(_category == null ? 'Add category' : 'Edit category'),
    ),
    body: SafeArea(
      child: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(TungaSpacing.screen),
          children: [
            Text(
              widget.kind == LedgerAccountKind.expense ? 'Expense' : 'Income',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: TungaSpacing.screen),
            TextFormField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Category name'),
              validator: (value) => value == null || value.trim().isEmpty
                  ? 'Enter a category name.'
                  : null,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
            ),
            const SizedBox(height: TungaSpacing.screen),
            Text(
              'Choose an icon',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: TungaSpacing.base),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final entry in categoryIcons.entries)
                  ChoiceChip(
                    showCheckmark: false,
                    selected: _iconKey == entry.key,
                    selectedColor: TungaColors.primary.withValues(alpha: 0.15),
                    side: BorderSide(
                      color: _iconKey == entry.key
                          ? TungaColors.primary
                          : TungaColors.border,
                    ),
                    labelStyle: TextStyle(
                      color: _iconKey == entry.key
                          ? TungaColors.primary
                          : TungaColors.text,
                    ),
                    avatar: Icon(entry.value.$2, color: TungaColors.primary),
                    label: Text(entry.value.$1),
                    onSelected: (_) => setState(() => _iconKey = entry.key),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: TungaSpacing.base),
              Semantics(
                liveRegion: true,
                child: Text(
                  _error!,
                  style: TextStyle(color: TungaColors.error),
                ),
              ),
            ],
            const SizedBox(height: TungaSpacing.screen),
            FilledButton(onPressed: _save, child: const Text('Save category')),
            if (_category != null) ...[
              const SizedBox(height: TungaSpacing.base),
              TextButton.icon(
                onPressed: _archiveOrRestore,
                icon: Icon(
                  _category!.isArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                ),
                label: Text(
                  _category!.isArchived
                      ? 'Restore category'
                      : 'Archive category',
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
