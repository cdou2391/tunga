import 'package:flutter/material.dart';

import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../goals/goal_widgets.dart' show HidesAmounts;
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/tunga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/tunga_dropdown_field.dart';
import 'budget_types.dart';
import 'budget_widgets.dart';

/// Creates a budget, or edits [budgetId] from the current cycle on.
class BudgetFormScreen extends StatefulWidget {
  const BudgetFormScreen({
    super.key,
    required this.ledger,
    this.budgetId,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.initialCategory,
    this.initialLimitMinor,
    this.initialCurrency,
  });

  final Ledger ledger;
  final String? budgetId;
  final BalancePrivacyStore privacyStore;

  /// For a new budget from spending found in the records: its category,
  /// named after it, and a limit to start from.
  final ({String id, String name})? initialCategory;
  final int? initialLimitMinor;
  final String? initialCurrency;

  @override
  State<BudgetFormScreen> createState() => _BudgetFormScreenState();
}

class _BudgetFormScreenState extends State<BudgetFormScreen> with HidesAmounts {
  final _formKey = GlobalKey<FormState>();
  final _currencyMenu = MenuController();
  late final Budget? _budget = widget.budgetId == null
      ? null
      : widget.ledger.budgets.budget(widget.budgetId!);
  late final _name = TextEditingController(
    text: _budget?.name ?? widget.initialCategory?.name,
  );
  final _limit = TextEditingController();
  late String _currency =
      _budget?.currency ??
      widget.initialCurrency ??
      widget.ledger.reportingCurrency;
  late BudgetKind _kind = _budget?.kind ?? BudgetKind.discretionary;
  late final Set<String> _categories = {
    ...?_budget?.categoryIds,
    ?widget.initialCategory?.id,
  };

  /// Categories chosen from another budget, to move from it.
  final Set<String> _moving = {};
  bool _repeats = true;
  bool _filled = false;
  bool _saving = false;

  /// The categories that can be chosen, read once.
  late final List<LedgerCategory> _choices = widget.ledger.budgets
      .budgetableCategories();

