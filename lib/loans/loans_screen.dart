import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../widgets/motion.dart';
import '../discovery/spotted.dart';
import '../accounts/account_labels.dart';
import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../beneficiaries/beneficiary_types.dart';
import '../ledger/currency.dart';
import '../fx/consolidated_total.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../planned/due_dates.dart';
import '../planned/planned_labels.dart';
import '../payments/payment_orchestrator.dart';
import '../planned/planned_payments_screen.dart'
    show PlanChip, beneficiaryOf, canPayFrom, payScreenFor;
import '../planned/planned_types.dart';
import '../theme/tunga_theme.dart';
import '../widgets/figure_parts.dart';
import '../widgets/form_helpers.dart';
import '../widgets/tunga_dropdown_field.dart';

/// Loans: what's left on each, active or closed, those the person owes and
/// those owed to them.
class LoansScreen extends StatefulWidget {
  const LoansScreen({
    super.key,
    required this.ledger,
    this.payments,
    this.initialDirection = LoanDirection.borrowed,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final PaymentOrchestrator? payments;

  /// Which loans show first: those the person owes, or those owed to them.
  final LoanDirection initialDirection;
  final DateTime Function() now;

  @override
  State<LoansScreen> createState() => _LoansScreenState();
}

class _LoansScreenState extends State<LoansScreen> {
  bool _showClosed = false;
  late LoanDirection _direction = widget.initialDirection;

  /// The loans in [_direction].
  List<Loan> _loans = const [];

  /// Money from a lender found in the texts, offered while no loan is kept.
  List<LoanPayout> _payouts = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool get _isLent => _direction == LoanDirection.lent;

  void _load() {
    _loans = widget.ledger.loans(includeClosed: true, direction: _direction);
    _payouts = _loans.isEmpty && !_isLent
        ? widget.ledger.loanPayouts()
        : const [];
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
    final today = rwandaToday(widget.now());
    final hasClosed = _loans.any((loan) => loan.status == LoanStatus.closed);
    final shown = [
      for (final loan in _loans)
        if ((loan.status == LoanStatus.closed) == _showClosed) loan,
    ];
    final active = [
      for (final loan in _loans)
        if (loan.status == LoanStatus.active) loan,
    ];
    final nextDue = {
      for (final loan in active)
        loan.id: ?_nextInstallment(widget.ledger, loan.id),
    };
    final totals = <String, int>{};
    for (final loan in active) {
      totals[loan.currency] =
          (totals[loan.currency] ?? 0) + loan.outstandingMinor;
    }
    final main = totals.containsKey('RWF') ? 'RWF' : totals.keys.firstOrNull;
    final others = [
      for (final MapEntry(key: currency, value: minor) in totals.entries)
        if (currency != main) formatMoney(minor, currency),
    ];
    final soonest = active
        .where((loan) => nextDue.containsKey(loan.id))
        .fold<Loan?>(
          null,
          (best, loan) =>
              best == null ||
                  nextDue[loan.id]!.dueOn.isBefore(nextDue[best.id]!.dueOn)
              ? loan
              : best,
        );
    Future<void> add() => _open(
      LoanFormScreen(
        ledger: widget.ledger,
        direction: _direction,
        now: widget.now,
      ),
    );
    final directionPicker = SegmentedButton<LoanDirection>(
      showSelectedIcon: false,
      segments: const [
        ButtonSegment(value: LoanDirection.borrowed, label: Text('You owe')),
        ButtonSegment(value: LoanDirection.lent, label: Text('Owed to you')),
      ],
      selected: {_direction},
      onSelectionChanged: (selection) => setState(() {
        _direction = selection.single;
        _showClosed = false;
        _load();
      }),
    );
    final total = _isLent ? 'Total owed to you' : 'Total left to repay';
    void openLoan(Loan loan) => _open(
      LoanDetailScreen(
        payments: widget.payments,
        ledger: widget.ledger,
        loanId: loan.id,
        now: widget.now,
      ),
    );
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Loans', style: TungaText.screenTitle),
      ),
      floatingActionButton: _loans.isEmpty
          ? null
          : AddButton(
              tooltip: _isLent ? 'Add money lent' : 'Add loan',
              onPressed: add,
            ),
      body: SafeArea(
        child: _loans.isEmpty
            ? Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(TungaSpacing.screen),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      directionPicker,
                      const SizedBox(height: TungaSpacing.screen * 2),
                      Icon(
                        Icons.account_balance_outlined,
                        size: 48,
                        color: TungaColors.primary,
                      ),
                      const SizedBox(height: TungaSpacing.screen),
                      Text(
                        _isLent ? 'Nobody owes you yet' : 'Know what you owe',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: TungaSpacing.base),
                      Text(
                        _isLent
                            ? 'Add money you lent, and texts of them repaying '
                                  'you are offered to count towards it.'
                            : 'Add a loan to see what you still owe as you '
                                  'pay it back.',
                        textAlign: TextAlign.center,
                        style: TungaText.bodySmall,
                      ),
                      const SizedBox(height: TungaSpacing.screen),
                      FilledButton(
                        onPressed: add,
                        child: Text(_isLent ? 'Add money lent' : 'Add a loan'),
                      ),
                      if (_payouts.isNotEmpty) ...[
                        const SizedBox(height: TungaSpacing.screen + 8),
                        SpottedCard(
                          rows: [
                            for (final payout in _payouts)
                              SpottedRow(
                                icon: Icons.south_west,
                                title: 'From ${payout.lender}',
                                detail:
                                    '${formatMoney(payout.amountMinor, payout.currency)} '
                                    'on ${formatDate(payout.occurredAt.toLocal())}',
                                action: 'Add this loan',
                                onTap: () => _open(
                                  LoanFormScreen(
                                    ledger: widget.ledger,
                                    payout: payout,
                                    now: widget.now,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  TungaSpacing.gutter,
                  TungaSpacing.base,
                  TungaSpacing.gutter,
                  TungaSpacing.fabClearance,
                ),
                children: staggered([
                  directionPicker,
                  const SizedBox(height: TungaSpacing.screen),
                  if (main != null) ...[
                    if (combinedTotal(
                          totals,
                          widget.ledger.reportingCurrency,
                          widget.ledger.rates,
                        )
                        case final combined?)
                      HeroFigure(
                        overline: total,
                        minor: combined.total.minor,
                        currency: combined.total.currency,
                        caption: [
                          active.length == 1
                              ? 'Across 1 loan'
                              : 'Across ${active.length} loans',
                          'at today\'s rates',
                        ].join(' · '),
                      )
                    else
                      HeroFigure(
                        overline: total,
                        minor: totals[main]!,
                        currency: main,
                        caption: [
                          active.length == 1
                              ? 'Across 1 loan'
                              : 'Across ${active.length} loans',
                          if (others.isNotEmpty) 'plus ${others.join(', ')}',
                        ].join(' · '),
                      ),
                    const SizedBox(height: TungaSpacing.screen + 8),
                  ],
                  if (soonest != null) ...[
                    _NextLoanPayment(
                      loan: soonest,
                      installment: nextDue[soonest.id]!,
                      today: today,
                      onTap: () => openLoan(soonest),
                    ),
                    const SizedBox(height: TungaSpacing.screen + 12),
                  ],
                  SectionHeading(_isLent ? 'Owed to you' : 'Your loans'),
                  if (hasClosed) ...[
                    Wrap(
                      spacing: TungaSpacing.base,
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
                    const SizedBox(height: TungaSpacing.base + 4),
                  ],
                  if (shown.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Text(
                        _showClosed ? 'No closed loans.' : 'No active loans.',
                        style: TungaText.bodySmall,
                      ),
                    )
                  else ...[
                    for (final loan in shown) ...[
                      Divider(color: TungaColors.border, height: 1),
                      _LoanRow(
                        loan: loan,
                        today: today,
                        nextDue: nextDue[loan.id],
                        onTap: () => openLoan(loan),
                      ),
                    ],
                    Divider(color: TungaColors.border, height: 1),
                  ],
                ]),
              ),
      ),
    );
  }
}

/// The loan installment due soonest, across all the loans.
class _NextLoanPayment extends StatelessWidget {
  const _NextLoanPayment({
    required this.loan,
    required this.installment,
    required this.today,
    required this.onTap,
  });

  final Loan loan;
  final Occurrence installment;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isLate = installment.dueOn.isBefore(today);
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final amount = Text(
      formatMoney(installment.remainingMinor, loan.currency),
      style: TungaText.figure,
    );
    return FigureCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(
        horizontal: TungaSpacing.screen + 4,
        vertical: TungaSpacing.screen,
      ),
      child: Row(
        children: [
          Icon(
            Icons.calendar_today_outlined,
            size: 20,
            color: isLate ? TungaColors.warningText : TungaColors.primary,
          ),
          const SizedBox(width: TungaSpacing.screen),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: isLate
                            ? (loan.isLent ? 'Was expected ' : 'Was due ')
                            : (loan.isLent
                                  ? 'Next repayment '
                                  : 'Next payment '),
                      ),
                      TextSpan(
                        text: dayLabel(installment.dueOn, today: today),
                        style: TextStyle(
                          color: isLate
                              ? TungaColors.warningText
                              : TungaColors.text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      TextSpan(text: ' · ${loan.name}'),
                    ],
                  ),
                  style: TungaText.bodySmall.copyWith(fontSize: 14),
                ),
                if (stacked) ...[const SizedBox(height: 4), amount],
              ],
            ),
          ),
          if (!stacked) ...[const SizedBox(width: TungaSpacing.base), amount],
        ],
      ),
    );
  }
}

