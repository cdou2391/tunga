import 'package:flutter/material.dart';

import '../accounts/accounts_found.dart';
import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../budgets/budget_detail_screen.dart';
import '../budgets/budget_types.dart';
import '../budgets/budget_widgets.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../loans/loans_screen.dart';
import '../payments/account_finder.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/sms_history.dart';
import '../planned/auto_link.dart';
import '../planned/due_dates.dart';
import '../planned/planned_labels.dart';
import '../planned/planned_payments_screen.dart';
import '../planned/planned_types.dart';
import '../theme/tunga_theme.dart';
import '../transactions/activity_labels.dart';
import '../transactions/activity_summary.dart';
import '../transactions/activity_tile.dart';
import '../transactions/transaction_detail_screen.dart';
import '../widgets/provider_logo.dart';
import 'service_notice_book.dart';

String _receivedLabel(BuildContext context, DateTime at) {
  final local = at.toLocal();
  final formats = MaterialLocalizations.of(context);
  return '${formats.formatMediumDate(local)} · ${formats.formatTimeOfDay(TimeOfDay.fromDateTime(local), alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context))}';
}

/// What the screen shows.
enum _Show { all, accounts, due, overBudget, toConfirm, notices }

/// Transactions recorded from messages that wait for the person to say
/// they're theirs, and MoMo's service notices, with a filter for each.
class ServiceNoticesScreen extends StatefulWidget {
  const ServiceNoticesScreen({
    super.key,
    required this.notices,
    this.ledger,
    this.payments,
    this.now = DateTime.now,
  });

  final ServiceNoticeBook notices;

  /// Lets a planned payment that's due be paid from here.
  final PaymentOrchestrator? payments;

  /// Where the transactions to confirm come from, when given.
  final Ledger? ledger;

  final DateTime Function() now;

  @override
  State<ServiceNoticesScreen> createState() => _ServiceNoticesScreenState();
}

class _ServiceNoticesScreenState extends State<ServiceNoticesScreen> {
  _Show _show = _Show.all;
  List<ActivityItem> _toConfirm = const [];

  /// Accounts texts were about that tunga doesn't track yet.
  List<FoundAccount> _newAccounts = const [];

  /// Planned payments due today or overdue.
  List<Occurrence> _due = const [];

  /// Budgets over their limit this month whose reminder is still up.
  List<BudgetCycle> _overBudget = const [];

  /// Transactions from texts that look like they paid a planned payment.
  List<PlanSuggestion> _suggestions = const [];

  /// Money from a lender, such as a MoMo loan payout, that may be a loan.
  List<LoanPayout> _payouts = const [];

