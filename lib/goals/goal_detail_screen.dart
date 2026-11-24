import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../accounts/account_labels.dart';
import '../accounts/accounts_screen.dart' show RangaBackButton;
import '../app/home_screen.dart'
    show BalancePrivacyStore, SecureBalancePrivacyStore;
import '../ledger/ledger.dart';
import '../theme/ranga_theme.dart';
import '../widgets/figure_parts.dart';
import '../widgets/motion.dart';
import 'goal_calculations.dart';
import 'goal_form_screen.dart';
import 'goal_money_screen.dart';
import 'goal_types.dart';
import 'goal_widgets.dart';

enum _Action { pause, resume, complete, reopen, archive, restore }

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

  Future<void> _do(_Action action) async {
    final goals = widget.ledger.goals;
    final id = widget.goalId;
    switch (action) {
      case _Action.pause:
        _try(() => goals.pause(id));
      case _Action.resume:
        _try(() => goals.resume(id));
      case _Action.complete:
        _try(() => goals.complete(id));
      case _Action.reopen:
        _try(() => goals.reopen(id));
      case _Action.restore:
        _try(() => goals.restore(id));
      case _Action.archive:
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

  (String, String) _event(GoalEvent event) {
    final account = _accountNames[event.accountId] ?? '';
    return switch (event.kind) {
      GoalEventKind.allocate => ('Reserved', account),
      GoalEventKind.release => ('Released', account),
      GoalEventKind.move => (
        'Moved',
        '$account to ${_accountNames[event.otherAccountId] ?? ''}',
      ),
      GoalEventKind.use => ('Used', account),
      GoalEventKind.undoUse => ('Use undone', account),
    };
  }

  @override
  Widget build(BuildContext context) {
    final progress = _progress;
    final goal = progress.goal;
    final currency = goal.currency;
    final isArchived = goal.status == GoalStatus.archived;
    final canReserve =
        goal.status == GoalStatus.active || goal.status == GoalStatus.paused;
    final hasReserved = progress.reservedMinor > 0;
    const sectionGap = SizedBox(height: RangaSpacing.screen + 12);
    final actions = <(_Action, String)>[
      if (goal.status == GoalStatus.active) (_Action.pause, 'Pause'),
      if (goal.status == GoalStatus.paused) (_Action.resume, 'Resume'),
      if (canReserve && progress.isTargetReached)
        (_Action.complete, 'Mark as completed'),
      if (goal.status == GoalStatus.completed) (_Action.reopen, 'Reopen'),
      if (isArchived)
        (_Action.restore, 'Restore')
      else
        (_Action.archive, 'Archive'),
    ];
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(goal.name, style: RangaText.screenTitle),
        actions: [
          privacyButton,
          if (!isArchived)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => _open(
                GoalFormScreen(
                  ledger: widget.ledger,
                  goal: goal,
                  privacyStore: widget.privacyStore,
                  now: widget.now,
                ),
              ),
            ),
          PopupMenuButton<_Action>(
            tooltip: 'More',
            onSelected: _do,
            itemBuilder: (_) => [
              for (final (action, label) in actions)
                PopupMenuItem(value: action, child: Text(label)),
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
          children: staggered([
            // The title has no room for a whole name at large text.
            if (MediaQuery.textScalerOf(context).scale(1) > 1.3) ...[
              Text(goal.name, style: RangaText.sectionTitle),
              const SizedBox(height: RangaSpacing.base),
            ],
            GoalFigure(
              overline: 'Progress',
              amount: range(progress.progress, currency),
              caption:
                  'of ${money(goal.targetMinor, currency)} · '
                  '${percentLabel(progress)}',
            ),
            const SizedBox(height: RangaSpacing.screen),
            GoalBar(progress: progress),
            if (GoalChips.hasAny(progress)) ...[
              const SizedBox(height: RangaSpacing.base + 4),
              GoalChips(progress: progress),
            ],
            const SizedBox(height: RangaSpacing.screen),
            for (final (label, value) in [
              ('Reserved', money(progress.reservedMinor, currency)),
              ('Backed', range(progress.backed, currency)),
              ('Used', money(progress.usedMinor, currency)),
              ('Remaining', range(progress.remaining, currency)),
              if (goal.targetOn case final date?) ('By', formatDate(date)),
              if (goal.completedAt case final at?) ('Completed', _date(at)),
            ]) ...[
              Divider(color: RangaColors.border, height: 1),
              GoalFact(label, value),
            ],
            Divider(color: RangaColors.border, height: 1),
            if (!isArchived) ...[
              const SizedBox(height: RangaSpacing.screen),
              if (canReserve)
                FilledButton(
                  onPressed: () => _money(GoalMoney.reserve),
                  child: const Text('Reserve money'),
                ),
              if (hasReserved) ...[
                if (canReserve) const SizedBox(height: RangaSpacing.base),
                OutlinedButton(
                  onPressed: () => _money(GoalMoney.use),
                  child: const Text('Use money'),
                ),
                const SizedBox(height: RangaSpacing.base),
                Wrap(
                  spacing: RangaSpacing.base,
                  children: [
                    for (final kind in [GoalMoney.move, GoalMoney.release])
                      TextButton(
                        style: TextButton.styleFrom(
                          minimumSize: const Size(0, RangaSpacing.touchTarget),
                        ),
                        onPressed: () => _money(kind),
                        child: Text(kind.title),
                      ),
                  ],
                ),
              ],
            ],
            if (progress.allocations.isNotEmpty) ...[
              sectionGap,
              const SectionHeading('Accounts'),
              for (final allocation in progress.allocations) ...[
                Divider(color: RangaColors.border, height: 1),
                GoalLine(
                  title: allocation.account.name,
                  detail: allocation.needsAttention
                      ? 'Backed ${range(allocation.backed, currency)}'
                      : accountSubtitle(allocation.account),
                  warning: _warning(allocation),
                  amount: money(allocation.reservedMinor, currency),
                ),
              ],
            ],
            if (progress.usages.any((usage) => !usage.isUndone)) ...[
              sectionGap,
              const SectionHeading('Used'),
              for (final usage in progress.usages)
                if (!usage.isUndone) ...[
                  Divider(color: RangaColors.border, height: 1),
                  GoalLine(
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
              for (final event in _history) ...[
                Divider(color: RangaColors.border, height: 1),
                GoalLine(
                  title: _event(event).$1,
                  detail: '${_date(event.createdAt)} · ${_event(event).$2}',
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