class _LoanRow extends StatelessWidget {
  const _LoanRow({
    required this.loan,
    required this.today,
    required this.onTap,
    this.nextDue,
  });

  final Loan loan;
  final DateTime today;
  final Occurrence? nextDue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final money = formatMoney(loan.outstandingMinor, loan.currency);
    final original = loan.originalMinor;
    final repaid = original == null || original <= 0
        ? null
        : ((original - loan.outstandingMinor) / original).clamp(0.0, 1.0);
    final next = nextDue;
    final isLate = next != null && next.dueOn.isBefore(today);
    final dueText = next == null
        ? (loan.outstandingMinor <= 0
              ? Text(
                  'Repaid',
                  style: _small.copyWith(color: TungaColors.primary),
                )
              : null)
        : Text(
            isLate
                ? 'Was due ${dayLabel(next.dueOn, today: today)}'
                : 'Next due ${dayLabel(next.dueOn, today: today)}',
            style: _small.copyWith(
              color: isLate ? TungaColors.warningText : null,
            ),
          );
    final subtitle = [
      if (loan.status == LoanStatus.closed) 'Closed',
      if (loan.isLent) 'Lent to ${loan.lender}' else loan.lender,
      if (loan.rate case final rate?) '$rate% a year',
    ].join(' · ');
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTile(
              loan.isLent
                  ? Icons.handshake_outlined
                  : mobileWalletProviders.contains(loan.repaidFromProvider)
                  ? Icons.phone_android_outlined
                  : Icons.account_balance_outlined,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The lender's line has the width beside `left`, not just
                  // beside the amount.
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(loan.name, style: TungaText.body)),
                      if (!stacked) ...[
                        const SizedBox(width: TungaSpacing.base),
                        Text(money, style: TungaText.figure),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: Text(subtitle, style: _small)),
                      if (!stacked) ...[
                        const SizedBox(width: TungaSpacing.base),
                        Text('left', style: _small),
                      ],
                    ],
                  ),
                  if (stacked) ...[
                    const SizedBox(height: 2),
                    Text('$money left', style: TungaText.figure),
                  ],
                  if (repaid != null && loan.status == LoanStatus.active) ...[
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Grow(
                        builder: (context, t) => LinearProgressIndicator(
                          value: repaid * t,
                          minHeight: 6,
                          backgroundColor: TungaColors.raised,
                          color: TungaColors.primary,
                          semanticsLabel: 'Repaid',
                        ),
                      ),
                    ),
                    const SizedBox(height: TungaSpacing.base),
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      spacing: TungaSpacing.base,
                      children: [
                        Text(
                          '${(repaid * 100).round()}% repaid',
                          style: _small,
                        ),
                        ?dueText,
                      ],
                    ),
                  ] else if (dueText != null) ...[
                    const SizedBox(height: 2),
                    dueText,
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------------- Form

/// Adds a loan, already had or received now, or changes one's details. A
/// loan to someone else is added already lent, lent now, or from a payment
/// already recorded.
class LoanFormScreen extends StatefulWidget {
  const LoanFormScreen({
    super.key,
    required this.ledger,
    this.loan,
    this.payout,
    this.lentPayment,
    this.direction = LoanDirection.borrowed,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final Loan? loan;

  /// Money already received by text that becomes this new loan.
  final LoanPayout? payout;

  /// A payment already recorded that was money lent, which becomes this new
  /// loan to someone.
  final ActivityItem? lentPayment;

  /// Which way a new loan goes. An existing loan keeps its own.
  final LoanDirection direction;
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

  final _beneficiaryMenu = MenuController();

  late String _currency = widget.loan?.currency ?? 'RWF';

  /// For a new loan: received now, or for a loan to someone, lent now.
  bool _receivedNow = false;
  late final bool _isLent =
      widget.loan?.isLent ??
      (widget.lentPayment != null || widget.direction == LoanDirection.lent);

  /// For a loan to someone, the saved beneficiary who borrowed it.
  late String _beneficiaryId = widget.loan?.beneficiaryId ?? _noBeneficiary;
  static const String _noBeneficiary = '';
  late bool _throughMoMo = widget.loan?.repaidFromProvider == 'MTN MoMo';
  String? _accountId;
  DateTime? _maturity;

  /// For a loan already had: the last repayment before it was added, so the
  /// next one's interest can be worked out.
  DateTime? _lastRepaid;
  bool _saving = false;

  bool get _isEditing => widget.loan != null;

  @override
  void initState() {
    super.initState();
    if (widget.payout case final payout?) {
      _name.text = payout.lender;
      _lender.text = payout.lender;
      _currency = payout.currency;
      _throughMoMo = true;
    }
    if (widget.lentPayment case final payment?) {
      final to = payment.counterpartyName?.trim();
      if (to != null && to.isNotEmpty) {
        _lender.text = to;
        _name.text = 'Loan to $to';
      }
      _currency = _paymentLine(payment)?.currency ?? _currency;
    }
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
    _lastRepaid = loan.interestFrom;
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

  /// What [payment] paid out of an account, without its fee.
  static ActivityLine? _paymentLine(ActivityItem payment) => payment.lines
      .where((line) => !line.isFee && line.amountMinor < 0)
      .firstOrNull;

  String? get _beneficiary =>
      _beneficiaryId == _noBeneficiary ? null : _beneficiaryId;

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final loan = widget.loan;
      if (widget.lentPayment case final payment?) {
        widget.ledger.addLoan(
          name: _name.text,
          lender: _lender.text,
          currency: _currency,
          outstandingMinor: 0,
          direction: LoanDirection.lent,
          beneficiaryId: _beneficiary,
          lentTransactionId: payment.id,
          rate: _rate.text,
          maturityOn: _maturity,
          installmentMinor: _optional(_installment),
          note: _note.text,
        );
      } else if (loan == null && _isLent) {
        widget.ledger.addLoan(
          name: _name.text,
          lender: _lender.text,
          currency: _currency,
          outstandingMinor: parseAmount(_amount.text, _currency)!,
          direction: LoanDirection.lent,
          beneficiaryId: _beneficiary,
          lentFromAccountId: _receivedNow ? _accountId : null,
          feeMinor: _receivedNow ? (_optional(_fee) ?? 0) : 0,
          originalMinor: _receivedNow ? null : _optional(_original),
          rate: _rate.text,
          maturityOn: _maturity,
          installmentMinor: _optional(_installment),
          note: _note.text,
          interestFrom: _receivedNow ? null : _lastRepaid,
        );
      } else if (widget.payout case final payout?) {
        widget.ledger.addLoan(
          name: _name.text,
          lender: _lender.text,
          currency: payout.currency,
          outstandingMinor: payout.amountMinor,
          rate: _rate.text,
          maturityOn: _maturity,
          installmentMinor: _optional(_installment),
          repaidFromProvider: _throughMoMo ? 'MTN MoMo' : null,
          note: _note.text,
          payoutTransactionId: payout.transactionId,
        );
      } else if (loan == null) {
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
          repaidFromProvider: _throughMoMo ? 'MTN MoMo' : null,
          note: _note.text,
          interestFrom: _receivedNow ? null : _lastRepaid,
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
          repaidFromProvider: _throughMoMo ? 'MTN MoMo' : null,
          note: _note.text,
          interestFrom: _lastRepaid,
          beneficiaryId: _beneficiary,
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
    const gap = SizedBox(height: TungaSpacing.screen);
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
    final beneficiaries = _isLent
        ? widget.ledger.beneficiaries.active()
        : const <Beneficiary>[];
    if (!beneficiaries.any((b) => b.id == _beneficiaryId)) {
      _beneficiaryId = _noBeneficiary;
    }
    final payment = widget.lentPayment;
    final paid = payment == null ? null : _paymentLine(payment);
    final fixedAmount = widget.payout != null || payment != null;
    return MenuBackGuard(
      menus: [_currencyMenu, _accountMenu, _beneficiaryMenu],
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            _isEditing
                ? 'Edit loan'
                : _isLent
                ? 'Money lent'
                : 'New loan',
          ),
        ),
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
                  validator: required,
                ),
                gap,
                TextFormField(
                  controller: _lender,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: _isLent ? 'Borrower' : 'Lender',
                    helperText: _isLent
                        ? 'As their name shows in your texts, so their '
                              'repayments can be found'
                        : null,
                  ),
                  validator: required,
                ),
                if (beneficiaries.isNotEmpty) ...[
                  gap,
                  TungaDropdownField<String>(
                    label: 'Saved beneficiary (optional)',
                    menuController: _beneficiaryMenu,
                    value: _beneficiaryId,
                    entries: {
                      _noBeneficiary: 'None',
                      for (final beneficiary in beneficiaries)
                        beneficiary.id: beneficiary.displayName,
                    },
                    onSelected: (value) => setState(
                      () => _beneficiaryId = value ?? _noBeneficiary,
                    ),
                  ),
                ],
                if (payment != null && paid != null) ...[
                  gap,
                  Text(
                    'Lent ${formatMoney(-paid.amountMinor, paid.currency)} '
                    'from ${paid.accountName} on '
                    '${dayLabel(rwandaToday(payment.occurredAt), today: today)}',
                    style: TungaText.bodySmall,
                  ),
                ] else if (widget.payout case final payout?) ...[
                  gap,
                  Text(
                    'Received ${formatMoney(payout.amountMinor, payout.currency)} '
                    'into ${widget.ledger.account(payout.accountId).name} on '
                    '${dayLabel(dayOf(payout.occurredAt.toUtc().add(const Duration(hours: 2))), today: today)}',
                    style: TungaText.bodySmall,
                  ),
                ] else if (!_isEditing) ...[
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
                  gap,
                  SegmentedButton<bool>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: false,
                        label: Text(
                          _isLent ? 'Already lent' : 'Already have it',
                        ),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text(_isLent ? 'Lent now' : 'Received now'),
                      ),
                    ],
                    selected: {_receivedNow},
                    onSelectionChanged: (selection) =>
                        setState(() => _receivedNow = selection.single),
                  ),
                  gap,
                  AmountField(
                    label: _isLent
                        ? (_receivedNow ? 'Amount lent' : 'Still owed to you')
                        : (_receivedNow ? 'Amount received' : 'Left to repay'),
                    controller: _amount,
                    currency: _currency,
                  ),
                  if (_receivedNow) ...[
                    gap,
                    if (accounts.isEmpty)
                      Text(
                        _isLent
                            ? 'Add an account in $_currency to lend it from.'
                            : 'Add an account in $_currency to receive it into.',
                        style: TungaText.bodySmall,
                      )
                    else
                      TungaDropdownField<String>(
                        label: _isLent ? 'From' : 'Into',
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
                      label: _isLent
                          ? 'Fee to send it (optional)'
                          : 'Fee taken from it (optional)',
                      controller: _fee,
                      currency: _currency,
                      required: false,
                    ),
                  ],
                ],
                if (!fixedAmount && (_isEditing || !_receivedNow)) ...[
                  gap,
                  AmountField(
                    label: _isLent ? 'Lent (optional)' : 'Borrowed (optional)',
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
                if (!fixedAmount && (_isEditing || !_receivedNow)) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Last repaid on a date'),
                    subtitle: const Text(
                      'So the next repayment\'s interest can be worked out',
                    ),
                    value: _lastRepaid != null,
                    onChanged: (known) =>
                        setState(() => _lastRepaid = known ? today : null),
                  ),
                  if (_lastRepaid case final last?)
                    DateField(
                      label: 'Last repaid on',
                      value: last,
                      now: widget.now(),
                      onChanged: (value) =>
                          setState(() => _lastRepaid = dayOf(value)),
                    ),
                ],
                if (!_isLent)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Repaid through MoMo'),
                    subtitle: const Text(
                      'MoMo\'s repayment texts count towards it',
                    ),
                    value: _throughMoMo,
                    onChanged: (value) => setState(() => _throughMoMo = value),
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
                const SizedBox(height: TungaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text(
                    _isEditing
                        ? 'Save changes'
                        : _isLent
                        ? 'Add money lent'
                        : 'Add loan',
                  ),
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
    this.payments,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final String loanId;

  /// Lets an installment be paid through tunga. Without it, installments are
  /// only recorded.
  final PaymentOrchestrator? payments;
  final DateTime Function() now;

  @override
  State<LoanDetailScreen> createState() => _LoanDetailScreenState();
}

