import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../beneficiaries/beneficiaries_screen.dart';
import '../brands/brand_icon.dart';
import '../brands/brand_resolver.dart';
import '../brands/brands.dart';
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

/// Adds a bill, subscription or planned income, or changes one. Who it's for,
/// its category and the account are optional. A name a known brand starts
/// with offers that brand, which the plan then shows.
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

/// What the switch at the top chooses.
enum _Kind { bill, subscription, income }

/// The choices of how often, as the Repeats menu keys them.
const String _quarterly = 'quarterly';
const String _custom = 'custom';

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

  /// A bill, a subscription or income. Income is chosen only for a new plan.
  late _Kind _kind = _startKind();

  bool get _isIncome => _kind == _Kind.income;
  PlanDirection get _direction =>
      _isIncome ? PlanDirection.income : PlanDirection.payment;

  /// Whether the switch offers a choice: income and a loan's installments
  /// stay what they are once saved.
  bool get _canSwitch =>
      !_isEditing || (widget.plan!.type != null && !_isIncome);

  /// The brand chosen, from the name.
  String? _brandId;
  Brand? get _brand => BrandResolver.byId(_brandId);
  final _titleFocus = FocusNode();

  /// Bills that vary save their amount as an estimate.
  bool _isEstimate = false;

  /// Every how many weeks, months or years; 3 months is quarterly.
  int _every = 1;
  final _everyText = TextEditingController(text: '2');

  /// Whether Custom was chosen, so it stays shown even at every 1.
  bool _isCustom = false;
  final _repeatMenu = MenuController();

  _Kind _startKind() {
    final plan = widget.plan;
    if (plan != null) {
      if (plan.isIncome) return _Kind.income;
      return plan.type == PlannedType.subscription
          ? _Kind.subscription
          : _Kind.bill;
    }
    if (widget.initialDirection == PlanDirection.income) return _Kind.income;
    final brand = _suggestedBrand;
    return brand != null && !brand.types.contains(PlannedType.bill)
        ? _Kind.subscription
        : _Kind.bill;
  }

  /// The brand a suggestion's name is, matched carefully, so a suggestion
  /// opens with its brand already chosen.
  late final Brand? _suggestedBrand =
      widget.plan == null && widget.initialDirection == PlanDirection.payment
      ? BrandResolver.forCounterparty(widget.initialTitle)
      : null;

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
      if (_suggestedBrand case final brand?) {
        _brandId = brand.id;
        _categoryId = _brandCategory(brand);
      }
      return;
    }
    _brandId = plan.brandId;
    _isEstimate = plan.amountIsEstimate;
    final schedule = plan.schedule;
    _was = schedule;
    _title.text = plan.title;
    _amount.text = formatAmount(schedule.amountMinor, plan.currency);
    _repeat = schedule.repeat;
    _every = schedule.every;
    _isCustom = _repeatKey == _custom;
    if (_isCustom) _everyText.text = '$_every';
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
    _titleFocus.dispose();
    _everyText.dispose();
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

  /// The brand's category, if this phone has it.
  String? _brandCategory(Brand brand) {
    final id = brand.categoryId;
    if (id == null) return _categoryId;
    final exists = widget.ledger
        .categories(LedgerAccountKind.expense)
        .any((category) => category.id == id);
    return exists ? id : _categoryId;
  }

  void _chooseKind(_Kind kind) => setState(() {
    final wasIncome = _isIncome;
    _kind = kind;
    if (kind == _Kind.income) {
      _brandId = null;
      _isEstimate = false;
    }
    // Categories are of the other kind now.
    if (wasIncome != _isIncome) _categoryId = null;
    // A subscription repeats.
    if (kind == _Kind.subscription) {
      _isEstimate = false;
      if (_repeat == Repeat.once) _repeat = Repeat.monthly;
    }
  });

  void _chooseBrand(Brand brand) {
    _title.text = brand.name;
    _title.selection = TextSelection.collapsed(offset: brand.name.length);
    setState(() {
      _brandId = brand.id;
      if (_kind == _Kind.bill && !brand.types.contains(PlannedType.bill)) {
        _chooseKind(_Kind.subscription);
      } else if (_kind == _Kind.subscription &&
          !brand.types.contains(PlannedType.subscription)) {
        _chooseKind(_Kind.bill);
      }
      _categoryId ??= _brandCategory(brand);
    });
    _titleFocus.nextFocus();
  }

  /// A name that no longer names the brand chosen drops it.
  void _nameChanged(String text) => setState(() {
    if (_brandId != null && BrandResolver.forTitle(text)?.id != _brandId) {
      _brandId = null;
    }
  });

  /// How often, as the Repeats menu keys it.
  String get _repeatKey {
    if (_repeat == Repeat.once) return Repeat.once.name;
    if (_isCustom) return _custom;
    if (_every == 1) return _repeat.name;
    if (_repeat == Repeat.monthly && _every == 3) return _quarterly;
    return _custom;
  }

  void _chooseRepeat(String? key) => setState(() {
    switch (key) {
      case _quarterly:
        _repeat = Repeat.monthly;
        _every = 3;
        _isCustom = false;
      case _custom:
        if (_repeat == Repeat.once) _repeat = Repeat.monthly;
        _isCustom = true;
        _every = int.tryParse(_everyText.text) ?? 2;
      default:
        _repeat = Repeat.values.firstWhere((r) => r.name == key);
        _every = 1;
        _isCustom = false;
    }
  });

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
    final every = _repeat == Repeat.once ? 1 : _every;
    final type = switch (_kind) {
      _Kind.bill => PlannedType.bill,
      _Kind.subscription => PlannedType.subscription,
      _Kind.income => null,
    };
    final isEstimate = _kind == _Kind.bill && _isEstimate;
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
          type: type,
          brandId: _isIncome ? null : _brandId,
          amountIsEstimate: isEstimate,
          every: every,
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
          type: type,
          brandId: _isIncome ? null : _brandId,
          amountIsEstimate: isEstimate,
        );
        final was = _was!;
        if (amount != was.amountMinor ||
            _repeat != was.repeat ||
            every != was.every ||
            endsOn != was.endsOn ||
            _dueOn != _wasDueOn) {
          plans.changeSchedule(
            id: plan.id,
            from: _dueOn,
            repeat: _repeat,
            amountMinor: amount,
            endsOn: endsOn,
            every: every,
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
    final noun = switch (_kind) {
      _Kind.bill => 'bill',
      _Kind.subscription => 'subscription',
      _Kind.income => 'planned income',
    };
    final brand = _brand;
    final matches = _isIncome || !_titleFocus.hasFocus
        ? const <Brand>[]
        : BrandResolver.search(
            _title.text,
            type: _kind == _Kind.subscription
                ? PlannedType.subscription
                : PlannedType.bill,
          ).where((match) => match.id != _brandId).toList();
    final repeats = <String, String>{
      if (_kind != _Kind.subscription) Repeat.once.name: 'Once',
      Repeat.weekly.name: 'Weekly',
      Repeat.monthly.name: 'Monthly',
      _quarterly: 'Quarterly',
      Repeat.yearly.name: 'Yearly',
      _custom: 'Custom',
    };
    final dueWord = _isIncome ? 'expected' : 'due';
    final later = _today.add(const Duration(days: 365 * 10));
    return MenuBackGuard(
      menus: [
        _categoryMenu,
        _accountMenu,
        _currencyMenu,
        _remindMenu,
        _repeatMenu,
      ],
      child: Scaffold(
        appBar: AppBar(title: Text(_isEditing ? 'Edit $noun' : 'New $noun')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                if (_canSwitch) ...[
                  SegmentedButton<_Kind>(
                    showSelectedIcon: false,
                    segments: [
                      const ButtonSegment(
                        value: _Kind.bill,
                        label: Text('Bill'),
                      ),
                      const ButtonSegment(
                        value: _Kind.subscription,
                        label: Text('Subscription'),
                      ),
                      if (!_isEditing)
                        const ButtonSegment(
                          value: _Kind.income,
                          label: Text('Income'),
                        ),
                    ],
                    selected: {_kind},
                    onSelectionChanged: (selection) =>
                        _chooseKind(selection.single),
                  ),
                  gap,
                ],
                Focus(
                  onFocusChange: (_) => setState(() {}),
                  child: TextFormField(
                    controller: _title,
                    focusNode: _titleFocus,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: _nameChanged,
                    decoration: InputDecoration(
                      labelText: 'Name',
                      hintText: _isIncome
                          ? null
                          : _kind == _Kind.subscription
                          ? 'Netflix, Spotify…'
                          : 'Rent, WASAC…',
                      prefixIcon: brand == null
                          ? null
                          : Padding(
                              padding: const EdgeInsets.all(12),
                              child: BrandIcon(brand: brand, size: 24),
                            ),
                    ),
                    validator: (value) => value == null || value.trim().isEmpty
                        ? 'Enter a name, such as '
                              '${_isIncome ? 'Salary' : 'Rent'}.'
                        : null,
                  ),
                ),
                AnimatedSize(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOut,
                  alignment: Alignment.topCenter,
                  child: matches.isEmpty
                      ? const SizedBox(width: double.infinity)
                      : _BrandMatches(brands: matches, onChosen: _chooseBrand),
                ),
                gap,
                AmountField(
                  label: _isEstimate ? 'Estimated amount' : 'Amount',
                  controller: _amount,
                  currency: _currency,
                ),
                if (_kind == _Kind.bill)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('The amount varies'),
                    subtitle: const Text('Saved as an estimate'),
                    value: _isEstimate,
                    onChanged: (varies) => setState(() => _isEstimate = varies),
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
                TungaDropdownField<String>(
                  label: 'Repeats',
                  menuController: _repeatMenu,
                  value: _repeatKey,
                  entries: repeats,
                  onSelected: _chooseRepeat,
                ),
                if (_repeatKey == _custom) ...[
                  gap,
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 96,
                        child: TextFormField(
                          controller: _everyText,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(labelText: 'Every'),
                          onChanged: (text) => setState(
                            () => _every = int.tryParse(text) ?? _every,
                          ),
                          validator: (text) {
                            final every = int.tryParse(text ?? '');
                            return every == null || every < 1 || every > 99
                                ? '1 to 99'
                                : null;
                          },
                        ),
                      ),
                      const SizedBox(width: TungaSpacing.base),
                      Expanded(
                        child: SegmentedButton<Repeat>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(
                              value: Repeat.weekly,
                              label: Text('Weeks'),
                            ),
                            ButtonSegment(
                              value: Repeat.monthly,
                              label: Text('Months'),
                            ),
                            ButtonSegment(
                              value: Repeat.yearly,
                              label: Text('Years'),
                            ),
                          ],
                          selected: {_repeat},
                          onSelectionChanged: (selection) =>
                              setState(() => _repeat = selection.single),
                        ),
                      ),
                    ],
                  ),
                ],
                gap,
                DateField(
                  label: _repeat == Repeat.once
                      ? '${_isIncome ? 'Expected' : 'Due'} on'
                      : _kind == _Kind.subscription
                      ? 'Next billing date'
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
                          ? nthDueDate(_dueOn, _repeat, 11, every: _every)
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

/// Known brands the name starts to say: logo on the left, name on the right.
class _BrandMatches extends StatelessWidget {
  const _BrandMatches({required this.brands, required this.onChosen});

  final List<Brand> brands;
  final ValueChanged<Brand> onChosen;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: TungaSpacing.base),
    child: Material(
      color: TungaColors.raised,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
        side: BorderSide(color: TungaColors.border),
      ),
      child: Column(
        children: [
          for (final brand in brands)
            ListTile(
              key: ValueKey('brand-${brand.id}'),
              leading: BrandIcon(brand: brand, size: 32),
              title: Text(brand.name),
              onTap: () => onChosen(brand),
            ),
        ],
      ),
    ),
  );
}