  /// Money received that looks like a borrower repaying a loan to the person.
  List<LoanCollectionOffer> _collections = const [];
  Map<String, PlannedPayment> _plans = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _toConfirm = widget.ledger?.activities(needingReviewOnly: true) ?? const [];
    final ledger = widget.ledger;
    _newAccounts = ledger == null ? const [] : newAccountAlerts(ledger);
    if (_newAccounts.isEmpty && _show == _Show.accounts) _show = _Show.all;
    if (ledger != null) {
      final plans = ledger.plans;
      _plans = {
        for (final plan in plans.plans(includeArchived: true)) plan.id: plan,
      };
      _due = plans.paymentsOpenUpTo(rwandaToday(widget.now()));
      _suggestions = plans.suggestions();
      _payouts = ledger.loanPayouts();
      _collections = ledger.loanCollectionOffers();
      _overBudget = ledger.budgets.overReminders();
    }
    if (_due.isEmpty && _show == _Show.due) _show = _Show.all;
    if (_overBudget.isEmpty && _show == _Show.overBudget) _show = _Show.all;
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  Future<void> _open(ActivityItem item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => TransactionDetailScreen(
          ledger: widget.ledger!,
          transactionId: item.id,
          now: widget.now,
        ),
      ),
    );
    _reload();
  }

  /// Opens the accounts found, from all the texts on the phone when tunga can
  /// read them, or from the texts that came.
  Future<void> _reviewAccounts() async {
    final history = SmsHistoryScope.maybeOf(context);
    final fromInbox = await history?.findAccounts() ?? const [];
    if (!mounted) return;
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => AccountsFoundScreen(
          found: fromInbox.isEmpty ? _newAccounts : fromInbox,
          ledger: widget.ledger!,
        ),
      ),
    );
    _reload();
  }

  Future<void> _openScreen(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    _reload();
  }

  Future<void> _confirmSuggestion(PlanSuggestion suggestion) async {
    final ledger = widget.ledger!;
    try {
      ledger.plans.confirmSuggestion(suggestion);
      adoptPlanCategory(
        ledger,
        ledger.plans.plan(suggestion.planId),
        suggestion.transactionId,
      );
      ledger.repayLoanOfPlan(suggestion.planId, suggestion.transactionId);
      final loanId = ledger.plans.plan(suggestion.planId).loanId;
      final repayment = loanId == null
          ? null
          : ledger
                .loanRepayments(loanId)
                .where((r) => r.transactionId == suggestion.transactionId)
                .firstOrNull;
      if (loanId != null && repayment != null && repayment.needsSplit) {
        await showDialog<bool>(
          context: context,
          builder: (_) => LoanSplitDialog(
            ledger: ledger,
            loan: ledger.loan(loanId),
            transactionId: suggestion.transactionId,
          ),
        );
      }
    } on PlannedException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
    _reload();
  }

  Future<void> _addPayoutLoan(LoanPayout payout) async {
    await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => LoanFormScreen(
          ledger: widget.ledger!,
          payout: payout,
          now: widget.now,
        ),
      ),
    );
    _reload();
  }

  /// Counts [offer] as the borrower's repayment. Without a way to split it,
  /// asks how much was principal.
  Future<void> _confirmCollection(LoanCollectionOffer offer) async {
    final ledger = widget.ledger!;
    try {
      ledger.linkLoanRepayment(
        loanId: offer.loanId,
        transactionId: offer.transactionId,
      );
      final repayment = ledger
          .loanRepayments(offer.loanId)
          .where((r) => r.transactionId == offer.transactionId)
          .firstOrNull;
      if (repayment != null && repayment.needsSplit && mounted) {
        await showDialog<bool>(
          context: context,
          builder: (_) => LoanSplitDialog(
            ledger: ledger,
            loan: ledger.loan(offer.loanId),
            transactionId: offer.transactionId,
          ),
        );
      }
    } on LedgerException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
    _reload();
  }

  void _dismissCollection(LoanCollectionOffer offer) {
    widget.ledger!.dismissLoanCollection(offer.transactionId, offer.loanId);
    _reload();
  }

  void _dismissOverBudget(BudgetCycle cycle) {
    widget.ledger!.budgets.dismissOverReminder(cycle.budget.id);
    _reload();
  }

  void _notALoan(LoanPayout payout) {
    widget.ledger!.dismissLoanPayout(payout.transactionId);
    _reload();
  }

  void _dismissSuggestion(PlanSuggestion suggestion) {
    widget.ledger!.plans.dismissSuggestion(suggestion);
    _reload();
  }

  void _mine(ActivityItem item) {
    widget.ledger!.confirmFromMessage(item.id);
    _reload();
  }

  Future<void> _notMine(ActivityItem item) async {
    final reverse = await _ask(
      title: 'Not yours?',
      message: 'It will be reversed, so it no longer counts.',
      action: 'Reverse it',
    );
    if (!reverse || !mounted) return;
    try {
      widget.ledger!.rejectFromMessage(item.id);
    } on LedgerException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
    _reload();
  }

  Future<void> _confirmAll() async {
    final count = _toConfirm.length;
    final confirm = await _ask(
      title: 'Confirm all $count?',
      message: 'Each one is marked as yours.',
      action: 'Confirm all',
    );
    if (!confirm || !mounted) return;
    widget.ledger!.confirmAllFromMessages(_toConfirm.map((item) => item.id));
    _reload();
  }

  Future<bool> _ask({
    required String title,
    required String message,
    required String action,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(title),
          content: Text(message),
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
      ) ??
      false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Notifications', style: TungaText.screenTitle),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.notices,
          builder: (context, _) {
            final notes = widget.notices.all();
            if (notes.isEmpty &&
                _toConfirm.isEmpty &&
                _newAccounts.isEmpty &&
                _due.isEmpty &&
                _overBudget.isEmpty &&
                _suggestions.isEmpty &&
                _payouts.isEmpty &&
                _collections.isEmpty) {
              return const _NoNotifications();
            }
            final hasConfirming = widget.ledger != null;
            final showsAccounts =
                _newAccounts.isNotEmpty &&
                (_show == _Show.all || _show == _Show.accounts);
            final showsDue =
                _due.isNotEmpty && (_show == _Show.all || _show == _Show.due);
            final showsOverBudget =
                _overBudget.isNotEmpty &&
                (_show == _Show.all || _show == _Show.overBudget);
            final confirmCount =
                _toConfirm.length +
                _suggestions.length +
                _payouts.length +
                _collections.length;
            final ledger = widget.ledger;
            final showsConfirming =
                hasConfirming &&
                (_show == _Show.all || _show == _Show.toConfirm);
            final showsNotes = _show == _Show.all || _show == _Show.notices;
            final now = widget.now();
            return ListView(
              padding: const EdgeInsets.fromLTRB(
                TungaSpacing.gutter,
                TungaSpacing.base,
                TungaSpacing.gutter,
                TungaSpacing.screen,
              ),
              children: [
                if (hasConfirming) ...[
                  Wrap(
                    spacing: TungaSpacing.base,
                    runSpacing: TungaSpacing.base,
                    children: [
                      for (final (show, label) in [
                        (_Show.all, 'All'),
                        if (_newAccounts.isNotEmpty)
                          (
                            _Show.accounts,
                            'New accounts · ${_newAccounts.length}',
                          ),
                        if (_due.isNotEmpty)
                          (_Show.due, 'Due · ${_due.length}'),
                        if (_overBudget.isNotEmpty)
                          (
                            _Show.overBudget,
                            'Over budget · ${_overBudget.length}',
                          ),
                        (_Show.toConfirm, 'To confirm · $confirmCount'),
                        (_Show.notices, 'MoMo notices'),
                      ])
                        _ShowChip(
                          label: label,
                          isSelected: show == _show,
                          onTap: () => setState(() => _show = show),
                        ),
                    ],
                  ),
                  const SizedBox(height: TungaSpacing.screen),
                ],
                if (showsAccounts) ...[
                  _Heading('New accounts', action: ('Review', _reviewAccounts)),
                  for (final account in _newAccounts) ...[
                    Divider(color: TungaColors.border),
                    _NewAccountRow(account: account, onTap: _reviewAccounts),
                  ],
                  const SizedBox(height: TungaSpacing.screen + 8),
                ],
                if (showsDue && ledger != null) ...[
                  const _Heading('Due'),
                  for (final occurrence in _due)
                    if (_plans[occurrence.planId] case final plan?) ...[
                      Divider(color: TungaColors.border),
                      _DueRow(
                        plan: plan,
                        occurrence: occurrence,
                        today: rwandaToday(now),
                        onOpen: () => _openScreen(
                          PlanDetailScreen(
                            ledger: ledger,
                            planId: plan.id,
                            payments: widget.payments,
                            now: widget.now,
                          ),
                        ),
                        onRecord: () => _openScreen(
                          recordScreenFor(
                            ledger,
                            plan,
                            occurrence,
                            beneficiaryOf(ledger, plan),
                            widget.now,
                          ),
                        ),
                        onPay:
                            widget.payments != null &&
                                canPayFrom(ledger, plan.currency)
                            ? () => _openScreen(
                                payScreenFor(
                                  ledger,
                                  widget.payments!,
                                  plan,
                                  occurrence,
                                  beneficiaryOf(ledger, plan),
                                ),
                              )
                            : null,
                      ),
                    ],
                  const SizedBox(height: TungaSpacing.screen + 8),
                ],
                if (showsOverBudget && ledger != null) ...[
                  const _Heading('Over budget'),
                  for (final cycle in _overBudget) ...[
                    Divider(color: TungaColors.border),
                    _OverBudgetRow(
                      cycle: cycle,
                      onOpen: () => _openScreen(
                        BudgetDetailScreen(
                          ledger: ledger,
                          budgetId: cycle.budget.id,
                          payments: widget.payments,
                          now: widget.now,
                        ),
                      ),
                      onDismiss: () => _dismissOverBudget(cycle),
                    ),
                  ],
                  const SizedBox(height: TungaSpacing.screen + 8),
                ],
                if (showsConfirming) ...[
                  _Heading(
                    'To confirm',
                    action: _toConfirm.isEmpty
                        ? null
                        : ('Confirm all', _confirmAll),
                  ),
                  if (confirmCount == 0)
                    const _Nothing('Nothing to confirm.')
                  else ...[
                    for (final item in _toConfirm) ...[
                      Divider(color: TungaColors.border),
                      _ConfirmRow(
                        item: item,
                        now: now,
                        onOpen: () => _open(item),
                        onMine: () => _mine(item),
                        onNotMine: () => _notMine(item),
                      ),
                    ],
                    for (final suggestion in _suggestions)
                      if (_plans[suggestion.planId] case final plan?) ...[
                        Divider(color: TungaColors.border),
                        _SuggestionRow(
                          item: ledger!.activityItem(suggestion.transactionId),
                          question: plan.isIncome
                              ? 'Is this ${plan.title}, expected '
                                    '${dayLabel(suggestion.dueOn, today: rwandaToday(now))}?'
                              : 'Settles ${plan.title}, due '
                                    '${dayLabel(suggestion.dueOn, today: rwandaToday(now))}?',
                          now: now,
                          onOpen: () => _open(
                            ledger.activityItem(suggestion.transactionId),
                          ),
                          onConfirm: () => _confirmSuggestion(suggestion),
                          onDismiss: () => _dismissSuggestion(suggestion),
                        ),
                      ],
                    for (final payout in _payouts) ...[
                      Divider(color: TungaColors.border),
                      _SuggestionRow(
                        item: ledger!.activityItem(payout.transactionId),
                        question: 'Loan from ${payout.lender}?',
                        confirmLabel: 'Add loan',
                        dismissLabel: 'Not a loan',
                        now: now,
                        onOpen: () =>
                            _open(ledger.activityItem(payout.transactionId)),
                        onConfirm: () => _addPayoutLoan(payout),
                        onDismiss: () => _notALoan(payout),
                      ),
                    ],
                    for (final offer in _collections) ...[
                      Divider(color: TungaColors.border),
                      _SuggestionRow(
                        item: ledger!.activityItem(offer.transactionId),
                        question:
                            '${offer.borrower} repaying ${offer.loanName}?',
                        confirmLabel: 'Count it',
                        dismissLabel: 'Not this',
                        now: now,
                        onOpen: () =>
                            _open(ledger.activityItem(offer.transactionId)),
                        onConfirm: () => _confirmCollection(offer),
                        onDismiss: () => _dismissCollection(offer),
                      ),
                    ],
                  ],
                  const SizedBox(height: TungaSpacing.screen + 8),
                ],
                if (showsNotes) ...[
                  _Heading(
                    'MoMo notices',
                    action: widget.notices.unreadCount == 0
                        ? null
                        : ('Mark all read', widget.notices.markAllRead),
                  ),
                  if (notes.isEmpty)
                    const _Nothing('No MoMo notices.')
                  else
                    for (final notice in notes) ...[
                      Divider(color: TungaColors.border),
                      _NoticeRow(
                        notice: notice,
                        onTap: () {
                          widget.notices.markRead(notice.id);
                          Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => _NoticeDetails(notice: notice),
                            ),
                          );
                        },
                      ),
                    ],
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A section's title, with an action on the right.
class _Heading extends StatelessWidget {
  const _Heading(this.title, {this.action});

  final String title;
  final (String, VoidCallback)? action;

  @override
  Widget build(BuildContext context) {
    // At large text, the action moves under the title rather than squeezing.
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: TungaText.sectionTitle),
        ),
        if (action case (final label, final onPressed))
          TextButton(onPressed: onPressed, child: Text(label)),
      ],
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: TungaSpacing.screen),
    child: Text(text, style: TungaText.bodySmall),
  );
}

