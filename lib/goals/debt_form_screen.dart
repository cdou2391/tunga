import 'package:flutter/material.dart';

import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../planned/due_dates.dart';
import '../theme/tunga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/tunga_dropdown_field.dart';
import 'debt_types.dart';
import 'goal_book.dart' show DebtGoals;
import 'goal_types.dart';
import 'goal_widgets.dart';

/// Adds a goal of paying off loans, or edits [progress].
class DebtFormScreen extends StatefulWidget {
  const DebtFormScreen({
    super.key,
    required this.ledger,
    this.progress,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final DebtProgress? progress;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  @override
  State<DebtFormScreen> createState() => _DebtFormScreenState();
}

class _DebtFormScreenState extends State<DebtFormScreen> with HidesAmounts {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.progress?.goal.name);
  final _extra = TextEditingController();
  final _currencyMenu = MenuController();
  late final Set<String> _chosen = {
    for (final link in widget.progress?.loans ?? const <DebtLoan>[])
      link.loan.id,
  };
  late DateTime? _targetOn = widget.progress?.goal.targetOn;
  late String? _extraCurrency = widget.progress?.goal.extraCurrency;
  List<Loan> _loans = const [];
  Set<String> _elsewhere = const {};
  bool _filled = false;
  bool _saving = false;

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  /// A completed goal's loans only change once it's reopened.
  bool get _loansFixed => widget.progress?.goal.status == GoalStatus.completed;

  @override
  void initState() {
    super.initState();
    final current = [
      for (final link in widget.progress?.loans ?? const <DebtLoan>[])
        link.loan,
    ];
    final ids = {for (final loan in current) loan.id};
    final goals = widget.ledger.goals;
    _loans = [
      ...current,
      for (final loan in goals.loansToRepay())
        if (!ids.contains(loan.id)) loan,
    ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    _elsewhere = goals.loansInGoals().keys.toSet().difference(ids);
  }

  /// The extra amount is only filled in once amounts are known to show.
  @override
  Future<void> readPrivacy() async {
    await super.readPrivacy();
    final goal = widget.progress?.goal;
    if (!mounted || isHidden || _filled) return;
    _filled = true;
    final extra = goal?.extraMinor;
    if (extra != null &&
        _extra.text.isEmpty &&
        goal!.extraCurrency == _currency) {
      _extra.text = formatAmount(extra, _currency);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _extra.dispose();
    super.dispose();
  }

  /// The currencies an extra amount can be in: those of the loans chosen.
  List<String> get _currencies => {
    for (final loan in _loans)
      if (_chosen.contains(loan.id)) loan.currency,
  }.toList()..sort();

  String get _currency {
    final currencies = _currencies;
    if (currencies.contains(_extraCurrency)) return _extraCurrency!;
    return currencies.firstOrNull ?? 'RWF';
  }

  /// An amount typed in one currency isn't kept as another.
  void _change(VoidCallback change) => setState(() {
    final before = _currency;
    change();
    if (_currency != before) _extra.clear();
  });

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (_chosen.isEmpty) {
      _tell('Choose a loan.');
      return;
    }
    setState(() => _saving = true);
    final goal = widget.progress?.goal;
    final text = _extra.text.trim();
    // Hidden, it isn't filled in, so leaving it empty keeps it.
    final keeps = text.isEmpty && !_filled && goal?.extraMinor != null;
    final extra = keeps
        ? goal!.extraMinor
        : text.isEmpty
        ? null
        : parseAmount(text, _currency);
    final currency = extra == null
        ? null
        : keeps
        ? goal!.extraCurrency
        : _currency;
    try {
      if (goal == null) {
        widget.ledger.goals.createDebt(
          name: _name.text,
          loanIds: _chosen,
          targetOn: _targetOn,
          extraMinor: extra,
          extraCurrency: currency,
        );
      } else {
        widget.ledger.goals.updateDebt(
          id: goal.id,
          name: _name.text,
          loanIds: _chosen,
          targetOn: _targetOn,
          extraMinor: extra,
          extraCurrency: currency,
        );
      }
      Navigator.of(context).pop();
    } on GoalException catch (error) {
      setState(() => _saving = false);
      _tell(error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: TungaSpacing.screen);
    final isEditing = widget.progress != null;
    final today = rwandaToday(widget.now());
    final currencies = _currencies;
    final keepsExtra = !_filled && widget.progress?.goal.extraMinor != null;
    return MenuBackGuard(
      menus: [_currencyMenu],
      child: Scaffold(
        appBar: AppBar(title: Text(isEditing ? 'Edit goal' : 'New goal')),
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
                if (!_loansFixed) ...[
                  gap,
                  Semantics(
                    header: true,
                    child: Text('Loans', style: TungaText.sectionTitle),
                  ),
                  if (_loans.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        'No active loan with a balance.',
                        style: TungaText.bodySmall,
                      ),
                    ),
                  for (final loan in _loans) _loanTile(loan),
                ],
                if (currencies.length > 1) ...[
                  gap,
                  TungaDropdownField<String>(
                    label: 'Extra is in',
                    menuController: _currencyMenu,
                    value: _currency,
                    entries: {
                      for (final currency in currencies) currency: currency,
                    },
                    onSelected: (value) {
                      if (value != null) _change(() => _extraCurrency = value);
                    },
                  ),
                ],
                gap,
                AmountField(
                  label: 'Extra a month (optional)',
                  controller: _extra,
                  currency: _currency,
                  required: false,
                  helperText: keepsExtra ? 'Leave empty to keep it' : null,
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
                const SizedBox(height: TungaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving || (_loans.isEmpty && !isEditing)
                      ? null
                      : _save,
                  child: Text(isEditing ? 'Save changes' : 'Add goal'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _loanTile(Loan loan) {
    final isElsewhere = _elsewhere.contains(loan.id);
    final detail = isElsewhere
        ? 'In another goal'
        : '${money(loan.outstandingMinor, loan.currency)} left';
    return CheckboxListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(loan.name),
      subtitle: Text(detail, semanticsLabel: spokenAmount(detail)),
      value: _chosen.contains(loan.id),
      onChanged: isElsewhere
          ? null
          : (isChosen) => _change(
              () => isChosen == true
                  ? _chosen.add(loan.id)
                  : _chosen.remove(loan.id),
            ),
    );
  }
}
