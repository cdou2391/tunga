import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../accounts/account_detail_screen.dart';
import '../accounts/account_open_route.dart';
import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/ledger.dart';
import '../theme/tunga_theme.dart';
import '../widgets/figure_parts.dart';
import '../widgets/motion.dart';
import 'goal_calculations.dart';
import 'goal_form_screen.dart';
import 'goal_money_screen.dart';
import 'goal_types.dart';
import 'goal_widgets.dart';

const IconData _reserveIcon = Icons.layers_outlined;
const IconData _useIcon = Icons.north_east;
const IconData _moveIcon = Icons.swap_horiz;
const IconData _releaseIcon = Icons.lock_open_outlined;

/// One goal: how far along it is, where its money is, and what's happened.
class GoalDetailScreen extends StatefulWidget {
  const GoalDetailScreen({
    super.key,
    required this.ledger,
    required this.goalId,
    this.privacyStore = const SecureBalancePrivacyStore(),
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final String goalId;
  final BalancePrivacyStore privacyStore;
  final DateTime Function() now;

  @override
  State<GoalDetailScreen> createState() => _GoalDetailScreenState();
}

class _GoalDetailScreenState extends State<GoalDetailScreen> with HidesAmounts {
  late GoalProgress _progress;
  List<GoalEvent> _history = const [];
  Map<String, String> _accountNames = const {};

  /// Other goals with money in the same account, by account.
  Map<String, int> _sharing = const {};

  /// What linked payments were, by transaction.
  Map<String, String> _paymentNames = const {};

  @override
  BalancePrivacyStore get privacyStore => widget.privacyStore;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final GoalsSnapshot snapshot = widget.ledger.goals.load();
    _progress = snapshot.of(widget.goalId)!;
    _history = widget.ledger.goals.history(widget.goalId);
    _accountNames = {
      for (final account in widget.ledger.accounts(includeArchived: true))
        account.id: account.name,
    };
    final sharing = <String, int>{};
    for (final other in snapshot.goals) {
      if (other.goal.id == widget.goalId) continue;
      for (final allocation in other.allocations) {
        final id = allocation.account.id;
        sharing[id] = (sharing[id] ?? 0) + 1;
      }
    }
    _sharing = sharing;
    final linked = [for (final usage in _progress.usages) ?usage.transactionId];
    _paymentNames = {for (final id in linked) id: _nameOf(id)};
  }

  String _nameOf(String transactionId) {
    final item = widget.ledger.activityItem(transactionId);
    return item.counterpartyName ?? item.description ?? 'Payment';
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  Future<void> _open(Widget screen) async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => screen));
    _reload();
    await readPrivacy();
  }

  /// An account's details open as they do everywhere; no balance shows
  /// here to carry over, so they only fade in.
  Future<void> _openAccount(String accountId) async {
    await pushAccount<void>(
      context,
      (_) => AccountDetailScreen(
        ledger: widget.ledger,
        accountId: accountId,
        now: widget.now,
      ),
    );
    _reload();
    await readPrivacy();
  }

  void _money(GoalMoney kind) => _open(
    GoalMoneyScreen(
      ledger: widget.ledger,
      goalId: widget.goalId,
      kind: kind,
      privacyStore: widget.privacyStore,
    ),
  );

  void _tell(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  void _try(void Function() action) {
    try {
      action();
    } on GoalException catch (error) {
      _tell(error.message);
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
        final reserved = _progress.reservedMinor;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Archive this goal?'),
            content: reserved == 0
                ? null
                : Text(
                    '${money(reserved, _progress.goal.currency)} will be '
                    'released.',
                    semanticsLabel: isHidden
                        ? 'What\'s reserved will be released.'
                        : null,
                  ),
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
        _try(() => goals.archive(id, releaseReserved: reserved > 0));
    }
  }

  Future<void> _undo(GoalUsage usage) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Undo this use?'),
        content: const Text('The money will be reserved again.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Undo'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _try(
      () => widget.ledger.goals.undoUse(
        usageOperationId: usage.operationId,
        operationId: const Uuid().v7(),
      ),
    );
  }

  Future<void> _link(GoalUsage usage) async {
    final payment = await Navigator.of(context).push<GoalPayment>(
      MaterialPageRoute(
        builder: (_) => GoalPaymentPicker(
          ledger: widget.ledger,
          accountId: usage.accountId,
          currency: _progress.goal.currency,
          privacyStore: widget.privacyStore,
        ),
      ),
    );
    if (payment == null || !mounted) return;
    _try(
      () => widget.ledger.goals.linkUsage(
        operationId: usage.operationId,
        transactionId: payment.transactionId,
      ),
    );
  }

  String _date(DateTime at) => formatDate(at.toLocal());

  /// What's wrong with the money in one account, and who shares it.
  String? _warning(GoalAllocation allocation) {
    final funding = allocation.funding;
    final others = _sharing[funding.accountId] ?? 0;
    final shared = others == 0
        ? ''
        : others == 1
        ? ', shared with 1 other goal'
        : ', shared with $others other goals';
    if (issueLabel(funding) case final issue?) return '$issue$shared';
    if (funding.shortfallMinor == 0) return null;
    return '${money(funding.shortfallMinor, _progress.goal.currency)} short'
        '$shared';
  }

  (IconData, String, String) _event(GoalEvent event) {
    final account = _accountNames[event.accountId] ?? '';
    return switch (event.kind) {
      GoalEventKind.allocate => (_reserveIcon, 'Reserved', account),
      GoalEventKind.release => (_releaseIcon, 'Released', account),
      GoalEventKind.move => (
        _moveIcon,
        'Moved',
        '$account to ${_accountNames[event.otherAccountId] ?? ''}',
      ),
      GoalEventKind.use => (_useIcon, 'Used', account),
      GoalEventKind.undoUse => (Icons.undo, 'Use undone', account),
    };
  }

  Widget _moneyButton(GoalMoney kind, IconData icon) => OutlinedButton.icon(
    onPressed: () => _money(kind),
    icon: Icon(icon, size: 20, color: TungaColors.primary),
    label: Text(kind.title),
  );

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final goal = progress.goal;
    final currency = goal.currency;
    final isArchived = goal.status == GoalStatus.archived;
    final canReserve =
        goal.status == GoalStatus.active || goal.status == GoalStatus.paused;
    final hasReserved = progress.reservedMinor > 0;
    const sectionGap = SizedBox(height: TungaSpacing.screen + 12);
    final actions = <(GoalAction, String)>[
      if (goal.status == GoalStatus.active) (GoalAction.pause, 'Pause'),
      if (goal.status == GoalStatus.paused) (GoalAction.resume, 'Resume'),
      if (canReserve && progress.isTargetReached)
        (GoalAction.complete, 'Mark as completed'),
      if (goal.status == GoalStatus.completed) (GoalAction.reopen, 'Reopen'),
      if (isArchived)
        (GoalAction.restore, 'Restore')
      else
        (GoalAction.archive, 'Archive'),
    ];
    final titleFits = goalTitleFits(context, goal.name, isArchived ? 2 : 3);
    final isLarge = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final facts = <(IconData, String, String, String?)>[
      (_reserveIcon, 'Reserved', money(progress.reservedMinor, currency), null),
      (
        Icons.verified_user_outlined,
        'Backed',
        range(progress.backed, currency),
        'The part of what\'s reserved that your accounts cover.',
      ),
      (_useIcon, 'Used', money(progress.usedMinor, currency), null),
      (Icons.adjust, 'Remaining', range(progress.remaining, currency), null),
      if (goal.targetOn case final date?)
        (Icons.event_outlined, 'By', formatDate(date), null),
      if (goal.completedAt case final at?)
        (Icons.check_circle_outline, 'Completed', _date(at), null),
    ];
    final used = [
      for (final usage in progress.usages)
        if (!usage.isUndone) usage,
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
                GoalFormScreen(
                  ledger: widget.ledger,
                  goal: goal,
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
            TungaSpacing.gutter,
            TungaSpacing.screen,
            TungaSpacing.gutter,
            TungaSpacing.screen,
          ),
          children: staggered([
            if (!titleFits) ...[
              Text(goal.name, style: TungaText.sectionTitle),
              const SizedBox(height: TungaSpacing.screen),
            ],
            GoalHero(
              progress: progress,
              amount: range(progress.progress, currency),
              target: money(goal.targetMinor, currency),
            ),
            if (GoalChips.hasAny(progress)) ...[
              const SizedBox(height: TungaSpacing.base + 4),
              GoalChips(progress: progress),
            ],
            const SizedBox(height: TungaSpacing.screen + 4),
            GoalFacts(facts),
            if (!isArchived) ...[
              const SizedBox(height: TungaSpacing.screen + 4),
              if (canReserve)
                FilledButton.icon(
                  onPressed: () => _money(GoalMoney.reserve),
                  icon: const Icon(_reserveIcon, size: 20),
                  label: const Text('Reserve money'),
                ),
              if (hasReserved) ...[
                if (canReserve) const SizedBox(height: TungaSpacing.base + 4),
                _moneyButton(GoalMoney.use, _useIcon),
                const SizedBox(height: TungaSpacing.base + 4),
                // At large text, one above the other so the words stay whole.
                if (isLarge) ...[
                  _moneyButton(GoalMoney.move, _moveIcon),
                  const SizedBox(height: TungaSpacing.base + 4),
                  _moneyButton(GoalMoney.release, _releaseIcon),
                ] else
                  Row(
                    children: [
                      Expanded(child: _moneyButton(GoalMoney.move, _moveIcon)),
                      const SizedBox(width: TungaSpacing.base + 4),
                      Expanded(
                        child: _moneyButton(GoalMoney.release, _releaseIcon),
                      ),
                    ],
                  ),
              ],
            ],
            if (progress.allocations.isNotEmpty) ...[
              sectionGap,
              const SectionHeading('Accounts'),
              for (final (index, allocation)
                  in progress.allocations.indexed) ...[
                if (index == 0)
                  Divider(color: TungaColors.border, height: 1)
                else
                  const GoalDivider(),
                MergeSemantics(
                  child: Semantics(
                    button: true,
                    child: InkWell(
                      onTap: () => _openAccount(allocation.account.id),
                      child: GoalLine(
                        icon: allocation.account.type.icon,
                        title: allocation.account.name,
                        detail: allocation.needsAttention
                            ? 'Backed ${range(allocation.backed, currency)}'
                            : accountSubtitle(allocation.account),
                        warning: _warning(allocation),
                        amount: money(allocation.reservedMinor, currency),
                        trailing: Padding(
                          padding: const EdgeInsets.only(
                            left: TungaSpacing.fine,
                          ),
                          child: Icon(
                            Icons.chevron_right,
                            size: 20,
                            color: TungaColors.tertiaryText,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
            if (used.isNotEmpty) ...[
              sectionGap,
              const SectionHeading('Used'),
              for (final (index, usage) in used.indexed) ...[
                if (index == 0)
                  Divider(color: TungaColors.border, height: 1)
                else
                  const GoalDivider(),
                GoalLine(
                  icon: usage.isLinked
                      ? Icons.receipt_long_outlined
                      : Icons.edit_note,
                  title: switch (usage.transactionId) {
                    final id? => _paymentNames[id] ?? 'Payment',
                    null => 'Reported by you',
                  },
                  detail: [
                    _date(usage.createdAt),
                    _accountNames[usage.accountId] ?? '',
                  ].join(' · '),
                  warning: usage.isReturned
                      ? 'Payment returned, '
                            '${money(usage.countedMinor, currency)} counted'
                      : null,
                  amount: money(usage.amountMinor, currency),
                  trailing: isArchived || usage.isReturned
                      ? null
                      : PopupMenuButton<bool>(
                          tooltip: 'Use options',
                          onSelected: (undo) =>
                              undo ? _undo(usage) : _link(usage),
                          itemBuilder: (_) => [
                            if (!usage.isLinked)
                              const PopupMenuItem(
                                value: false,
                                child: Text('Link a payment'),
                              ),
                            const PopupMenuItem(
                              value: true,
                              child: Text('Undo'),
                            ),
                          ],
                        ),
                ),
              ],
            ],
            if (_history.isNotEmpty) ...[
              sectionGap,
              const SectionHeading('History'),
              for (final (index, event) in _history.indexed) ...[
                if (index == 0)
                  Divider(color: TungaColors.border, height: 1)
                else
                  const GoalDivider(),
                GoalLine(
                  icon: _event(event).$1,
                  title: _event(event).$2,
                  detail: '${_date(event.createdAt)} · ${_event(event).$3}',
                  amount: money(event.amountMinor.abs(), currency),
                ),
              ],
            ],
          ]),
        ),
      ),
    );
  }
}
