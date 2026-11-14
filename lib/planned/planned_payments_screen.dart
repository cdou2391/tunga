import 'package:flutter/material.dart';

import '../accounts/accounts_screen.dart' show RangaBackButton;
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_icons.dart';
import '../categories/category_keys.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../loans/loans_screen.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../theme/ranga_theme.dart';
import '../transactions/activity_labels.dart';
import '../transactions/activity_summary.dart';
import '../transactions/activity_tile.dart';
import '../transactions/add_transaction_screen.dart';
import '../widgets/form_helpers.dart';
import 'due_dates.dart';
import 'plan_form_screen.dart';
import 'planned_labels.dart';
import 'planned_types.dart';

enum _Show { upcoming, overdue, done, archived }

/// Planned payments: what's coming up, what's overdue, what's done, and plans
/// put away.
class PlannedPaymentsScreen extends StatefulWidget {
  const PlannedPaymentsScreen({
    super.key,
    required this.ledger,
    this.payments,
    this.now = DateTime.now,
  });

  final Ledger ledger;

  /// Lets an occurrence be paid from here.
  final PaymentOrchestrator? payments;
  final DateTime Function() now;

  @override
  State<PlannedPaymentsScreen> createState() => _PlannedPaymentsScreenState();
}

class _PlannedPaymentsScreenState extends State<PlannedPaymentsScreen> {
  _Show _show = _Show.upcoming;
  List<Occurrence> _upcoming = const [];
  List<Occurrence> _overdue = const [];
  List<Occurrence> _done = const [];
  List<PlannedPayment> _archived = const [];
  Map<String, PlannedPayment> _plans = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final plans = widget.ledger.plans;
    _plans = {
      for (final plan in plans.plans(includeArchived: true)) plan.id: plan,
    };
    _upcoming = plans.upcoming();
    _overdue = plans.overdue();
    _done = plans.done();
    _archived = [
      for (final plan in _plans.values)
        if (plan.status == PlanStatus.archived) plan,
    ];
    if (_show == _Show.overdue && _overdue.isEmpty) _show = _Show.upcoming;
    if (_show == _Show.archived && _archived.isEmpty) _show = _Show.upcoming;
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  Future<void> _add() async {
    final added = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PlanFormScreen(ledger: widget.ledger, now: widget.now),
      ),
    );
    if (added == true) _reload();
  }

  Future<void> _open(String planId) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => PlanDetailScreen(
          ledger: widget.ledger,
          planId: planId,
          payments: widget.payments,
          now: widget.now,
        ),
      ),
    );
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final today = rwandaToday(widget.now());
    final isEmpty = _plans.isEmpty;
    final occurrences = switch (_show) {
      _Show.upcoming => _upcoming,
      _Show.overdue => _overdue,
      _Show.done => _done,
      _Show.archived => const <Occurrence>[],
    };
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text('Planned payments', style: RangaText.screenTitle),
        actions: [
          if (!isEmpty)
            IconButton(
              tooltip: 'Add planned payment',
              icon: const Icon(Icons.add),
              onPressed: _add,
            ),
          const SizedBox(width: RangaSpacing.base),
        ],
      ),
      body: SafeArea(
        child: isEmpty
            ? _Empty(onAdd: _add)
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  RangaSpacing.gutter,
                  RangaSpacing.base,
                  RangaSpacing.gutter,
                  RangaSpacing.screen,
                ),
                children: [
                  Wrap(
                    spacing: RangaSpacing.base,
                    runSpacing: RangaSpacing.base,
                    children: [
                      for (final (show, label) in [
                        (_Show.upcoming, 'Upcoming'),
                        if (_overdue.isNotEmpty)
                          (_Show.overdue, 'Overdue · ${_overdue.length}'),
                        (_Show.done, 'Done'),
                        if (_archived.isNotEmpty) (_Show.archived, 'Archived'),
                      ])
                        PlanChip(
                          label: label,
                          isSelected: show == _show,
                          onTap: () => setState(() => _show = show),
                        ),
                    ],
                  ),
                  const SizedBox(height: RangaSpacing.screen),
                  if (_show == _Show.archived)
                    for (final plan in _archived) ...[
                      Divider(color: RangaColors.border),
                      _PlanRow(
                        plan: plan,
                        subtitle: 'Archived · ${plan.schedule.repeat.label}',
                        amountMinor: plan.schedule.amountMinor,
                        ledger: widget.ledger,
                        onTap: () => _open(plan.id),
                      ),
                    ]
                  else if (occurrences.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: RangaSpacing.screen,
                      ),
                      child: Text(switch (_show) {
                        _Show.upcoming => 'Nothing coming up.',
                        _Show.done => 'Nothing done yet.',
                        _ => '',
                      }, style: RangaText.bodySmall),
                    )
                  else
                    for (final occurrence in occurrences)
                      if (_plans[occurrence.planId] case final plan?) ...[
                        Divider(color: RangaColors.border),
                        _PlanRow(
                          plan: plan,
                          subtitle: occurrenceLabel(occurrence, today),
                          amountMinor: occurrence.status.isOpen
                              ? occurrence.remainingMinor
                              : occurrence.expectedMinor,
                          isWarning:
                              occurrence.status == OccurrenceStatus.overdue,
                          ledger: widget.ledger,
                          onTap: () => _open(plan.id),
                        ),
                      ],
                ],
              ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd});

  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(RangaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_repeat, size: 48, color: RangaColors.primary),
            const SizedBox(height: RangaSpacing.screen),
            Text(
              'No planned payments yet',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: RangaSpacing.screen),
            FilledButton(
              onPressed: onAdd,
              child: const Text('Add a planned payment'),
            ),
          ],
        ),
      ),
    );
  }
}

