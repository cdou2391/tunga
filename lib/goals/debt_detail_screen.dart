import 'package:flutter/material.dart';

import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/ledger.dart';
import '../payments/payment_orchestrator.dart';
import '../theme/ranga_theme.dart';
import '../widgets/figure_parts.dart';
import '../widgets/hidden_amount.dart';
import '../widgets/motion.dart';
import '../accounts/account_labels.dart';
import 'debt_form_screen.dart';
import 'debt_loan_screen.dart';
import 'debt_types.dart';
import 'debt_widgets.dart';
import 'goal_book.dart' show DebtGoals;
import 'goal_types.dart';
import 'goal_widgets.dart';

/// One debt goal: how much is repaid, its loans, and which to pay off first.
class DebtDetailScreen extends StatefulWidget {
  const DebtDetailScreen({
    super.key,
    required this.ledger,
    required this.goalId,
    this.payments,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final String goalId;

  /// Lets a loan's installment be paid through Ranga, from the loan.
  final PaymentOrchestrator? payments;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  @override
  State<DebtDetailScreen> createState() => _DebtDetailScreenState();
}

class _DebtDetailScreenState extends State<DebtDetailScreen> with HidesAmounts {
  late DebtProgress _progress;

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() => _progress = widget.ledger.goals.debt(widget.goalId);

  void _reload() {
    if (mounted) setState(_load);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    _reload();
    await readPrivacy();
  }

  void _try(void Function() action) {
    try {
      action();
    } on GoalException catch (error) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(error.message)));
    }
    _reload();
  }

  Future<void> _do(GoalAction action) async {
    final goals = widget.ledger.goals;
    final id = widget.goalId;
    switch (action) {
      case GoalAction.pause:
        _try(() => goals.pause(id));
      case GoalAction.resume:
        _try(() => goals.resume(id));
      case GoalAction.complete:
        _try(() => goals.complete(id));
      case GoalAction.reopen:
        _try(() => goals.reopen(id));
      case GoalAction.restore:
        _try(() => goals.restore(id));
      case GoalAction.archive:
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Archive this goal?'),
            content: const Text('Its loans leave the goal, and stay in Loans.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('Archive'),
              ),
            ],
          ),
        );
        if (confirmed != true || !mounted) return;
        _try(() => goals.archive(id));
    }
  }

  void _openLoan(DebtLoan link) => _open(
    DebtLoanScreen(
      ledger: widget.ledger,
      goalId: widget.goalId,
      loanId: link.loan.id,
      payments: widget.payments,
      privacyStore: widget.privacyStore,
      now: widget.now,
    ),
  );

  String _date(DateTime at) => formatDate(at.toLocal());

  Widget _rule(int index) => index == 0
      ? Divider(color: RangaColors.border, height: 1)
      : const GoalDivider();

  Widget _tappable(VoidCallback onTap, Widget child) => MergeSemantics(
    child: Semantics(
      button: true,
      child: InkWell(onTap: onTap, child: child),
    ),
  );

  Widget get _chevron => Padding(
    padding: const EdgeInsets.only(left: RangaSpacing.fine),
    child: Icon(Icons.chevron_right, size: 20, color: RangaColors.tertiaryText),
  );

  /// What to put extra money on, smallest loan first.
  List<Widget> _order() {
    final snowball = _progress.snowball;
    final goal = _progress.goal;
    final isOverdue = snowball.overdue.isNotEmpty;
    final extra = goal.extraMinor;
    final first = extra == null ? null : snowball.firstFor(goal.extraCurrency!);
    // Once a loan is settled, what it took each month is free for the next.
    final freed = <String, int>{};
    for (final link in _progress.loans) {
      final installment = link.loan.installmentMinor;
      if (!link.isFinished || link.needsCheck || installment == null) continue;
      freed[link.currency] = (freed[link.currency] ?? 0) + installment;
    }

    String advice(DebtLoan link, List<DebtLoan> order) {
      final isNext = !isOverdue && link == order.first;
      final free = freed[link.currency];
      return [
        if (isNext && extra == null)
          'Put any extra here'
        else if (isNext && link == first)
          'Put ${money(extra!, goal.extraCurrency!)} extra here',
        if (isNext && free != null)
          '${money(free, link.currency)} a month is free from settled loans',
        if (link.quality == BalanceQuality.estimated) 'Balance estimated',
      ].join('\n');
    }

    var number = 0;
    return [
      const SizedBox(height: RangaSpacing.screen + 12),
      const SectionHeading('Pay off first'),
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Text(
          isOverdue
              ? 'Pay overdue installments before anything extra.'
              : 'Keep paying every installment.',
          style: RangaText.bodySmall.copyWith(
            color: isOverdue ? RangaColors.warningText : null,
          ),
        ),
      ),
      for (final order in snowball.orders) ...[
        if (snowball.orders.length > 1) ...[
          if (order != snowball.orders.first)
            const SizedBox(height: RangaSpacing.screen),
          OverlineHeading(order.first.currency),
        ],
        for (final (index, link) in order.indexed) ...[
          _rule(index),
          _tappable(
            () => _openLoan(link),
            GoalLine(
              leading: _Number(
                snowball.orders.length > 1 ? index + 1 : ++number,
              ),
              title: link.loan.name,
              detail: advice(link, order),
              warning: link.isOverdue ? 'Installment overdue' : null,
              amount: money(link.outstandingMinor, link.currency),
              trailing: _chevron,
            ),
          ),
        ],
      ],
      for (final (index, link) in snowball.unranked.indexed) ...[
        if (snowball.orders.length > 1 && index == 0)
          const SizedBox(height: RangaSpacing.screen),
        _rule(snowball.orders.length == 1 ? index + 1 : index),
        _tappable(
          () => _openLoan(link),
          GoalLine(
            icon: Icons.help_outline,
            title: link.loan.name,
            detail: snowball.orders.isEmpty ? '' : 'It could change the order',
            warning: link.isOverdue
                ? 'Installment overdue, needs a balance check'
                : 'Needs a balance check',
            amount: money(link.outstandingMinor, link.currency),
            trailing: _chevron,
          ),
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final goal = progress.goal;
    final total = progress.total;
    final isArchived = goal.status == GoalStatus.archived;
    final isOpen =
        goal.status == GoalStatus.active || goal.status == GoalStatus.paused;
    const sectionGap = SizedBox(height: RangaSpacing.screen + 12);
    final actions = <(GoalAction, String)>[
      if (goal.status == GoalStatus.active) (GoalAction.pause, 'Pause'),
      if (goal.status == GoalStatus.paused) (GoalAction.resume, 'Resume'),
      if (isOpen && progress.isFinished)
        (GoalAction.complete, 'Mark as completed'),
      if (goal.status == GoalStatus.completed) (GoalAction.reopen, 'Reopen'),
      if (isArchived)
        (GoalAction.restore, 'Restore')
      else
        (GoalAction.archive, 'Archive'),
    ];
    final titleFits = goalTitleFits(context, goal.name, isArchived ? 2 : 3);
    final facts = <(IconData, String, String, String?)>[
      if (total != null) ...debtFacts(total, money),
      if (progress.ratesAsOf case final at?)
        (Icons.currency_exchange, 'Rates from', _date(at), null),
      if (goal.targetOn case final date?)
        (Icons.event_outlined, 'By', formatDate(date), null),
      if (goal.completedAt case final at?)
        (Icons.check_circle_outline, 'Completed', _date(at), null),
    ];
    return Scaffold(
      appBar: goalAppBar(
        title: titleFits ? goal.name : 'Goal',
        actions: [
          privacyButton,
          if (!isArchived)
            IconButton(
              tooltip: 'Edit',
              style: goalActionStyle(),
              icon: const Icon(Icons.edit_outlined, size: 20),
              onPressed: () => _open(
                DebtFormScreen(
                  ledger: widget.ledger,
                  progress: progress,
                  privacyStore: widget.privacyStore,
                  now: widget.now,
                ),
              ),
            ),
          GoalMenu(actions: actions, onSelected: _do),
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
              Text(goal.name, style: RangaText.sectionTitle),
              const SizedBox(height: RangaSpacing.screen),
            ],
            if (total != null)
              DebtHero(figures: total, isHidden: isHidden)
            else
              Text(
                progress.loans.isEmpty ? 'No loans' : 'Total unavailable',
                style: RangaText.sectionTitle,
              ),
            if (progress.missingRates.isNotEmpty) ...[
              const SizedBox(height: RangaSpacing.fine),
              Text(missingRatesLabel(progress), style: RangaText.bodySmall),
            ],
            if (DebtChips.hasAny(progress)) ...[
              const SizedBox(height: RangaSpacing.base + 4),
              DebtChips(progress: progress),
            ],
            if (facts.isNotEmpty) ...[
              const SizedBox(height: RangaSpacing.screen + 4),
              GoalFacts(facts),
            ],
            if (progress.loans.isNotEmpty) ...[
              sectionGap,
              const SectionHeading('Loans'),
              for (final (index, link) in progress.loans.indexed) ...[
                _rule(index),
                _tappable(
                  () => _openLoan(link),
                  GoalLine(
                    icon: debtIcon,
                    title: link.loan.name,
                    detail: debtLoanDetail(link, isHidden: isHidden),
                    warning: debtLoanWarning(link),
                    amount: money(link.outstandingMinor, link.currency),
                    trailing: _chevron,
                  ),
                ),
              ],
            ],
            if (goal.status == GoalStatus.active && !progress.snowball.isEmpty)
              ..._order(),
            if (progress.removed.isNotEmpty) ...[
              sectionGap,
              const SectionHeading('Removed'),
              for (final (index, link) in progress.removed.indexed) ...[
                _rule(index),
                GoalLine(
                  icon: debtIcon,
                  title: link.loan.name,
                  detail:
                      '${_date(link.baselineAt)} – ${_date(link.removedAt!)}\n'
                      'From ${money(link.baselineMinor, link.currency)}',
                  amount: money(link.removedLeftMinor!, link.currency),
                ),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}

/// A loan's place in the order.
class _Number extends StatelessWidget {
  const _Number(this.number);

  final int number;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: RangaColors.iconTint,
        borderRadius: BorderRadius.circular(RangaSpacing.smallRadius),
      ),
      child: FittedBox(
        child: Text(
          '$number',
          semanticsLabel: spokenAmount('$number'),
          style: RangaText.figure.copyWith(color: RangaColors.primary),
        ),
      ),
    );
  }
}