  /// Each category in another budget this cycle, and that budget's name.
  late final Map<String, String> _takenBy = {
    for (final budget in widget.ledger.budgets.budgets())
      if (budget.id != widget.budgetId)
        for (final category in budget.categoryIds) category: budget.name,
  };

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  /// The limit is only filled in once amounts are known to show.
  @override
  Future<void> readPrivacy() async {
    await super.readPrivacy();
    final budget = _budget;
    final start = budget?.amountMinor ?? widget.initialLimitMinor;
    if (!mounted || start == null || isHidden || _filled) return;
    _filled = true;
    if (_limit.text.isEmpty) {
      _limit.text = formatAmount(start, _currency);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _limit.dispose();
    super.dispose();
  }

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _toggle(String categoryId, String name, bool selected) async {
    if (!selected) {
      setState(() {
        _categories.remove(categoryId);
        _moving.remove(categoryId);
      });
      return;
    }
    final other = _takenBy[categoryId];
    if (other != null) {
      final move = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text('Move $name to this budget?'),
          content: Text(
            "It's in $other. A category is in one budget at a time, so it "
            'leaves $other from this cycle on.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Move'),
            ),
          ],
        ),
      );
      if (move != true || !mounted) return;
      _moving.add(categoryId);
    }
    setState(() => _categories.add(categoryId));
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (_categories.isEmpty) {
      _tell('Choose at least one category.');
      return;
    }
    setState(() => _saving = true);
    final budgets = widget.ledger.budgets;
    final budget = _budget;
    final text = _limit.text.trim();
    final move = _moving.isNotEmpty;
    try {
      if (budget == null) {
        budgets.create(
          name: _name.text,
          currency: _currency,
          amountMinor: parseAmount(text, _currency)!,
          categoryIds: _categories.toList(),
          kind: _kind,
          repeats: _repeats,
          move: move,
        );
      } else {
        widget.ledger.atomically(() {
          budgets.rename(budget.id, _name.text);
          budgets.setKind(budget.id, _kind);
          if (!_sameCategories(budget)) {
            budgets.setCategories(budget.id, _categories.toList(), move: move);
          }
          if (text.isNotEmpty) {
            final amount = parseAmount(text, _currency)!;
            if (amount != budget.amountMinor) {
              budgets.setAmount(budget.id, amount);
            }
          }
        });
      }
      Navigator.of(context).pop();
    } on BudgetException catch (error) {
      setState(() => _saving = false);
      _tell(error.message);
    }
  }

  bool _sameCategories(Budget budget) =>
      _categories.length == budget.categoryIds.length &&
      _categories.containsAll(budget.categoryIds);

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: TungaSpacing.screen);
    final isEditing = _budget != null;
    // Hidden, the limit isn't filled in, so leaving it empty keeps it.
    final keepsLimit = isEditing && isHidden;
    final categories = _choices;
    return MenuBackGuard(
      menus: [_currencyMenu],
      child: Scaffold(
        appBar: AppBar(title: Text(isEditing ? 'Edit budget' : 'New budget')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Fill this in.'
                      : null,
                ),
                if (!isEditing) ...[
                  gap,
                  TungaDropdownField<String>(
                    label: 'Currency',
                    menuController: _currencyMenu,
                    value: _currency,
                    entries: {
                      for (final currency in supportedCurrencies)
                        currency.code: '${currency.code} · ${currency.name}',
                    },
                    onSelected: (value) {
                      if (value != null) setState(() => _currency = value);
                    },
                  ),
                ],
                gap,
                AmountField(
                  label: isEditing ? 'Usual limit' : 'Limit each cycle',
                  controller: _limit,
                  currency: _currency,
                  required: !keepsLimit,
                  helperText: keepsLimit
                      ? 'Leave empty to keep it'
                      : isEditing
                      ? 'From this cycle on; earlier cycles keep theirs'
                      : null,
                ),
                gap,
                const BudgetSectionLabel('Kind'),
                SegmentedButton<BudgetKind>(
                  segments: [
                    for (final kind in BudgetKind.values)
                      ButtonSegment(value: kind, label: Text(kindLabel(kind))),
                  ],
                  selected: {_kind},
                  showSelectedIcon: false,
                  onSelectionChanged: (selected) =>
                      setState(() => _kind = selected.single),
                ),
                const SizedBox(height: TungaSpacing.base),
                Text(
                  _kind == BudgetKind.essential
                      ? 'Spending you need, such as food or rent. What\'s left '
                            'of it will be set aside when tunga works out what\'s '
                            'safe to spend.'
                      : 'Spending you choose. Its limit guides you, and '
                            "nothing is set aside for what's left.",
                  style: TungaText.bodySmall,
                ),
                gap,
                const BudgetSectionLabel('Categories'),
                Text(
                  isEditing
                      ? 'One limit for all of them. Changes apply from this '
                            'cycle on.'
                      : 'One limit for all of them.',
                  style: TungaText.bodySmall,
                ),
                const SizedBox(height: TungaSpacing.base),
                Wrap(
                  spacing: TungaSpacing.base,
                  runSpacing: TungaSpacing.base,
                  children: [
                    for (final category in categories)
                      FilterChip(
                        key: ValueKey('category-${category.id}'),
                        label: Text(
                          _takenBy[category.id] != null &&
                                  !_categories.contains(category.id)
                              ? '${category.name} · in ${_takenBy[category.id]}'
                              : category.name,
                        ),
                        selected: _categories.contains(category.id),
                        onSelected: (selected) =>
                            _toggle(category.id, category.name, selected),
                      ),
                  ],
                ),
                if (!isEditing) ...[
                  gap,
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Repeat every cycle'),
                    subtitle: Text(
                      _repeats ? 'Until you stop it' : 'This cycle only',
                      style: TungaText.bodySmall,
                    ),
                    value: _repeats,
                    onChanged: (value) => setState(() => _repeats = value),
                  ),
                ],
                const SizedBox(height: TungaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(isEditing ? 'Save changes' : 'Create budget'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