/// A transaction to confirm: what it was, and the two answers.
class _ConfirmRow extends StatelessWidget {
  const _ConfirmRow({
    required this.item,
    required this.now,
    required this.onOpen,
    required this.onMine,
    required this.onNotMine,
  });

  final ActivityItem item;
  final DateTime now;
  final VoidCallback onOpen;
  final VoidCallback onMine;
  final VoidCallback onNotMine;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ActivityTile(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          icon: itemIcon(item),
          title: itemListTitle(item),
          subtitle: formatActivityWhen(item.occurredAt, now),
          amount: itemAmount(item),
          isPositive: itemIsPositive(item),
          onTap: onOpen,
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: onNotMine, child: const Text('Not mine')),
            const SizedBox(width: TungaSpacing.base),
            OutlinedButton(
              onPressed: onMine,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, TungaSpacing.tapTarget),
                shape: const StadiumBorder(),
              ),
              child: const Text('It\'s mine'),
            ),
          ],
        ),
        const SizedBox(height: TungaSpacing.base),
      ],
    );
  }
}

/// A MoMo service notice: when it came, and its first lines.
class _NoticeRow extends StatelessWidget {
  const _NoticeRow({required this.notice, required this.onTap});

  final ServiceNotice notice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: TungaColors.raised,
                shape: BoxShape.circle,
                border: Border.all(color: TungaColors.border),
              ),
              child: Icon(
                Icons.campaign_outlined,
                size: 20,
                color: TungaColors.softText,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(notice.sender, style: TungaText.body),
                      if (!notice.isRead) ...[
                        const SizedBox(width: TungaSpacing.base),
                        Semantics(
                          label: 'Unread',
                          child: Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: TungaColors.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    _receivedLabel(context, notice.receivedAt),
                    style: TungaText.caption,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    notice.body,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TungaText.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A text-only chip. Chosen, it has an accent outline on a raised surface.
class _ShowChip extends StatelessWidget {
  const _ShowChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      child: Material(
        color: isSelected ? TungaColors.raised : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: isSelected ? TungaColors.primary : TungaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: TungaSpacing.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: TungaText.chip.copyWith(
                    color: isSelected ? TungaColors.text : TungaColors.softText,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NoticeDetails extends StatelessWidget {
  const _NoticeDetails({required this.notice});

  final ServiceNotice notice;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'MoMo notice',
          style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(TungaSpacing.screen),
          children: [
            Text(
              notice.sender,
              style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: TungaSpacing.base),
            Text(
              'Received ${_receivedLabel(context, notice.receivedAt)}',
              style: text.bodySmall?.copyWith(color: TungaColors.secondaryText),
            ),
            const SizedBox(height: TungaSpacing.screen),
            SelectableText(
              notice.body,
              style: text.bodyLarge?.copyWith(height: 1.5),
            ),
          ],
        ),
      ),
    );
  }
}

/// A bell in a rounded tile, inside fading rings.
class _NoNotifications extends StatelessWidget {
  const _NoNotifications();

  @override
  Widget build(BuildContext context) {
    Widget ring(double size, double opacity) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: TungaColors.border.withValues(
            alpha: TungaColors.border.a * opacity,
          ),
        ),
      ),
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(TungaSpacing.gutter),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: SizedBox.square(
                dimension: 184,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    ring(184, 0.6),
                    ring(132, 0.8),
                    ring(80, 1),
                    Container(
                      width: 64,
                      height: 64,
                      decoration: BoxDecoration(
                        color: TungaColors.raised,
                        shape: BoxShape.circle,
                        border: Border.all(color: TungaColors.border),
                      ),
                      child: Icon(
                        Icons.notifications_outlined,
                        size: 26,
                        color: TungaColors.primary,
                      ),
                    ),
                    // The small ring at the tile's corner.
                    Transform.translate(
                      offset: const Offset(31, -29),
                      child: Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: TungaColors.primary,
                            width: 1.5,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 32),
            Text(
              'No notifications yet',
              textAlign: TextAlign.center,
              style: TungaText.sectionTitle.copyWith(fontSize: 21),
            ),
          ],
        ),
      ),
    );
  }
}

