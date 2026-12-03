import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_icons.dart';
import '../categories/category_keys.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../theme/tunga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/tunga_dropdown_field.dart';
import 'due_dates.dart';
import 'phone_reminders.dart';
import 'planned_labels.dart';
import 'planned_types.dart';

/// Adds a planned payment or planned income, or changes one. Who it's for,
/// its category and the account are optional.
class PlanFormScreen extends StatefulWidget {
  const PlanFormScreen({
    super.key,
    required this.ledger,
    this.plan,
    this.now = DateTime.now,
    this.phoneReminders = const AndroidPhoneReminders(),
    this.initialTitle,
    this.initialAmountMinor,
    this.initialCurrency,
    this.initialDirection = PlanDirection.payment,
    this.initialDueOn,
  });

  /// For a new plan, what it starts with, such as a cost Insights spotted.
  final String? initialTitle;
  final int? initialAmountMinor;
  final String? initialCurrency;
  final PlanDirection initialDirection;

  /// A Rwanda calendar day, on or after today.
  final DateTime? initialDueOn;

  final Ledger ledger;
  final PhoneReminders phoneReminders;

  /// The plan to change, or null for a new one.
  final PlannedPayment? plan;
  final DateTime Function() now;

  @override
  State<PlanFormScreen> createState() => _PlanFormScreenState();
}

/// Choosing it means "no account yet".
const String _anyAccount = '';

const String _off = '';