class _LoanDetailScreenState extends State<LoanDetailScreen> {
  late Loan _loan;
  List<LoanRepayment> _repayments = const [];
  List<Occurrence> _due = const [];
  PlannedPayment? _plan;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _loan = widget.ledger.loan(widget.loanId);
    _repayments = widget.ledger.loanRepayments(widget.loanId);
    _plan = widget.ledger.loanPlan(widget.loanId);
    _due = loanInstallmentsDue(widget.ledger, widget.loanId);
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
      builder: (_) => LoanSplitDialog(
        ledger: widget.ledger,
        loan: _loan,
        transactionId: repayment.transactionId,
      ),
    );
    if (done == true) _reload();
  }

  /// Records a repayment, for [installment] when given.
  void _record([Occurrence? installment]) => _open(
    RepaymentFormScreen(
      ledger: widget.ledger,
      loan: _loan,
      installment: installment,
      now: widget.now,
    ),
  );

  /// Pays [installment] through tunga, where it can pay in the loan's
  /// currency; null where it can't.
  VoidCallback? _payment(Occurrence installment) {
    final payments = widget.payments;
    final plan = _plan;
    // A borrower's installments are money coming in: nothing to pay.
    if (_loan.isLent ||
        payments == null ||
        plan == null ||
        !canPayFrom(widget.ledger, _loan.currency)) {
      return null;
    }
    return () => _open(
      payScreenFor(
        widget.ledger,
        payments,
        plan,
        installment,
        beneficiaryOf(widget.ledger, plan),
      ),
    );
  }

  void _editSchedule() => _open(
    InstallmentFormScreen(ledger: widget.ledger, loan: _loan, now: widget.now),
  );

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
    final isActive = loan.status == LoanStatus.active;
    final original = loan.originalMinor;
    final repaid = original == null ? null : original - loan.outstandingMinor;
    final next = isActive ? _due.firstOrNull : null;
    final later = isActive ? _due.skip(1).toList() : const <Occurrence>[];
    final terms = [
      if (loan.installmentMinor case final installment?)
        '${money(installment)} a month',
      if (loan.rate case final rate?) '$rate% a year',
    ].join(' · ');
    const sectionGap = SizedBox(height: TungaSpacing.screen + 12);
    final interestLabel = loan.isLent
        ? 'Interest received'
        : 'Interest and fees paid';
    final recordLabel = loan.isLent
        ? 'Record money received'
        : 'Record repayment';
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(loan.name, style: TungaText.screenTitle),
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
                value: isActive,
                child: Text(isActive ? 'Close' : 'Reopen'),
              ),
            ],
          ),
          const SizedBox(width: TungaSpacing.fine),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            TungaSpacing.gutter,
            TungaSpacing.base,
            TungaSpacing.gutter,
            TungaSpacing.screen,
          ),
          children: staggered([
            HeroFigure(
              overline: loan.isLent
                  ? (isActive ? 'Owed to you' : 'Closed · owed to you')
                  : (isActive ? 'Left to repay' : 'Closed · left to repay'),
              minor: loan.outstandingMinor,
              currency: loan.currency,
              caption: loan.isLent
                  ? (original == null
                        ? 'Lent to ${loan.lender}'
                        : 'of ${money(original)} lent to ${loan.lender}')
                  : (original == null
                        ? 'Borrowed from ${loan.lender}'
                        : 'of ${money(original)} borrowed from ${loan.lender}'),
            ),
            if (original != null && original > 0) ...[
              const SizedBox(height: TungaSpacing.screen),
              ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: Grow(
                  builder: (context, t) => LinearProgressIndicator(
                    value: (repaid! / original).clamp(0.0, 1.0) * t,
                    minHeight: 6,
                    backgroundColor: TungaColors.raised,
                    color: TungaColors.primary,
                  ),
                ),
              ),
            ],
            if (original != null || terms.isNotEmpty) ...[
              const SizedBox(height: TungaSpacing.base),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: TungaSpacing.base,
                children: [
                  if (original != null && original > 0)
                    Text.rich(
                      TextSpan(
                        children: [
                          TextSpan(
                            text:
                                '${(repaid! * 100 / original).clamp(0, 100).round()}%',
                            style: _small.copyWith(
                              color: TungaColors.text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const TextSpan(text: ' repaid'),
                        ],
                      ),
                      style: _small,
                    ),
                  if (terms.isNotEmpty) Text(terms, style: _small),
                ],
              ),
            ],
            if (repaid != null || interest > 0) ...[
              const SizedBox(height: TungaSpacing.screen),
              Divider(color: TungaColors.border, height: 1),
              // At large text, one above the other so the figures stay whole.
              if (MediaQuery.textScalerOf(context).scale(1) > 1.5) ...[
                if (repaid != null) _Stat('Principal repaid', money(repaid)),
                if (repaid != null && interest > 0)
                  Divider(color: TungaColors.border, height: 1),
                if (interest > 0) _Stat(interestLabel, money(interest)),
              ] else
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (repaid != null)
                        Expanded(
                          child: _Stat('Principal repaid', money(repaid)),
                        ),
                      if (repaid != null && interest > 0)
                        VerticalDivider(
                          color: TungaColors.border,
                          width: TungaSpacing.screen * 2,
                          indent: 14,
                          endIndent: 14,
                        ),
                      if (interest > 0)
                        Expanded(child: _Stat(interestLabel, money(interest))),
                    ],
                  ),
                ),
              Divider(color: TungaColors.border, height: 1),
            ],
            const SizedBox(height: TungaSpacing.screen + 8),
            if (next != null)
              _NextPayment(
                installment: next,
                today: today,
                isLent: loan.isLent,
                amount: money(next.remainingMinor),
                onRecord: () => _record(next),
                onPay: _payment(next),
              )
            else if (isActive) ...[
              FilledButton(onPressed: _record, child: Text(recordLabel)),
              if (_plan == null) ...[
                const SizedBox(height: TungaSpacing.base),
                OutlinedButton(
                  onPressed: _editSchedule,
                  child: const Text('Set up installments'),
                ),
              ],
            ],
            if (_plan != null && isActive) ...[
              sectionGap,
              SectionHeading(
                next == null ? 'Installments' : 'Later',
                action: ('Edit schedule', _editSchedule),
              ),
              if (later.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    next == null ? 'None left.' : 'None after this one.',
                    style: TungaText.bodySmall,
                  ),
                )
              else
                for (final occurrence in later) ...[
                  Divider(color: TungaColors.border, height: 1),
                  _LaterRow(
                    installment: occurrence,
                    today: today,
                    amount: money(occurrence.remainingMinor),
                    onPay: _payment(occurrence),
                    onRecord: () => _record(occurrence),
                  ),
                ],
            ],
            if (_repayments.isNotEmpty) ...[
              sectionGap,
              SectionHeading(
                'Repayments',
                trailing: loan.isLent
                    ? '${money(paid)} received'
                    : '${money(paid)} paid',
              ),
              for (final repayment in _repayments) ...[
                Divider(color: TungaColors.border, height: 1),
                _RepaymentRow(
                  repayment: repayment,
                  today: today,
                  money: money,
                  onTap: () => _split(repayment),
                ),
              ],
              if (_repayments.any((r) => r.isEstimated) &&
                  loan.rate != null) ...[
                Divider(color: TungaColors.border, height: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Text(
                    'Principal and interest split estimated from the '
                    '${loan.rate}% rate.',
                    style: _small,
                  ),
                ),
              ],
            ],
            sectionGap,
            Text(
              'LOAN TERMS',
              semanticsLabel: 'Loan terms',
              style: TungaText.overline,
            ),
            const SizedBox(height: TungaSpacing.base),
            for (final (label, value) in [
              (loan.isLent ? 'Borrower' : 'Lender', loan.lender),
              if (original != null)
                (loan.isLent ? 'Lent' : 'Borrowed', money(original)),
              if (loan.rate case final rate?) ('Rate', '$rate% a year'),
              if (loan.installmentMinor case final installment?)
                ('Monthly installment', money(installment)),
              if (loan.maturityOn case final maturity?)
                ('Matures', dayLabel(maturity)),
              if (loan.note case final note?) ('Note', note),
            ]) ...[
              Divider(color: TungaColors.border, height: 1),
              FactRow(label, value),
            ],
          ]),
        ),
      ),
    );
  }
}