/// An account texts came about that tunga doesn't track: its logo, name and
/// latest balance.
class _NewAccountRow extends StatelessWidget {
  const _NewAccountRow({required this.account, required this.onTap});

  final FoundAccount account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final balance = account.balanceMinor;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            ProviderLogo(provider: account.provider, size: 40),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(account.suggestedName, style: TungaText.body),
                  const SizedBox(height: 4),
                  Text(
                    balance == null
                        ? 'New in your texts'
                        : 'New in your texts · '
                              '${formatMoney(balance, account.currency)}',
                    style: TungaText.bodySmall,
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right, color: TungaColors.softText),
          ],
        ),
      ),
    );
  }
}

/// A planned payment that's due: what and when, and ways to pay it.
class _DueRow extends StatelessWidget {
  const _DueRow({
    required this.plan,
    required this.occurrence,
    required this.today,
    required this.onOpen,
    required this.onRecord,
    this.onPay,
  });

  final PlannedPayment plan;
  final Occurrence occurrence;
  final DateTime today;
  final VoidCallback onOpen;
  final VoidCallback onRecord;
  final VoidCallback? onPay;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: TungaSpacing.base,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(plan.title, style: TungaText.body),
                    const SizedBox(height: 2),
                    Text(
                      occurrenceLabel(occurrence, today),
                      style: TungaText.bodySmall.copyWith(
                        color: occurrence.status == OccurrenceStatus.overdue
                            ? TungaColors.warningText
                            : null,
                      ),
                    ),
                  ],
                ),
                Text(
                  formatMoney(occurrence.remainingMinor, occurrence.currency),
                  style: TungaText.body.copyWith(fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: onRecord, child: const Text('Record')),
            if (onPay case final pay?) ...[
              const SizedBox(width: TungaSpacing.base),
              OutlinedButton(
                onPressed: pay,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, TungaSpacing.tapTarget),
                  shape: const StadiumBorder(),
                ),
                child: const Text('Pay'),
              ),
            ],
          ],
        ),
        const SizedBox(height: TungaSpacing.base),
      ],
    );
  }
}