class _PlanFormScreenState extends State<PlanFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  final _categoryMenu = MenuController();
  final _accountMenu = MenuController();

  /// Every account a plan can be paid from or into: wallets, banks, cash,
  /// prepaid and credit cards alike.
  late final List<TrackedAccount> _accounts = widget.ledger.accounts();
  late final DateTime _today = rwandaToday(widget.now());

  Repeat _repeat = Repeat.monthly;
  late DateTime _dueOn = widget.initialDueOn ?? _today;
  DateTime? _endsOn;
  String? _categoryId;
  Beneficiary? _beneficiary;
  String _accountId = _anyAccount;
  bool _saving = false;

  /// Off is the empty key.
  String _remind = _off;
  bool _remindAmount = false;
  final _remindMenu = MenuController();

  /// Where the schedule started, to tell whether it changed.
  PlanSchedule? _was;
  DateTime? _wasDueOn;

  bool get _isEditing => widget.plan != null;

  /// Out or in. Chosen only for a new plan.
  late PlanDirection _direction =
      widget.plan?.direction ?? widget.initialDirection;

  bool get _isIncome => _direction == PlanDirection.income;

  /// What the plan is in. A new one starts in RWF, or the chosen account's
  /// currency until one is picked.
  late String _currency =
      widget.plan?.currency ?? widget.initialCurrency ?? 'RWF';
  bool _currencyPicked = false;
  final _currencyMenu = MenuController();

  @override
  void initState() {
    super.initState();
    final plan = widget.plan;
    if (plan == null) {
      _title.text = widget.initialTitle ?? '';
      if (widget.initialAmountMinor case final amount?) {
        _amount.text = formatAmount(amount, _currency);
      }
      return;
    }
    final schedule = plan.schedule;
    _was = schedule;
    _title.text = plan.title;
    _amount.text = formatAmount(schedule.amountMinor, plan.currency);
    _repeat = schedule.repeat;
    _endsOn = schedule.endsOn;
    // Changes apply from the next one still waiting, or from its start.
    _dueOn =
        widget.ledger.plans
            .occurrences(
              from: _today,
              to: _today.add(const Duration(days: 400)),
              planId: plan.id,
            )
            .where((occurrence) => occurrence.status.isOpen)
            .firstOrNull
            ?.dueOn ??
        schedule.startsOn;
    _wasDueOn = _dueOn;
    _categoryId = plan.categoryId;
    _remind = plan.remindBefore?.name ?? _off;
    _remindAmount = plan.remindShowsAmount;
    _note.text = plan.note ?? '';
    if (plan.sourceAccountId case final account?
        when _accounts.any((a) => a.id == account)) {
      _accountId = account;
    }
    if (plan.beneficiaryId case final id?) {
      try {
        _beneficiary = widget.ledger.beneficiaries.byId(id);
      } on BeneficiaryException {
        // No longer saved: the plan just doesn't say who it's for.
      }
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _chooseBeneficiary() async {
    FocusManager.instance.primaryFocus?.unfocus();
    final chosen = await Navigator.of(context).push<Beneficiary>(
      MaterialPageRoute(
        builder: (_) =>
            BeneficiariesScreen(ledger: widget.ledger, isPicking: true),
      ),
    );
    if (chosen != null && mounted) setState(() => _beneficiary = chosen);
  }

  /// Turning reminders on asks for permission to notify, where Android asks.
  Future<void> _chooseReminder(String? value) async {
    final chosen = value ?? _off;
    final wasOff = _remind == _off;
    setState(() => _remind = chosen);
    if (chosen == _off || !wasOff) return;
    final access = await widget.phoneReminders.requestAccess();
    if (access == NotificationAccess.granted || !mounted) return;
    setState(() => _remind = _off);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('Notifications are off for tunga'),
        action: SnackBarAction(
          label: 'Settings',
          onPressed: widget.phoneReminders.openSettings,
        ),
      ),
    );
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final plans = widget.ledger.plans;
    final amount = parseAmount(_amount.text, _currency)!;
    final category = _categoryId == uncategorizedCategoryId(_isIncome)
        ? null
        : _categoryId;
    final account = _accountId == _anyAccount ? null : _accountId;
    final endsOn = _repeat == Repeat.once ? null : _endsOn;
    try {
      final plan = widget.plan;
      final String id;
      if (plan == null) {
        id = plans.add(
          title: _title.text,
          amountMinor: amount,
          currency: _currency,
          firstDueOn: _dueOn,
          repeat: _repeat,
          endsOn: endsOn,
          beneficiaryId: _isIncome ? null : _beneficiary?.id,
          categoryId: category,
          sourceAccountId: account,
          note: _note.text,
          direction: _direction,
        );
      } else {
        id = plan.id;
        plans.update(
          id: plan.id,
          title: _title.text,
          beneficiaryId: _beneficiary?.id,
          categoryId: category,
          sourceAccountId: account,
          note: _note.text,
        );
        final was = _was!;
        if (amount != was.amountMinor ||
            _repeat != was.repeat ||
            endsOn != was.endsOn ||
            _dueOn != _wasDueOn) {
          plans.changeSchedule(
            id: plan.id,
            from: _dueOn,
            repeat: _repeat,
            amountMinor: amount,
            endsOn: endsOn,
          );
        }
      }
      final remind = RemindBefore.values
          .where((before) => before.name == _remind)
          .firstOrNull;
      plans.setReminder(id, remind, showAmount: _remindAmount);
      syncPhoneReminders(plans, widget.phoneReminders);
      Navigator.of(context).pop(true);
    } on PlannedException catch (error) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: TungaSpacing.screen);
    final categories = widget.ledger.categories(
      _isIncome ? LedgerAccountKind.income : LedgerAccountKind.expense,
    );
    final noun = _isIncome ? 'planned income' : 'planned payment';
    final dueWord = _isIncome ? 'expected' : 'due';
    final later = _today.add(const Duration(days: 365 * 10));
    return MenuBackGuard(
      menus: [_categoryMenu, _accountMenu, _currencyMenu, _remindMenu],
      child: Scaffold(
        appBar: AppBar(title: Text(_isEditing ? 'Edit $noun' : 'New $noun')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                if (!_isEditing) ...[
                  SegmentedButton<PlanDirection>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: PlanDirection.payment,
                        label: Text('Payment'),
                      ),
                      ButtonSegment(
                        value: PlanDirection.income,
                        label: Text('Income'),
                      ),
                    ],
                    selected: {_direction},
                    onSelectionChanged: (selection) => setState(() {
                      _direction = selection.single;
                      // Categories are of the other kind now.
                      _categoryId = null;
                    }),
                  ),
                  gap,
                ],
                TextFormField(
                  controller: _title,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a name, such as ${_isIncome ? 'Salary' : 'Rent'}.'
                      : null,
                ),
                gap,
                AmountField(
                  label: 'Amount',
                  controller: _amount,
                  currency: _currency,
                ),
                if (!_isEditing) ...[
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
                      if (value == null) return;
                      setState(() {
                        _currency = value;
                        _currencyPicked = true;
                      });
                    },
                  ),
                ],
                gap,
                SegmentedButton<Repeat>(
                  showSelectedIcon: false,
                  segments: [
                    for (final repeat in Repeat.values)
                      ButtonSegment(value: repeat, label: Text(repeat.label)),
                  ],
                  selected: {_repeat},
                  onSelectionChanged: (selection) =>
                      setState(() => _repeat = selection.single),
                ),
                gap,
                DateField(
                  label: _repeat == Repeat.once
                      ? '${_isIncome ? 'Expected' : 'Due'} on'
                      : _isEditing
                      ? 'Next $dueWord on'
                      : 'First $dueWord on',
                  value: _dueOn,
                  now: widget.now(),
                  firstDate: DateTime(2000),
                  lastDate: later,
                  onChanged: (value) => setState(() => _dueOn = dayOf(value)),
                ),
                if (_repeat != Repeat.once) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Ends'),
                    value: _endsOn != null,
                    onChanged: (ends) => setState(
                      () => _endsOn = ends
                          ? nthDueDate(_dueOn, _repeat, 11)
                          : null,
                    ),
                  ),
                  if (_endsOn case final endsOn?)
                    DateField(
                      label: 'Last $dueWord on',
                      value: endsOn,
                      now: widget.now(),
                      firstDate: _dueOn,
                      lastDate: later,
                      onChanged: (value) =>
                          setState(() => _endsOn = dayOf(value)),
                    ),
                ],
                gap,
                TungaDropdownField<String>(
                  label: 'Category',
                  menuController: _categoryMenu,
                  value: categories.any((c) => c.id == _categoryId)
                      ? _categoryId
                      : uncategorizedCategoryId(_isIncome),
                  entries: {
                    for (final category in categories)
                      category.id: category.name,
                  },
                  icons: {
                    for (final category in categories)
                      category.id: categoryIcon(
                        category.id,
                        iconKey: category.iconKey,
                      ),
                  },
                  onSelected: (value) => setState(() => _categoryId = value),
                ),
                if (!_isIncome) ...[
                  gap,
                  InkWell(
                    borderRadius: BorderRadius.circular(
                      TungaSpacing.cardRadius,
                    ),
                    onTap: _chooseBeneficiary,
                    child: InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Pay to (optional)',
                        helperText: _beneficiary?.destinationLabel,
                        suffixIcon: _beneficiary == null
                            ? const Icon(Icons.people_outline)
                            : IconButton(
                                tooltip: 'Clear',
                                icon: const Icon(Icons.close),
                                onPressed: () =>
                                    setState(() => _beneficiary = null),
                              ),
                      ),
                      child: Text(
                        _beneficiary?.displayName ?? 'Choose a beneficiary',
                        style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                          color: _beneficiary == null
                              ? TungaColors.secondaryText
                              : null,
                        ),
                      ),
                    ),
                  ),
                ],
                gap,
                if (!_isEditing || _accounts.isNotEmpty)
                  TungaDropdownField<String>(
                    label: _isIncome
                        ? 'Into (optional)'
                        : 'Pay from (optional)',
                    menuController: _accountMenu,
                    value: _accountId,
                    entries: {
                      _anyAccount: _isIncome ? 'Not set' : 'Choose when paying',
                      for (final account in _accounts) account.id: account.name,
                    },
                    icons: {
                      for (final account in _accounts)
                        account.id: account.type.icon,
                    },
                    onSelected: (value) => setState(() {
                      _accountId = value ?? _anyAccount;
                      final account = _accounts
                          .where((a) => a.id == _accountId)
                          .firstOrNull;
                      if (!_isEditing && !_currencyPicked && account != null) {
                        _currency = account.currency;
                      }
                    }),
                  ),
                gap,
                TungaDropdownField<String>(
                  label: 'Remind me',
                  menuController: _remindMenu,
                  value: _remind,
                  entries: {
                    _off: 'Off',
                    for (final before in RemindBefore.values)
                      before.name: before.label,
                  },
                  onSelected: _chooseReminder,
                ),
                if (_remind != _off)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Show the amount'),
                    subtitle: const Text('Also on the lock screen'),
                    value: _remindAmount,
                    onChanged: (show) => setState(() => _remindAmount = show),
                  ),
                gap,
                TextFormField(
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                ),
                const SizedBox(height: TungaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_isEditing ? 'Save changes' : 'Add $noun'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
