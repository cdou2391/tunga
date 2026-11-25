import 'package:flutter/material.dart';

import '../accounts/account_labels.dart';
import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/ledger.dart';
import '../loans/loans_screen.dart' show LoanDetailScreen;
import '../payments/payment_orchestrator.dart';
import '../theme/ranga_theme.dart';
import '../widgets/figure_parts.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/motion.dart';
import 'debt_types.dart';
import 'debt_widgets.dart';
import 'goal_book.dart' show DebtGoals;
import 'goal_types.dart';
import 'goal_widgets.dart';

/// One loan in a debt goal: what it owed when it was added, what's been repaid
/// since, and whether it's settled.
class DebtLoanScreen extends StatefulWidget {
  const DebtLoanScreen({
    super.key,
    required this.ledger,
    required this.goalId,
    required this.loanId,
    this.payments,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final String goalId;
  final String loanId;
  final PaymentOrchestrator? payments;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  @override
  State<DebtLoanScreen> createState() => _DebtLoanScreenState();
}

class _DebtLoanScreenState extends State<DebtLoanScreen> with HidesAmounts {
  late DebtLoan _link;
  late GoalStatus _status;

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final progress = widget.ledger.goals.debt(widget.goalId);
    _status = progress.goal.status;
    _link = progress.loans.firstWhere((link) => link.loan.id == widget.loanId);
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  Future<void> _openLoan() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LoanDetailScreen(
          ledger: widget.ledger,
          loanId: widget.loanId,
          payments: widget.payments,
          now: widget.now,
        ),
      ),
    );
    _reload();
    await readPrivacy();
  }

  Future<bool> _ask(String title, String text, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(text, semanticsLabel: spokenAmount(text)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(action),
            ),
          ],
        ),
      ) ==
      true;

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Future<void> _confirm() async {
    final left = _link.outstandingMinor;
    final confirmed = await _ask(
      'Is this loan settled?',
      [
        'Confirm once the lender says it\'s paid off.',
        if (left > 0)
          '${money(left, _link.currency)} is still on record. Correct it on '
              'the loan to finish it here.',
      ].join(' '),
      'Confirm',
    );
    if (!confirmed || !mounted) return;
    try {
      widget.ledger.goals.confirmSettled(widget.loanId);
    } on GoalException catch (error) {
      _tell(error.message);
    }
    _reload();
  }

  void _revoke() {
    widget.ledger.goals.revokeSettled(widget.loanId);
    _reload();
  }

  Future<void> _remove() async {
    final confirmed = await _ask(
      'Remove this loan?',
      'It stays in Loans. Adding it back starts again from what it owes then.',
      'Remove',
    );
    if (!confirmed || !mounted) return;
    try {
      widget.ledger.goals.removeLoan(widget.goalId, widget.loanId);
      Navigator.of(context).pop();
    } on GoalException catch (error) {
      _tell(error.message);
    }
  }

  String _date(DateTime at) => formatDate(at.toLocal());

  String _split(DebtRepayment repayment) {
    if (repayment.isPartlyCorrected) return '';
    final principal = repayment.principalMinor;
    if (principal == null) return 'Split unknown';
    final amount = money(principal, _link.currency);
    return repayment.isEstimated
        ? 'About $amount principal'
        : '$amount principal';
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    final figures = link.figures;
    final since = link.since;
    final canRemove =
        _status == GoalStatus.active || _status == GoalStatus.paused;
    final titleFits = goalTitleFits(context, link.loan.name, canRemove ? 2 : 1);
    // Anything else is in the figures.
    final state = switch (link.state) {
      DebtState.settled ||
      DebtState.nothingLeft ||
      DebtState.closed => debtLoanDetail(link, isHidden: isHidden),
      _ => '',
    };
    final confirm = link.outstandingMinor > 0
        ? OutlinedButton(
            onPressed: _confirm,
            child: const Text('Confirm settled'),
          )
        : FilledButton(
            onPressed: _confirm,
            child: const Text('Confirm settled'),
          );
    final warning = debtLoanWarning(link);
    final facts = <(IconData, String, String, String?)>[
      ...debtFacts(figures, money),
      if (link.otherMinor != 0)
        (
          Icons.help_outline,
          'Other changes',
          money(link.otherMinor, link.currency),
          'The balance changed besides these repayments, so there\'s no '
              'percentage.',
        ),
      (
        Icons.flag_outlined,
        'When added',
        money(link.baselineMinor, link.currency),
        'What it owed on ${_date(link.baselineAt)}.',
      ),
      (
        Icons.fact_check_outlined,
        'Balance',
        switch (link.quality) {
          BalanceQuality.recorded => 'Recorded',
          BalanceQuality.estimated => 'Estimated',
          BalanceQuality.incomplete => 'Uncertain',
        },
        'From what Ranga recorded, not checked with the lender.',
      ),
      if (link.settlement case final settlement?)
        (
          Icons.check_circle_outline,
          'Settled',
          _date(settlement.confirmedAt),
          null,
        ),
    ];
    return Scaffold(
      appBar: goalAppBar(
        title: titleFits ? link.loan.name : 'Loan',
        actions: [
          privacyButton,
          if (canRemove)
            PopupMenuButton<bool>(
              tooltip: 'More',
              style: goalActionStyle(),
              icon: const Icon(Icons.more_vert, size: 20),
              onSelected: (_) => _remove(),
              itemBuilder: (_) => const [
                PopupMenuItem(value: true, child: Text('Remove from goal')),
              ],
            ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            RangaSpacing.gutter,
            RangaSpacing.screen,
            RangaSpacing.gutter,
            RangaSpacing.screen,
          ),
          children: staggered([
            if (!titleFits) ...[
              Text(link.loan.name, style: RangaText.sectionTitle),
              const SizedBox(height: RangaSpacing.screen),
            ],
            DebtHero(figures: figures, isHidden: isHidden),
            if (state.isNotEmpty || warning != null) ...[
              const SizedBox(height: RangaSpacing.base + 4),
              if (state.isNotEmpty)
                Text(
                  state,
                  semanticsLabel: spokenAmount(state),
                  style: RangaText.bodySmall,
                ),
              if (warning != null)
                Text(
                  warning,
                  style: RangaText.bodySmall.copyWith(
                    color: RangaColors.warningText,
                  ),
                ),
            ],
            const SizedBox(height: RangaSpacing.screen + 4),
            GoalFacts(facts),
            const SizedBox(height: RangaSpacing.screen + 4),
            if (link.isSettled)
              OutlinedButton(
                onPressed: _revoke,
                child: const Text('Not settled'),
              )
            else
              confirm,
            const SizedBox(height: RangaSpacing.base + 4),
            OutlinedButton(
              onPressed: _openLoan,
              child: const Text('Open loan'),
            ),
            if (since.isNotEmpty) ...[
              const SizedBox(height: RangaSpacing.screen + 12),
              const SectionHeading('Repayments'),
              for (final (index, repayment) in since.indexed) ...[
                if (index == 0)
                  Divider(color: RangaColors.border, height: 1)
                else
                  const GoalDivider(),
                GoalLine(
                  icon: Icons.receipt_long_outlined,
                  title: _date(repayment.occurredAt),
                  detail: _split(repayment),
                  warning: repayment.isPartlyCorrected
                      ? 'Partly corrected, not counted'
                      : null,
                  amount: money(repayment.paidMinor, link.currency),
                ),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}