/// A plan: its category's icon, its name, where it stands, and an amount.
class _PlanRow extends StatelessWidget {
  const _PlanRow({
    required this.plan,
    required this.subtitle,
    required this.amountMinor,
    required this.ledger,
    required this.onTap,
    this.isWarning = false,
  });

  final PlannedPayment plan;
  final String subtitle;
  final int amountMinor;
  final Ledger ledger;
  final VoidCallback onTap;
  final bool isWarning;

  @override
  Widget build(BuildContext context) {
    // At large text the amount goes under the name, so the name keeps room.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final amount = Text(
      formatMoney(amountMinor, plan.currency),
      style: RangaText.body.copyWith(fontWeight: FontWeight.w600),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            _IconTile(icon: planIcon(ledger, plan)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(plan.title, style: RangaText.body),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: RangaText.bodySmall.copyWith(
                      color: isWarning ? RangaColors.warningText : null,
                    ),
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

/// The plan's category icon, or a calendar without one.
IconData planIcon(Ledger ledger, PlannedPayment plan) {
  final id = plan.categoryId;
  if (id == null) return Icons.event_repeat;
  final category = ledger
      .categories(LedgerAccountKind.expense, includeArchived: true)
      .where((category) => category.id == id)
      .firstOrNull;
  return categoryIcon(id, iconKey: category?.iconKey);
}

class _IconTile extends StatelessWidget {
  const _IconTile({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: RangaColors.raised,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: RangaColors.border),
      ),
      child: Icon(icon, size: 20, color: RangaColors.softText),
    );
  }
}

/// A text-only chip. Chosen, it has an accent outline on a raised surface.
class PlanChip extends StatelessWidget {
  const PlanChip({
    super.key,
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
        color: isSelected ? RangaColors.raised : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: isSelected ? RangaColors.primary : RangaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: RangaSpacing.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Center(
                widthFactor: 1,
                child: Text(
                  label,
                  style: RangaText.chip.copyWith(
                    color: isSelected ? RangaColors.text : RangaColors.softText,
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

// ------------------------------------------------------------------ Details

/// One plan: what it is, what's coming up and what's been done, and the
/// actions on each occurrence.
class PlanDetailScreen extends StatefulWidget {
  const PlanDetailScreen({
    super.key,
    required this.ledger,
    required this.planId,
    this.payments,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final String planId;
  final PaymentOrchestrator? payments;
  final DateTime Function() now;

  @override
  State<PlanDetailScreen> createState() => _PlanDetailScreenState();
}

class _PlanDetailScreenState extends State<PlanDetailScreen> {
  late PlannedPayment _plan;
  List<Occurrence> _coming = const [];
  List<Occurrence> _past = const [];
  late DateTime _today;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final plans = widget.ledger.plans;
    _today = rwandaToday(widget.now());
    _plan = plans.plan(widget.planId);
    final all = plans.occurrences(
      from: _plan.schedules.first.startsOn,
      to: _today.add(const Duration(days: 400)),
      planId: _plan.id,
      includeArchived: true,
    );
    _coming = [
      ...all.where((o) => o.status.isOpen && o.dueOn.isBefore(_today)),
      ...all.where((o) => !o.dueOn.isBefore(_today) && o.status.isOpen).take(3),
    ];
    _past = all
        .where((o) => !o.status.isOpen)
        .toList()
        .reversed
        .take(12)
        .toList();
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  Beneficiary? get _beneficiary {
    final id = _plan.beneficiaryId;
    if (id == null) return null;
    try {
      return widget.ledger.beneficiaries.byId(id);
    } on BeneficiaryException {
      return null;
    }
  }

  Future<void> _edit() async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            PlanFormScreen(ledger: widget.ledger, plan: _plan, now: widget.now),
      ),
    );
    if (changed == true) _reload();
  }

  void _act(_PlanAction action) {
    final plans = widget.ledger.plans;
    switch (action) {
      case _PlanAction.pause:
        plans.pause(_plan.id);
      case _PlanAction.resume:
        plans.resume(_plan.id);
      case _PlanAction.archive:
        plans.archive(_plan.id);
      case _PlanAction.restore:
        plans.restore(_plan.id);
    }
    _reload();
  }

  Future<void> _openOccurrence(Occurrence occurrence) async {
    // Paying, recording or linking opens a screen once the sheet has closed.
    final screen = await showModalBottomSheet<Widget>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => OccurrenceSheet(
        ledger: widget.ledger,
        plan: _plan,
        occurrence: occurrence,
        beneficiary: _beneficiary,
        payments: widget.payments,
        now: widget.now,
      ),
    );
    if (screen != null && mounted) {
      await Navigator.of(context)
          .push<void>(MaterialPageRoute(builder: (_) => screen));
    }
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final beneficiary = _beneficiary;
    final category = plan.categoryId == null
        ? null
        : widget.ledger
              .categories(LedgerAccountKind.expense, includeArchived: true)
              .where((c) => c.id == plan.categoryId)
              .firstOrNull;
    final account = plan.sourceAccountId == null
        ? null
        : widget.ledger
              .accounts(includeArchived: true)
              .where((a) => a.id == plan.sourceAccountId)
              .firstOrNull;
    return Scaffold(
      appBar: AppBar(
        leadingWidth: RangaSpacing.gutter - 2 + RangaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: RangaSpacing.gutter - 2),
          child: RangaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(plan.title, style: RangaText.screenTitle),
        actions: [
          if (plan.status != PlanStatus.archived)
            IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _edit,
            ),
          PopupMenuButton<_PlanAction>(
            tooltip: 'More',
            onSelected: _act,
            itemBuilder: (_) => [
              if (plan.status == PlanStatus.active)
                const PopupMenuItem(
                  value: _PlanAction.pause,
                  child: Text('Pause'),
                ),
              if (plan.status == PlanStatus.paused)
                const PopupMenuItem(
                  value: _PlanAction.resume,
                  child: Text('Resume'),
                ),
              if (plan.status == PlanStatus.archived)
                const PopupMenuItem(
                  value: _PlanAction.restore,
                  child: Text('Restore'),
                )
              else
                const PopupMenuItem(
                  value: _PlanAction.archive,
                  child: Text('Archive'),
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
            Text(
              formatMoney(plan.schedule.amountMinor, plan.currency),
              style: RangaText.amount,
            ),
            const SizedBox(height: RangaSpacing.fine),
            Text(switch (plan.status) {
              PlanStatus.paused => 'Paused · ${scheduleLabel(plan.schedule)}',
              PlanStatus.archived =>
                'Archived · ${scheduleLabel(plan.schedule)}',
              PlanStatus.active => scheduleLabel(plan.schedule),
            }, style: RangaText.bodySmall),
            const SizedBox(height: RangaSpacing.screen),
            if (category != null) _Fact('Category', category.name),
            if (beneficiary != null) _Fact('Pay to', beneficiary.displayName),
            if (account != null) _Fact('Pay from', account.name),
            if (plan.note case final note?) _Fact('Note', note),
            if (plan.remindBefore case final before?)
              _Fact('Remind me', before.label),
            if (_coming.isNotEmpty) ...[
              const SizedBox(height: RangaSpacing.screen),
              Semantics(
                header: true,
                child: Text('Coming up', style: RangaText.sectionTitle),
              ),
              for (final occurrence in _coming) ...[
                Divider(color: RangaColors.border),
                _OccurrenceRow(
                  occurrence: occurrence,
                  today: _today,
                  onTap: () => _openOccurrence(occurrence),
                ),
              ],
            ],
            if (_past.isNotEmpty) ...[
              const SizedBox(height: RangaSpacing.screen),
              Semantics(
                header: true,
                child: Text('History', style: RangaText.sectionTitle),
              ),
              for (final occurrence in _past) ...[
                Divider(color: RangaColors.border),
                _OccurrenceRow(
                  occurrence: occurrence,
                  today: _today,
                  onTap: () => _openOccurrence(occurrence),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

enum _PlanAction { pause, resume, archive, restore }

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

class _OccurrenceRow extends StatelessWidget {
  const _OccurrenceRow({
    required this.occurrence,
    required this.today,
    required this.onTap,
  });

  final Occurrence occurrence;
  final DateTime today;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final open = occurrence.status.isOpen;
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final label = Text(
      occurrenceLabel(occurrence, today),
      style: RangaText.body.copyWith(
        color: occurrence.status == OccurrenceStatus.overdue
            ? RangaColors.warningText
            : null,
      ),
    );
    final amount = Text(
      formatMoney(
        open ? occurrence.remainingMinor : occurrence.expectedMinor,
        occurrence.currency,
      ),
      style: RangaText.body.copyWith(fontWeight: FontWeight.w600),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [label, amount],
                    )
                  : label,
            ),
            if (!stacked) amount,
            const SizedBox(width: RangaSpacing.fine),
            Icon(Icons.chevron_right, color: RangaColors.tertiaryText),
          ],
        ),
      ),
    );
  }
}

// --------------------------------------------------------------- Occurrence

/// One occurrence: where it stands, what paid it, and what can be done.
class OccurrenceSheet extends StatelessWidget {
  const OccurrenceSheet({
    super.key,
    required this.ledger,
    required this.plan,
    required this.occurrence,
    this.beneficiary,
    this.payments,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final PlannedPayment plan;
  final Occurrence occurrence;
  final Beneficiary? beneficiary;
  final PaymentOrchestrator? payments;
  final DateTime Function() now;

  void _pay(BuildContext context) => Navigator.of(
    context,
  ).pop<Widget>(payScreenFor(ledger, payments!, plan, occurrence, beneficiary));

  void _record(BuildContext context) => Navigator.of(context)
      .pop<Widget>(recordScreenFor(ledger, plan, occurrence, beneficiary, now));

  void _link(BuildContext context) {
    Navigator.of(context).pop<Widget>(
      LinkTransactionScreen(
        ledger: ledger,
        plan: plan,
        occurrence: occurrence,
        now: now,
      ),
    );
  }

  Future<void> _changeAmount(BuildContext context) async {
    final navigator = Navigator.of(context);
    final controller = TextEditingController(
      text: formatAmount(occurrence.expectedMinor, occurrence.currency),
    );
    final key = GlobalKey<FormState>();
    final amount = await showDialog<int>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('Amount this time'),
        content: Form(
          key: key,
          child: AmountField(
            label: 'Amount',
            controller: controller,
            currency: occurrence.currency,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (!key.currentState!.validate()) return;
              Navigator.of(dialog)
                  .pop(parseAmount(controller.text, occurrence.currency));
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (amount == null || amount == 0) return;
    ledger.plans.setAmount(plan.id, occurrence.dueOn, amount);
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) {
    final plans = ledger.plans;
    final today = rwandaToday(now());
    final settlements = plans.settlementsOf(plan.id, occurrence.dueOn);
    final open = occurrence.status.isOpen;
    final canPay =
        open && payments != null && canPayFrom(ledger, occurrence.currency);
    void run(void Function() action) {
      action();
      Navigator.of(context).pop();
    }

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          RangaSpacing.gutter,
          0,
          RangaSpacing.gutter,
          RangaSpacing.screen,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(plan.title, style: RangaText.sectionTitle),
            const SizedBox(height: RangaSpacing.fine),
            Text(
              occurrenceLabel(occurrence, today),
              style: RangaText.bodySmall,
            ),
            const SizedBox(height: RangaSpacing.base),
            Text(
              formatMoney(
                open ? occurrence.remainingMinor : occurrence.expectedMinor,
                occurrence.currency,
              ),
              style: RangaText.amount,
            ),
            for (final settlement in settlements)
              _SettledBy(
                ledger: ledger,
                settlement: settlement,
                now: now,
                onUnlink: () => run(
                  () => plans.unsettle(
                    planId: plan.id,
                    dueOn: occurrence.dueOn,
                    transactionId: settlement.transactionId,
                  ),
                ),
              ),
            const SizedBox(height: RangaSpacing.base),
            if (canPay)
              _Action(Icons.send_outlined, 'Pay now', () => _pay(context)),
            if (open) ...[
              _Action(
                Icons.edit_note_outlined,
                'Record payment',
                () => _record(context),
              ),
              _Action(Icons.link, 'Link a transaction', () => _link(context)),
              _Action(
                Icons.tune,
                'Change amount',
                () => _changeAmount(context),
              ),
              if (occurrence.settledMinor == 0)
                _Action(
                  Icons.redo,
                  'Skip this one',
                  () => run(() => plans.skip(plan.id, occurrence.dueOn)),
                ),
            ] else if (occurrence.choice != null)
              _Action(
                Icons.undo,
                'Reopen',
                () => run(() => plans.reopen(plan.id, occurrence.dueOn)),
              ),
          ],
        ),
      ),
    );
  }
}

class _Action extends StatelessWidget {
  const _Action(this.icon, this.label, this.onTap);

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: RangaColors.primary),
      title: Text(label),
      onTap: onTap,
    );
  }
}

/// A transaction counted towards the occurrence, and a way to stop counting
/// it.
class _SettledBy extends StatelessWidget {
  const _SettledBy({
    required this.ledger,
    required this.settlement,
    required this.now,
    required this.onUnlink,
  });

  final Ledger ledger;
  final Settlement settlement;
  final DateTime Function() now;
  final VoidCallback onUnlink;

  @override
  Widget build(BuildContext context) {
    final item = ledger.activityItem(settlement.transactionId);
    return Row(
      children: [
        Expanded(
          child: Text(
            '${itemListTitle(item)} · '
            '${formatMoney(settlement.amountMinor, settlement.currency)} · '
            '${formatActivityWhen(item.occurredAt, now())}',
            style: RangaText.bodySmall,
          ),
        ),
        TextButton(onPressed: onUnlink, child: const Text('Unlink')),
      ],
    );
  }
}

// ---------------------------------------------------------------------- Link

/// Transactions that could have paid an occurrence, most likely first. The
/// person picks one; nothing new is posted.
class LinkTransactionScreen extends StatelessWidget {
  const LinkTransactionScreen({
    super.key,
    required this.ledger,
    required this.plan,
    required this.occurrence,
    this.now = DateTime.now,
  });

  final Ledger ledger;
  final PlannedPayment plan;
  final Occurrence occurrence;
  final DateTime Function() now;

  Future<void> _choose(BuildContext context, LinkCandidate candidate) async {
    final plans = ledger.plans;
    final left = occurrence.remainingMinor;
    final paid = candidate.availableMinor;
    void settle(int amount, {bool different = false}) => plans.settle(
      planId: plan.id,
      dueOn: occurrence.dueOn,
      transactionId: candidate.transactionId,
      amountMinor: amount,
      amountWasDifferent: different,
    );
    final navigator = Navigator.of(context);
    if (paid == left) {
      settle(paid);
      _adoptCategory(candidate.transactionId);
      ledger.repayLoanOfPlan(plan.id, candidate.transactionId);
      navigator.pop();
      return;
    }
    final currency = occurrence.currency;
    final choice = await showDialog<_LinkAs>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
          '${formatMoney(paid, currency)} paid, '
          '${formatMoney(left, currency)} due',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(_LinkAs.part),
            child: Text(
              paid > left
                  ? 'Count ${formatMoney(left, currency)}'
                  : 'Part of it',
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(_LinkAs.different),
            child: const Text('Amount was different'),
          ),
        ],
      ),
    );
    if (choice == null) return;
    switch (choice) {
      case _LinkAs.part:
        settle(paid > left ? left : paid);
      case _LinkAs.different:
        settle(paid, different: true);
    }
    _adoptCategory(candidate.transactionId);
    ledger.repayLoanOfPlan(plan.id, candidate.transactionId);
    navigator.pop();
  }

  /// An uncategorised transaction takes the plan's category; one the person
  /// already categorised keeps theirs.
  void _adoptCategory(String transactionId) {
    final category = plan.categoryId;
    final current = ledger.activityItem(transactionId).categoryId;
    if (category == null ||
        (current != null && current != uncategorizedCategoryId(false))) {
      return;
    }
    try {
      ledger.changeCategory(transactionId: transactionId, categoryId: category);
    } on LedgerException {
      // A kind that can't take a category stays as it is.
    }
  }

  @override
  Widget build(BuildContext context) {
    final candidates = ledger.plans.linkCandidates(plan.id, occurrence.dueOn);
    return Scaffold(
      appBar: AppBar(title: const Text('Link a transaction')),
      body: SafeArea(
        child: candidates.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(RangaSpacing.screen),
                  child: Text(
                    'No payments near ${dayLabel(occurrence.dueOn)}.',
                    style: RangaText.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: RangaSpacing.gutter - 12,
                  vertical: RangaSpacing.base,
                ),
                children: [
                  for (final candidate in candidates)
                    Builder(
                      builder: (context) {
                        final item = ledger.activityItem(
                          candidate.transactionId,
                        );
                        return ActivityTile(
                          icon: itemIcon(item),
                          title: itemListTitle(item),
                          subtitle: formatActivityWhen(item.occurredAt, now()),
                          status: candidate.isSamePerson ? plan.title : null,
                          amount: itemAmount(item),
                          isPositive: itemIsPositive(item),
                          onTap: () => _choose(context, candidate),
                        );
                      },
                    ),
                ],
              ),
      ),
    );
  }
}

enum _LinkAs { part, different }

/// Pay, filled in from [occurrence]; the payment settles it once it's posted.
Widget payScreenFor(
  Ledger ledger,
  PaymentOrchestrator payments,
  PlannedPayment plan,
  Occurrence occurrence,
  Beneficiary? beneficiary,
) => SendMoneyScreen(
  ledger: ledger,
  payments: payments,
  beneficiary: beneficiary,
  sourceAccountId: plan.sourceAccountId,
  planned: PlannedPay(
    planId: plan.id,
    dueOn: occurrence.dueOn,
    amountMinor: occurrence.remainingMinor,
    categoryId: plan.categoryId,
  ),
);

/// Add transaction, filled in from [occurrence]; what's saved settles it. A
/// loan's installment is recorded as a repayment of it.
Widget recordScreenFor(
  Ledger ledger,
  PlannedPayment plan,
  Occurrence occurrence,
  Beneficiary? beneficiary,
  DateTime Function() now,
) => plan.loanId != null
    ? RepaymentFormScreen(
        ledger: ledger,
        loan: ledger.loan(plan.loanId!),
        installment: occurrence,
        now: now,
      )
    : AddTransactionScreen(
        ledger: ledger,
        accountId: ledger.accounts().any((a) => a.id == plan.sourceAccountId)
            ? plan.sourceAccountId
            : null,
        now: now,
        start: RecordStart(
          amountMinor: occurrence.remainingMinor,
          currency: occurrence.currency,
          categoryId: plan.categoryId,
          beneficiary: beneficiary,
          description: plan.title,
        ),
        onRecorded: (transactionId, amountMinor, currency) {
          // Recorded in another currency, it can still be linked by hand.
          if (currency != occurrence.currency) return;
          ledger.plans.settleWith(
            planId: plan.id,
            dueOn: occurrence.dueOn,
            transactionId: transactionId,
            amountMinor: amountMinor,
          );
        },
      );

/// The plan's beneficiary, if it still has one saved.
Beneficiary? beneficiaryOf(Ledger ledger, PlannedPayment plan) {
  final id = plan.beneficiaryId;
  if (id == null) return null;
  try {
    return ledger.beneficiaries.byId(id);
  } on BeneficiaryException {
    return null;
  }
}

/// Whether there's an account Ranga can start payments from, in [currency].
bool canPayFrom(Ledger ledger, String currency) => ledger.accounts().any(
  (account) => account.fundingProvider != null && account.currency == currency,
);