/// Figures' labels and the lines under them.
TextStyle get _small => TungaText.bodySmall.copyWith(fontSize: 13);

/// One figure under its label, beside another.
class _Stat extends StatelessWidget {
  const _Stat(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: _small),
          const SizedBox(height: TungaSpacing.fine),
          Text(
            value,
            style: TungaText.body.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

/// The installment to deal with first, with the ways to pay it.
class _NextPayment extends StatelessWidget {
  const _NextPayment({
    required this.installment,
    required this.today,
    required this.amount,
    required this.onRecord,
    this.isLent = false,
    this.onPay,
  });

  final Occurrence installment;
  final DateTime today;

  /// The borrower repays the person, rather than the other way round.
  final bool isLent;
  final String amount;
  final VoidCallback onRecord;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final isLate = installment.dueOn.isBefore(today);
    const buttonSize = Size(0, TungaSpacing.touchTarget);
    return Container(
      padding: const EdgeInsets.all(TungaSpacing.screen + 4),
      decoration: BoxDecoration(
        color: cardFill(context),
        borderRadius: BorderRadius.circular(TungaSpacing.cardRadius),
        border: Border.all(color: TungaColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isLent ? 'NEXT REPAYMENT' : 'NEXT PAYMENT',
            semanticsLabel: isLent ? 'Next repayment' : 'Next payment',
            style: TungaText.overline,
          ),
          const SizedBox(height: TungaSpacing.fine),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: TungaSpacing.base,
            children: [
              Text(
                dayLabel(installment.dueOn, today: today),
                style: TungaText.sectionTitle.copyWith(fontSize: 22),
              ),
              Text(
                amount,
                style: TungaText.body.copyWith(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            dueIn(installment.dueOn, today),
            style: TungaText.bodySmall.copyWith(
              color: isLate ? TungaColors.warningText : TungaColors.primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: TungaSpacing.screen),
          Row(
            children: [
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: onRecord,
                  style: FilledButton.styleFrom(minimumSize: buttonSize),
                  child: FittedBox(
                    child: Text(
                      isLent ? 'Record money received' : 'Record repayment',
                    ),
                  ),
                ),
              ),
              if (onPay case final pay?) ...[
                const SizedBox(width: TungaSpacing.base + 4),
                Expanded(
                  child: OutlinedButton(
                    onPressed: pay,
                    style: OutlinedButton.styleFrom(minimumSize: buttonSize),
                    child: const Text('Pay'),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// An installment after the next one.
class _LaterRow extends StatelessWidget {
  const _LaterRow({
    required this.installment,
    required this.today,
    required this.amount,
    required this.onRecord,
    this.onPay,
  });

  final Occurrence installment;
  final DateTime today;
  final String amount;
  final VoidCallback onRecord;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    final isLate = installment.dueOn.isBefore(today);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isLate
                      ? 'Was due ${dayLabel(installment.dueOn, today: today)}'
                      : dayLabel(installment.dueOn, today: today),
                  style: TungaText.body.copyWith(
                    color: isLate ? TungaColors.warningText : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(amount, style: TungaText.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: TungaSpacing.base),
          OutlinedButton(
            onPressed: onPay ?? onRecord,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, TungaSpacing.tapTarget),
              padding: const EdgeInsets.symmetric(horizontal: 20),
            ),
            child: Text(onPay == null ? 'Record' : 'Pay'),
          ),
        ],
      ),
    );
  }
}

/// A repayment, with how much of it was principal. Tapping it corrects the
/// split with the lender's figure.
class _RepaymentRow extends StatelessWidget {
  const _RepaymentRow({
    required this.repayment,
    required this.today,
    required this.money,
    required this.onTap,
  });

  final LoanRepayment repayment;
  final DateTime today;
  final String Function(int minor) money;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final principal = repayment.principalMinor;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: TungaSpacing.base,
              children: [
                Text(
                  dayLabel(rwandaToday(repayment.occurredAt), today: today),
                  style: TungaText.body,
                ),
                Text(
                  money(repayment.paidMinor),
                  style: TungaText.body.copyWith(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            const SizedBox(height: TungaSpacing.base),
            ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: LinearProgressIndicator(
                value: principal == null || repayment.paidMinor == 0
                    ? 0
                    : (principal / repayment.paidMinor).clamp(0.0, 1.0),
                minHeight: 4,
                backgroundColor: TungaColors.raised,
                color: TungaColors.primary,
                semanticsLabel: 'Principal share',
              ),
            ),
            const SizedBox(height: TungaSpacing.base),
            Text(
              principal == null
                  ? 'Split needed'
                  : 'Principal ${money(principal)} · '
                        'Interest ${money(repayment.interestMinor!)}',
              style: _small.copyWith(
                color: principal == null ? TungaColors.warningText : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// How much of a repayment lowered the loan: what the lender says is left
/// after it, or the principal itself.
class LoanSplitDialog extends StatefulWidget {
  const LoanSplitDialog({
    super.key,
    required this.ledger,
    required this.loan,
    required this.transactionId,
  });

  final Ledger ledger;
  final Loan loan;
  final String transactionId;

  @override
  State<LoanSplitDialog> createState() => LoanSplitDialogState();
}

class LoanSplitDialogState extends State<LoanSplitDialog> {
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
        transactionId: widget.transactionId,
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
      title: Text(
        widget.loan.isLent ? 'How much was principal' : 'What the lender says',
      ),
      content: Form(
        key: _key,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SegmentedButton<bool>(
              showSelectedIcon: false,
              segments: [
                ButtonSegment(
                  value: false,
                  label: Text(
                    widget.loan.isLent ? 'Still owed after' : 'Balance after',
                  ),
                ),
                const ButtonSegment(value: true, label: Text('Principal')),
              ],
              selected: {_byPrincipal},
              onSelectionChanged: (selection) =>
                  setState(() => _byPrincipal = selection.single),
            ),
            const SizedBox(height: TungaSpacing.screen),
            AmountField(
              label: _byPrincipal
                  ? 'Principal'
                  : widget.loan.isLent
                  ? 'Still owed after'
                  : 'Balance after',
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
/// the lender shows after it, the loan goes down by the principal. For a loan
/// to someone, it records the borrower's repayment into one of the person's
/// accounts.
class RepaymentFormScreen extends StatefulWidget {
  const RepaymentFormScreen({
    super.key,
    required this.ledger,
    required this.loan,
    this.installment,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final Loan loan;

  /// The installment this pays, which it settles.
  final Occurrence? installment;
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

  /// For a repayment not made for an installment, where it goes.
  _ApplyTo _applyTo = _ApplyTo.nextInstallment;

  /// The next installment still waiting, when the loan has them.
  late final Occurrence? _next = widget.installment == null
      ? _nextInstallment(widget.ledger, widget.loan.id)
      : null;

  @override
  void initState() {
    super.initState();
    final amount =
        widget.installment?.remainingMinor ?? widget.loan.installmentMinor;
    if (amount != null) {
      _amount.text = formatAmount(amount, widget.loan.currency);
    }
    if (_next == null) _applyTo = _ApplyTo.nothing;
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
    final amount = parseAmount(_amount.text, currency)!;
    final extra = widget.installment == null && _applyTo == _ApplyTo.extra;
    try {
      // The repayment and the installment it settles are saved together.
      widget.ledger.atomically(() {
        final paid = widget.ledger.recordLoanRepayment(
          loanId: widget.loan.id,
          accountId: _accountId!,
          amountMinor: amount,
          balanceAfterMinor: extra || after.isEmpty
              ? null
              : parseAmount(after, currency),
          principalMinor: extra ? amount : null,
          idempotencyKey: _idempotencyKey,
          occurredAt: occurredAtOn(_date, widget.now()),
        );
        final settles =
            widget.installment ??
            (_applyTo == _ApplyTo.nextInstallment ? _next : null);
        if (settles != null) {
          widget.ledger.plans.settleWith(
            planId: settles.planId,
            dueOn: settles.dueOn,
            transactionId: paid,
            amountMinor: amount,
          );
        }
      });
      Navigator.of(context).pop(true);
    } on LedgerException catch (error) {
      _failed(error.message);
    } on PlannedException catch (error) {
      _failed(error.message);
    }
  }

  void _failed(String message) {
    setState(() => _saving = false);
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: TungaSpacing.screen);
    final currency = widget.loan.currency;
    final isLent = widget.loan.isLent;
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
        appBar: AppBar(
          title: Text(
            isLent
                ? (widget.installment == null
                      ? 'Record money received'
                      : 'Installment received')
                : (widget.installment == null
                      ? 'Record repayment'
                      : 'Pay installment'),
          ),
        ),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                if (accounts.isEmpty)
                  Text(
                    isLent
                        ? 'Add an account in $currency to receive it into.'
                        : 'Add an account in $currency to repay from.',
                    style: TungaText.bodySmall,
                  )
                else
                  TungaDropdownField<String>(
                    label: isLent ? 'Into' : 'From',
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
                  label: isLent ? 'Amount received' : 'Amount paid',
                  controller: _amount,
                  currency: currency,
                ),
                if (_next case final next?) ...[
                  gap,
                  Text('Counts as', style: TungaText.bodySmall),
                  RadioGroup<_ApplyTo>(
                    groupValue: _applyTo,
                    onChanged: (value) =>
                        setState(() => _applyTo = value ?? _applyTo),
                    child: Column(
                      children: [
                        for (final (choice, label) in [
                          (
                            _ApplyTo.nextInstallment,
                            'The installment due ${dayLabel(next.dueOn)}',
                          ),
                          (_ApplyTo.extra, 'Extra, all off the principal'),
                          (_ApplyTo.nothing, 'Neither, for now'),
                        ])
                          RadioListTile<_ApplyTo>(
                            contentPadding: EdgeInsets.zero,
                            title: Text(label),
                            value: choice,
                          ),
                      ],
                    ),
                  ),
                ],
                if (widget.installment != null ||
                    _applyTo != _ApplyTo.extra) ...[
                  gap,
                  AmountField(
                    label: isLent
                        ? 'Still owed after (optional)'
                        : 'Balance after (optional)',
                    controller: _balanceAfter,
                    currency: currency,
                    required: false,
                    helperText: widget.loan.rate != null
                        ? 'Worked out from the rate if left empty'
                        : isLent
                        ? 'Leave empty if it was all principal'
                        : 'What your lender says is left after it',
                  ),
                ],
                gap,
                DateField(
                  label: 'Date',
                  value: _date,
                  now: widget.now(),
                  onChanged: (value) => setState(() => _date = value),
                ),
                const SizedBox(height: TungaSpacing.screen * 1.5),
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

/// Where a repayment not made for an installment goes.
enum _ApplyTo { nextInstallment, extra, nothing }

/// [loanId]'s next installment still waiting for money, overdue first.
Occurrence? _nextInstallment(Ledger ledger, String loanId) {
  final plan = ledger.loanPlan(loanId);
  if (plan == null || plan.status == PlanStatus.archived) return null;
  final today = ledger.plans.today;
  return ledger.plans
      .occurrences(
        from: plan.schedules.first.startsOn,
        to: today.add(const Duration(days: 400)),
        planId: plan.id,
      )
      .where((occurrence) => occurrence.status.isOpen)
      .firstOrNull;
}

/// The occurrences of [loanId]'s installments still waiting: those overdue,
/// then the next [ahead].
List<Occurrence> loanInstallmentsDue(
  Ledger ledger,
  String loanId, {
  int ahead = 3,
}) {
  final plan = ledger.loanPlan(loanId);
  if (plan == null || plan.status == PlanStatus.archived) return const [];
  final today = ledger.plans.today;
  final open = ledger.plans
      .occurrences(
        from: plan.schedules.first.startsOn,
        to: today.add(const Duration(days: 400)),
        planId: plan.id,
      )
      .where((occurrence) => occurrence.status.isOpen)
      .toList();
  return [
    ...open.where((o) => o.dueOn.isBefore(today)),
    ...open.where((o) => !o.dueOn.isBefore(today)).take(ahead),
  ];
}

/// Sets a loan's installments: how much, from when, and until when.
class InstallmentFormScreen extends StatefulWidget {
  const InstallmentFormScreen({
    super.key,
    required this.ledger,
    required this.loan,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final Loan loan;
  final DateTime Function() now;

  @override
  State<InstallmentFormScreen> createState() => _InstallmentFormScreenState();
}

class _InstallmentFormScreenState extends State<InstallmentFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amount = TextEditingController();
  late final DateTime _today = rwandaToday(widget.now());
  late DateTime _first = _today;
  late DateTime? _ends = widget.loan.maturityOn;
  final _accountMenu = MenuController();
  List<TrackedAccount> _accounts = const [];
  String _accountId = _noAccount;
  bool _saving = false;

  static const String _noAccount = '';

  @override
  void initState() {
    super.initState();
    final plan = widget.ledger.loanPlan(widget.loan.id);
    _accounts = [
      for (final account in widget.ledger.accounts())
        if (account.kind == LedgerAccountKind.asset &&
            account.currency == widget.loan.currency)
          account,
    ];
    if (plan?.sourceAccountId case final id?
        when _accounts.any((account) => account.id == id)) {
      _accountId = id;
    }
    final amount = plan?.schedule.amountMinor ?? widget.loan.installmentMinor;
    if (amount != null) {
      _amount.text = formatAmount(amount, widget.loan.currency);
    }
    if (plan != null) {
      _first =
          _nextInstallment(widget.ledger, widget.loan.id)?.dueOn ??
          plan.schedule.startsOn;
      _ends = plan.schedule.endsOn ?? _ends;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  void _save() {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      widget.ledger.setLoanInstallments(
        loanId: widget.loan.id,
        amountMinor: parseAmount(_amount.text, widget.loan.currency)!,
        firstDueOn: _first,
        endsOn: _ends,
        sourceAccountId: _accountId == _noAccount ? null : _accountId,
      );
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
    final later = _today.add(const Duration(days: 365 * 40));
    return MenuBackGuard(
      menus: [_accountMenu],
      child: Scaffold(
        appBar: AppBar(title: const Text('Installments')),
        body: SafeArea(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(TungaSpacing.screen),
              children: [
                AmountField(
                  label: 'Monthly installment',
                  controller: _amount,
                  currency: widget.loan.currency,
                ),
                gap,
                DateField(
                  label: 'Next due on',
                  value: _first,
                  now: widget.now(),
                  firstDate: DateTime(2000),
                  lastDate: later,
                  onChanged: (value) => setState(() => _first = dayOf(value)),
                ),
                if (_accounts.isNotEmpty) ...[
                  gap,
                  TungaDropdownField<String>(
                    label: widget.loan.isLent
                        ? 'Received into (optional)'
                        : 'Pay from (optional)',
                    menuController: _accountMenu,
                    value: _accountId,
                    entries: {
                      _noAccount: widget.loan.isLent
                          ? 'Any account'
                          : 'Choose when paying',
                      for (final account in _accounts) account.id: account.name,
                    },
                    icons: {
                      for (final account in _accounts)
                        account.id: account.type.icon,
                    },
                    onSelected: (value) =>
                        setState(() => _accountId = value ?? _noAccount),
                  ),
                ],
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ends'),
                  value: _ends != null,
                  onChanged: (ends) => setState(
                    () => _ends = ends
                        ? nthDueDate(_first, Repeat.monthly, 11)
                        : null,
                  ),
                ),
                if (_ends case final ends?)
                  DateField(
                    label: 'Last due on',
                    value: ends,
                    now: widget.now(),
                    firstDate: _first,
                    lastDate: later,
                    onChanged: (value) => setState(() => _ends = dayOf(value)),
                  ),
                const SizedBox(height: TungaSpacing.screen * 1.5),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: const Text('Save installments'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