/// A budget past its limit this month: how far over, opening the budget,
/// with a way to put the reminder away until next month.
class _OverBudgetRow extends StatelessWidget {
  const _OverBudgetRow({
    required this.cycle,
    required this.onOpen,
    required this.onDismiss,
  });

  final BudgetCycle cycle;
  final VoidCallback onOpen;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final currency = cycle.budget.currency;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(cycle.budget.name, style: TungaText.body),
                const SizedBox(height: 2),
                Text(
                  '${formatMoney(cycle.overMinor!, currency)} over its '
                  '${formatMoney(cycle.limitMinor, currency)} limit',
                  style: TungaText.bodySmall.copyWith(
                    color: TungaColors.warningText,
                  ),
                ),
                const SizedBox(height: TungaSpacing.base),
                BudgetBar(cycle: cycle),
              ],
            ),
          ),
        ),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: TextButton(onPressed: onDismiss, child: const Text('Dismiss')),
        ),
      ],
    );
  }
}

/// A transaction from a text that looks like it paid a planned payment, and
/// the two answers.
class _SuggestionRow extends StatelessWidget {
  const _SuggestionRow({
    required this.item,
    required this.question,
    required this.now,
    required this.onOpen,
    required this.onConfirm,
    required this.onDismiss,
    this.confirmLabel = 'Confirm',
    this.dismissLabel = 'Not this',
  });

  final String confirmLabel;
  final String dismissLabel;
  final ActivityItem item;
  final String question;
  final DateTime now;
  final VoidCallback onOpen;
  final VoidCallback onConfirm;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ActivityTile(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          icon: itemIcon(item),
          title: itemListTitle(item),
          subtitle: formatActivityWhen(item.occurredAt, now),
          amount: itemAmount(item),
          isPositive: itemIsPositive(item),
          onTap: onOpen,
        ),
        Text(question, style: TungaText.bodySmall),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: onDismiss, child: Text(dismissLabel)),
            const SizedBox(width: TungaSpacing.base),
            OutlinedButton(
              onPressed: onConfirm,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, TungaSpacing.tapTarget),
                shape: const StadiumBorder(),
              ),
              child: Text(confirmLabel),
            ),
          ],
        ),
        const SizedBox(height: TungaSpacing.base),
      ],
    );
  }
}
