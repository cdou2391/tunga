import 'package:flutter/material.dart';

import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../planned/due_dates.dart';
import '../theme/ranga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/ranga_dropdown_field.dart';
import 'goal_types.dart';
import 'goal_widgets.dart';

/// Adds a savings goal, or edits [goal].
class GoalFormScreen extends StatefulWidget {
  const GoalFormScreen({
    super.key,
    required this.ledger,
    this.goal,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final Goal? goal;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  @override
  State<GoalFormScreen> createState() => _GoalFormScreenState();
}

class _GoalFormScreenState extends State<GoalFormScreen> with HidesAmounts {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.goal?.name);
  final _target = TextEditingController();
  final _currencyMenu = MenuController();
  late String _currency = widget.goal?.currency ?? 'RWF';
  late DateTime? _targetOn = widget.goal?.targetOn;
  late final bool _currencyFixed;
  bool _filled = false;
  bool _saving = false;

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    final goal = widget.goal;
    _currencyFixed = goal != null && widget.ledger.goals.hasHistory(goal.id);
  }

  /// The target is only filled in once amounts are known to show.
  @override
  Future<void> readPrivacy() async {
    await super.readPrivacy();
    final goal = widget.goal;
    if (!mounted || goal == null || isHidden || _filled) return;
    _filled = true;
    if (_target.text.isEmpty) {
      _target.text = formatAmount(goal.targetMinor, goal.currency);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final goal = widget.goal;
    final text = _target.text.trim();
    try {
      final target = text.isEmpty
          ? goal!.targetMinor
          : parseAmount(text, _currency)!;
      if (goal == null) {
        widget.ledger.goals.create(
          name: _name.text,
          targetMinor: target,
          currency: _currency,
          targetOn: _targetOn,
        );
      } else {
        widget.ledger.goals.update(
          id: goal.id,
          name: _name.text,
          targetMinor: target,
          currency: _currency,
          targetOn: _targetOn,
        );
      }
      Navigator.of(context).pop();
    } on GoalException catch (error) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: RangaSpacing.screen);
    final isEditing = widget.goal != null;
    // Hidden, the target isn't filled in, so leaving it empty keeps it. A new
    // currency needs a new amount.
    final keepsTarget =
        isEditing && isHidden && _currency == widget.goal!.currency;
    final today = rwandaToday(widget.now());
    return MenuBackGuard(
      menus: [_currencyMenu],
      child: Scaffold(
        appBar: AppBar(title: Text(isEditing ? 'Edit goal' : 'New goal')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(RangaSpacing.screen),
              children: [
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Fill this in.'
                      : null,
                ),
                if (!_currencyFixed) ...[
                  gap,
                  RangaDropdownField<String>(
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
                  label: 'Target',
                  controller: _target,
                  currency: _currency,
                  required: !keepsTarget,
                  helperText: keepsTarget ? 'Leave empty to keep it' : null,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('By a date'),
                  value: _targetOn != null,
                  onChanged: (dated) => setState(
                    () => _targetOn = dated
                        ? today.add(const Duration(days: 180))
                        : null,
                  ),
                ),
                if (_targetOn case final date?)
                  DateField(
                    label: 'Date',
                    value: date,
                    now: widget.now(),
                    firstDate: date.isBefore(today) ? date : today,
                    lastDate: today.add(const Duration(days: 365 * 40)),
                    onChanged: (value) =>
                        setState(() => _targetOn = dayOf(value)),
                  ),
                const SizedBox(height: RangaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(isEditing ? 'Save changes' : 'Add goal'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
