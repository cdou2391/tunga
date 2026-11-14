import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../accounts/accounts_screen.dart' show RangaBackButton;
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../planned/due_dates.dart';
import '../planned/planned_labels.dart';
import '../planned/planned_payments_screen.dart' show PlanChip;
import '../theme/ranga_theme.dart';
import '../widgets/form_helpers.dart';
import '../widgets/ranga_dropdown_field.dart';

/// Loans: what's left on each, active or closed.
class LoansScreen extends StatefulWidget {
  const LoansScreen({super.key, required this.ledger, this.now = DateTime.now});

  final Ledger ledger;
  final DateTime Function() now;

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  bool _showClosed = false;
  List<Loan> _loans = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _loans = widget.ledger.loans(includeClosed: true);
    if (!_loans.any((loan) => loan.status == LoanStatus.closed)) {
      _showClosed = false;
    }
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final hasClosed = _loans.any((loan) => loan.status == LoanStatus.closed);
    final shown = [
      for (final loan in _loans)
        if ((loan.status == LoanStatus.closed) == _showClosed) loan,
    ];
    Future<void> add() =>
        _open(LoanFormScreen(ledger: widget.ledger, now: widget.now));
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Loans', style: RangaText.screenTitle),
        actions: [
          if (_loans.isNotEmpty)
            IconButton(
              tooltip: 'Add loan',
              icon: const Icon(Icons.add),
              onPressed: add,
            ),
          const SizedBox(width: RangaSpacing.base),
        ],
      ),
      body: SafeArea(
        child: _loans.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(RangaSpacing.screen),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.account_balance_outlined,
                        size: 48,
                        color: RangaColors.primary,
                      ),
                      const SizedBox(height: RangaSpacing.screen),
                      Text(
                        'No loans yet',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: RangaSpacing.screen),
                      FilledButton(
                        onPressed: add,
                        child: const Text('Add a loan'),
                      ),
                    ],
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.gutter,
                  RangaSpacing.base,
                  RangaSpacing.gutter,
                  RangaSpacing.screen,
                ),
                children: [
                  if (hasClosed) ...[
                    Wrap(
                      spacing: RangaSpacing.base,
                      children: [
                        PlanChip(
                          label: 'Active',
                          isSelected: !_showClosed,
                          onTap: () => setState(() => _showClosed = false),
                        ),
                        PlanChip(
                          label: 'Closed',
                          isSelected: _showClosed,
                          onTap: () => setState(() => _showClosed = true),
                        ),
                      ],
                    ),
                    const SizedBox(height: RangaSpacing.screen),
                  ],
                  if (shown.isEmpty)
                    Text('No active loans.', style: RangaText.bodySmall)
                  else
                    for (final loan in shown) ...[
                      Divider(color: RangaColors.border),
                      _LoanRow(
                        loan: loan,
                        onTap: () => _open(
                          LoanDetailScreen(
                            ledger: widget.ledger,
                            loanId: loan.id,
                            now: widget.now,
                          ),
                        ),
                      ),
                    ],
                ],
              ),
      ),
    );
  }
}

class _LoanRow extends StatelessWidget {
  const _LoanRow({required this.loan, required this.onTap});

  final Loan loan;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final amount = Text(
      formatMoney(loan.outstandingMinor, loan.currency),
      style: RangaText.body.copyWith(fontWeight: FontWeight.w600),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: RangaColors.raised,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: RangaColors.border),
              ),
              child: Icon(
                Icons.account_balance_outlined,
                size: 20,
                color: RangaColors.softText,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(loan.name, style: RangaText.body),
                  const SizedBox(height: 2),
                  Text(
                    [
                      loan.lender,
                      if (loan.rate case final rate?) '$rate% a year',
                    ].join(' · '),
                    style: RangaText.bodySmall,
                  ),
                  if (stacked) ...[const SizedBox(height: 2), amount],
                ],
              ),
            ),
            if (!stacked) ...[const SizedBox(width: RangaSpacing.base), amount],
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------- Form

/// Adds a loan, already had or received now, or changes one's details.
class LoanFormScreen extends StatefulWidget {
  const LoanFormScreen({
    super.key,
    required this.ledger,
    this.loan,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final Loan? loan;
  final DateTime Function() now;

  @override
  State<LoanFormScreen> createState() => _LoanFormScreenState();
}

class _LoanFormScreenState extends State<LoanFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _lender = TextEditingController();
  final _amount = TextEditingController();
  final _original = TextEditingController();
  final _fee = TextEditingController();
  final _rate = TextEditingController();
  final _installment = TextEditingController();
  final _note = TextEditingController();
  final _currencyMenu = MenuController();
  final _accountMenu = MenuController();

  late String _currency = widget.loan?.currency ?? 'RWF';
  bool _receivedNow = false;
  String? _accountId;
  DateTime? _maturity;
  bool _saving = false;

  bool get _isEditing => widget.loan != null;

  @override
  void initState() {
    super.initState();
    final loan = widget.loan;
    if (loan == null) return;
    _name.text = loan.name;
    _lender.text = loan.lender;
    if (loan.originalMinor case final original?) {
      _original.text = formatAmount(original, loan.currency);
    }
    _rate.text = loan.rate ?? '';
    if (loan.installmentMinor case final installment?) {
      _installment.text = formatAmount(installment, loan.currency);
    }
    _maturity = loan.maturityOn;
    _note.text = loan.note ?? '';
  }

  @override
  void dispose() {
    for (final controller in [
      _name,
      _lender,
      _amount,
      _original,
      _fee,
      _rate,
      _installment,
      _note,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  int? _optional(TextEditingController controller) {
    final text = controller.text.trim();
    if (text.isEmpty) return null;
    final minor = parseAmount(text, _currency);
    return minor == null || minor == 0 ? null : minor;
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final loan = widget.loan;
      if (loan == null) {
        widget.ledger.addLoan(
          name: _name.text,
          lender: _lender.text,
          currency: _currency,
          outstandingMinor: parseAmount(_amount.text, _currency)!,
          receivedIntoAccountId: _receivedNow ? _accountId : null,
          feeMinor: _receivedNow ? (_optional(_fee) ?? 0) : 0,
          originalMinor: _receivedNow ? null : _optional(_original),
          startedOn: _receivedNow ? rwandaToday(widget.now()) : null,
          rate: _rate.text,
          maturityOn: _maturity,
          installmentMinor: _optional(_installment),
          note: _note.text,
        );
      } else {
        widget.ledger.updateLoan(
          id: loan.id,
          name: _name.text,
          lender: _lender.text,
          originalMinor: _optional(_original),
          startedOn: loan.startedOn,
          rate: _rate.text,
          maturityOn: _maturity,
          installmentMinor: _optional(_installment),
          repaidFromProvider: loan.repaidFromProvider,
          note: _note.text,
        );
      }
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: RangaSpacing.screen);
    final accounts = widget.ledger
        .accounts()
        .where(
          (account) =>
              account.kind == LedgerAccountKind.asset &&
              account.currency == _currency,
        )
        .toList();
    if (!accounts.any((account) => account.id == _accountId)) {
      _accountId = accounts.firstOrNull?.id;
    }
    final today = rwandaToday(widget.now());
    String? required(String? value) =>
        value == null || value.trim().isEmpty ? 'Fill this in.' : null;
    return MenuBackGuard(
      menus: [_currencyMenu, _accountMenu],
      child: Scaffold(
        appBar: AppBar(title: Text(_isEditing ? 'Edit loan' : 'New loan')),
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
                  validator: required,
                ),
                gap,
                TextFormField(
                  controller: _lender,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(labelText: 'Lender'),
                  validator: required,
                ),
                if (!_isEditing) ...[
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
                  gap,
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: false,
                        label: Text('Already have it'),
                      ),
                      ButtonSegment(value: true, label: Text('Received now')),
                    ],
                    selected: {_receivedNow},
                    onSelectionChanged: (selection) =>
                        setState(() => _receivedNow = selection.single),
                  ),
                  gap,
                  AmountField(
                    label: _receivedNow ? 'Amount received' : 'Left to repay',
                    controller: _amount,
                    currency: _currency,
                  ),
                  if (_receivedNow) ...[
                    gap,
                    if (accounts.isEmpty)
                      Text(
                        'Add an account in $_currency to receive it into.',
                        style: RangaText.bodySmall,
                      )
                    else
                      RangaDropdownField<String>(
                        label: 'Into',
                        menuController: _accountMenu,
                        value: _accountId,
                        entries: {
                          for (final account in accounts)
                            account.id: account.name,
                        },
                        icons: {
                          for (final account in accounts)
                            account.id: account.type.icon,
                        },
                        onSelected: (value) =>
                            setState(() => _accountId = value),
                        validator: (value) =>
                            value == null ? 'Choose an account.' : null,
                      ),
                    gap,
                    AmountField(
                      label: 'Fee taken from it (optional)',
                      controller: _fee,
                      currency: _currency,
                      required: false,
                    ),
                  ],
                ],
                if (_isEditing || !_receivedNow) ...[
                  gap,
                  AmountField(
                    label: 'Borrowed (optional)',
                    controller: _original,
                    currency: _currency,
                    required: false,
                  ),
                ],
                gap,
                TextFormField(
                  controller: _rate,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Rate (optional)',
                    suffixText: '% a year',
                  ),
                ),
                gap,
                AmountField(
                  label: 'Monthly installment (optional)',
                  controller: _installment,
                  currency: _currency,
                  required: false,
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ends on a date'),
                  value: _maturity != null,
                  onChanged: (ends) => setState(
                    () => _maturity = ends
                        ? today.add(const Duration(days: 365))
                        : null,
                  ),
                ),
                if (_maturity case final maturity?)
                  DateField(
                    label: 'Matures on',
                    value: maturity,
                    now: widget.now(),
                    firstDate: DateTime(2000),
                    lastDate: today.add(const Duration(days: 365 * 40)),
                    onChanged: (value) =>
                        setState(() => _maturity = dayOf(value)),
                  ),
                gap,
                TextFormField(
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Note (optional)',
                  ),
                ),
                const SizedBox(height: RangaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(_isEditing ? 'Save changes' : 'Add loan'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ Details

/// One loan: what's left, what's been repaid, and its repayments.
class LoanDetailScreen extends StatefulWidget {
  const LoanDetailScreen({
    super.key,
    required this.ledger,
    required this.loanId,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final String loanId;
  final DateTime Function() now;

  @override
  State<LoanDetailScreen> createState() => _LoanDetailScreenState();
}

class _LoanDetailScreenState extends State<LoanDetailScreen> {
  late Loan _loan;
  List<LoanRepayment> _repayments = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _loan = widget.ledger.loan(widget.loanId);
    _repayments = widget.ledger.loanRepayments(widget.loanId);
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    _reload();
  }

  Future<void> _split(LoanRepayment repayment) async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => _SplitDialog(
        ledger: widget.ledger,
        loan: _loan,
        repayment: repayment,
      ),
    );
    if (done == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final loan = _loan;
    String money(int minor) => formatMoney(minor, loan.currency);
    final paid = _repayments.fold(0, (sum, r) => sum + r.paidMinor);
    final interest = _repayments.fold(
      0,
      (sum, r) => sum + (r.interestMinor ?? 0),
    );
    final today = rwandaToday(widget.now());
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(loan.name, style: RangaText.screenTitle),
        actions: [
          IconButton(
            tooltip: 'Edit',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => _open(
              LoanFormScreen(
                ledger: widget.ledger,
                loan: loan,
                now: widget.now,
              ),
            ),
          ),
          PopupMenuButton<bool>(
            tooltip: 'More',
            onSelected: (close) {
              close
                  ? widget.ledger.closeLoan(loan.id)
                  : widget.ledger.reopenLoan(loan.id);
              _reload();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: loan.status == LoanStatus.active,
                child: Text(
                  loan.status == LoanStatus.active ? 'Close' : 'Reopen',
                ),
              ),
            ],
          ),
          const SizedBox(width: RangaSpacing.fine),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            RangaSpacing.gutter,
            RangaSpacing.base,
            RangaSpacing.gutter,
            RangaSpacing.screen,
          ),
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                money(loan.outstandingMinor),
                style: RangaText.amount,
              ),
            ),
            const SizedBox(height: RangaSpacing.fine),
            Text(
              loan.status == LoanStatus.closed
                  ? 'Closed · left to repay'
                  : 'Left to repay',
              style: RangaText.bodySmall,
            ),
            const SizedBox(height: RangaSpacing.screen),
            _Fact('Lender', loan.lender),
            if (loan.originalMinor case final original?) ...[
              _Fact('Borrowed', money(original)),
              _Fact(
                'Principal repaid',
                money(original - loan.outstandingMinor),
              ),
            ],
            if (_repayments.isNotEmpty) _Fact('Paid so far', money(paid)),
            if (interest > 0) _Fact('Interest and fees paid', money(interest)),
            if (loan.rate case final rate?) _Fact('Rate', '$rate% a year'),
            if (loan.installmentMinor case final installment?)
              _Fact('Monthly installment', money(installment)),
            if (loan.maturityOn case final maturity?)
              _Fact('Matures', dayLabel(maturity)),
            if (loan.note case final note?) _Fact('Note', note),
            if (loan.status == LoanStatus.active) ...[
              const SizedBox(height: RangaSpacing.screen),
              FilledButton(
                onPressed: () => _open(
                  RepaymentFormScreen(
                    ledger: widget.ledger,
                    loan: loan,
                    now: widget.now,
                  ),
                ),
                child: const Text('Record repayment'),
              ),
            ],
            if (_repayments.isNotEmpty) ...[
              const SizedBox(height: RangaSpacing.screen + 8),
              Semantics(
                header: true,
                child: Text('Repayments', style: RangaText.sectionTitle),
              ),
              for (final repayment in _repayments) ...[
                Divider(color: RangaColors.border),
                InkWell(
                  onTap: repayment.needsSplit ? () => _split(repayment) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                dayLabel(
                                  rwandaToday(repayment.occurredAt),
                                  today: today,
                                ),
                                style: RangaText.body,
                              ),
                              const SizedBox(height: 2),
                              Text(
                                repayment.needsSplit
                                    ? 'Split needed'
                                    : 'Principal ${money(repayment.principalMinor!)} · '
                                          'interest ${money(repayment.interestMinor!)}',
                                style: RangaText.bodySmall.copyWith(
                                  color: repayment.needsSplit
                                      ? RangaColors.warningText
                                      : null,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: RangaSpacing.base),
                        Text(
                          money(repayment.paidMinor),
                          style: RangaText.body.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _Fact extends StatelessWidget {
  const _Fact(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: RangaText.bodySmall),
          const SizedBox(width: RangaSpacing.base),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: RangaText.body.copyWith(fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }
}

/// How much of a repayment lowered the loan: what the lender says is left
/// after it, or the principal itself.
class _SplitDialog extends StatefulWidget {
  const _SplitDialog({
    required this.ledger,
    required this.loan,
    required this.repayment,
  });

  final Ledger ledger;
  final Loan loan;
  final LoanRepayment repayment;

  @override
  State<_SplitDialog> createState() => _SplitDialogState();
}

class _SplitDialogState extends State<_SplitDialog> {
  final _key = GlobalKey<FormState>();
  final _amount = TextEditingController();
  bool _byPrincipal = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    if (!_key.currentState!.validate()) return;
    final minor = parseAmount(_amount.text, widget.loan.currency)!;
    try {
      widget.ledger.splitLoanRepayment(
        transactionId: widget.repayment.transactionId,
        balanceAfterMinor: _byPrincipal ? null : minor,
        principalMinor: _byPrincipal ? minor : null,
      );
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Split this repayment'),
      content: Form(
        key: _key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: false, label: Text('Balance after')),
                ButtonSegment(value: true, label: Text('Principal')),
              ],
              selected: {_byPrincipal},
              onSelectionChanged: (selection) =>
                  setState(() => _byPrincipal = selection.single),
            ),
            const SizedBox(height: RangaSpacing.screen),
            AmountField(
              label: _byPrincipal ? 'Principal' : 'Balance after',
              controller: _amount,
              currency: widget.loan.currency,
              helperText: _error,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        TextButton(onPressed: _save, child: const Text('Save')),
      ],
    );
  }
}

// ---------------------------------------------------------------- Repayment

/// Records a repayment from one of the person's accounts. With the balance
/// the lender shows after it, the loan goes down by the principal.
class RepaymentFormScreen extends StatefulWidget {
  const RepaymentFormScreen({
    super.key,
    required this.ledger,
    required this.loan,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final Loan loan;
  final DateTime Function() now;

  @override
  State<RepaymentFormScreen> createState() => _RepaymentFormScreenState();
}

class _RepaymentFormScreenState extends State<RepaymentFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _balanceAfter = TextEditingController();
  final _accountMenu = MenuController();
  final String _idempotencyKey = const Uuid().v7();
  late DateTime _date = widget.now();
  String? _accountId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.loan.installmentMinor case final installment?) {
      _amount.text = formatAmount(installment, widget.loan.currency);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _balanceAfter.dispose();
    super.dispose();
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final currency = widget.loan.currency;
    final after = _balanceAfter.text.trim();
    try {
      widget.ledger.recordLoanRepayment(
        loanId: widget.loan.id,
        accountId: _accountId!,
        amountMinor: parseAmount(_amount.text, currency)!,
        balanceAfterMinor: after.isEmpty ? null : parseAmount(after, currency),
        idempotencyKey: _idempotencyKey,
        occurredAt: occurredAtOn(_date, widget.now()),
      );
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: RangaSpacing.screen);
    final currency = widget.loan.currency;
    final accounts = widget.ledger
        .accounts()
        .where(
          (account) =>
              account.kind == LedgerAccountKind.asset &&
              account.currency == currency,
        )
        .toList();
    _accountId ??= accounts.firstOrNull?.id;
    return MenuBackGuard(
      menus: [_accountMenu],
      child: Scaffold(
        appBar: AppBar(title: const Text('Record repayment')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(RangaSpacing.screen),
              children: [
                if (accounts.isEmpty)
                  Text(
                    'Add an account in $currency to repay from.',
                    style: RangaText.bodySmall,
                  )
                else
                  RangaDropdownField<String>(
                    label: 'From',
                    menuController: _accountMenu,
                    value: _accountId,
                    entries: {
                      for (final account in accounts) account.id: account.name,
                    },
                    icons: {
                      for (final account in accounts)
                        account.id: account.type.icon,
                    },
                    onSelected: (value) => setState(() => _accountId = value),
                  ),
                gap,
                AmountField(
                  label: 'Amount paid',
                  controller: _amount,
                  currency: currency,
                ),
                gap,
                AmountField(
                  label: 'Balance after (optional)',
                  controller: _balanceAfter,
                  currency: currency,
                  required: false,
                  helperText: 'What your lender says is left after it',
                ),
                gap,
                DateField(
                  label: 'Date',
                  value: _date,
                  now: widget.now(),
                  onChanged: (value) => setState(() => _date = value),
                ),
                const SizedBox(height: RangaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving || accounts.isEmpty ? null : _save,
                  child: const Text('Save repayment'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
