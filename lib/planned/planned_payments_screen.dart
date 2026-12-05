import 'package:flutter/material.dart';

import '../brands/brand_icon.dart';
import '../brands/brand_resolver.dart';
import '../brands/brands.dart';
import '../widgets/motion.dart';
import '../accounts/accounts_screen.dart' show TungaBackButton;
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_icons.dart';
import '../ledger/currency.dart';
import '../fx/consolidated_total.dart';
import '../insights/month_bounds.dart';
import '../discovery/suggestions.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../loans/loans_screen.dart';
import '../payments/payment_orchestrator.dart';
import '../payments/send_money_screen.dart';
import '../theme/tunga_theme.dart';
import '../transactions/activity_labels.dart';
import '../transactions/activity_summary.dart';
import '../transactions/activity_tile.dart';
import '../transactions/add_transaction_screen.dart';
import '../widgets/figure_parts.dart';
import '../widgets/form_helpers.dart';
import 'auto_link.dart';
import 'due_dates.dart';
import 'plan_form_screen.dart';
import 'planned_calendar.dart';
import 'planned_labels.dart';
import 'planned_types.dart';

enum _Show { upcoming, overdue, done, archived }

/// Which plans show, by direction: both, only money going out, or only
/// money coming in. Applies with whichever of [_Show] is chosen.
enum _Type {
  all('All'),
  bills('Bills'),
  subscriptions('Subscriptions'),
  income('Income');

  const _Type(this.label);

  final String label;

  /// Whether [plan] shows. A loan's installments show only under All.
  bool includes(PlannedPayment? plan) => switch (this) {
    _Type.all => true,
    _Type.bills => plan?.type == PlannedType.bill,
    _Type.subscriptions => plan?.type == PlannedType.subscription,
    _Type.income => plan?.isIncome ?? false,
  };

  /// Whether it shows payments rather than income.
  bool get isPayments => this == bills || this == subscriptions;
}

/// Planned payments: overdue ones called out, a week's or a month's calendar
/// with a dot on each day something is due, then what's coming up, what's overdue, what's done, and plans put away.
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
  _Type _type = _Type.all;
  List<Occurrence> _upcoming = const [];
  List<Occurrence> _overdue = const [];
  List<Occurrence> _done = const [];
  List<Occurrence> _thisMonth = const [];

  /// Everything due this month, whatever became of it.
  List<Occurrence> _period = const [];
  List<PlannedPayment> _archived = const [];
  Map<String, PlannedPayment> _plans = const {};

  /// A day in the calendar's week, or month when [_isMonth].
  late DateTime _anchor = widget.ledger.plans.today;
  bool _isMonth = false;

  /// What falls due in the days the calendar shows.
  List<Occurrence> _inView = const [];

  /// The day tapped on the calendar, whose payments show instead of the rest.
  DateTime? _day;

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
    final today = plans.today;
    _thisMonth = [
      for (final occurrence in plans.occurrences(
        from: today,
        to: _monthEnd(today),
      ))
        if (occurrence.status.isOpen &&
            _plans[occurrence.planId]?.status == PlanStatus.active)
          occurrence,
    ];
    final bounds = monthBounds(DateTime(today.year, today.month, today.day));
    _period = plans.occurrences(
      from: calendarDay(bounds.from.year, bounds.from.month, bounds.from.day),
      to: _monthEnd(today),
    );
    final (from, to) = calendarRange(_anchor, month: _isMonth);
    _inView = plans.occurrences(from: from, to: to);
    _archived = [
      for (final plan in _plans.values)
        if (plan.status == PlanStatus.archived) plan,
    ];
    if (_show == _Show.overdue && _overdue.isEmpty) _show = _Show.upcoming;
    if (_show == _Show.archived && _archived.isEmpty) _show = _Show.upcoming;
    // In RWF, what mobile money moves in.
    _suggestion = _plans.isEmpty
        ? planSuggestion(widget.ledger, now: widget.now(), currency: 'RWF')
        : null;
  }

  /// A regular payment or income spotted in the records, to plan first.
  Suggestion? _suggestion;

  Future<void> _plan(Suggestion suggestion) async {
    await openSuggestion(context, widget.ledger, suggestion, now: widget.now);
    _reload();
  }

  void _answer(void Function(String key) answer) {
    final suggestion = _suggestion;
    if (suggestion == null) return;
    answer(suggestion.key);
    setState(() => _suggestion = null);
  }

  void _reload() {
    if (mounted) setState(_load);
  }

  void _move(int by) => setState(() {
    _anchor = _isMonth
        ? calendarDay(_anchor.year, _anchor.month + by, 1)
        : calendarDay(_anchor.year, _anchor.month, _anchor.day + 7 * by);
    _day = null;
    _load();
  });

  /// Between a week and the whole month. Back to a week, it's the chosen
  /// day's, else today's when today is in the month, else the month's first.
  void _toggle() => setState(() {
    final today = widget.ledger.plans.today;
    if (_isMonth) {
      _anchor =
          _day ??
          (today.year == _anchor.year && today.month == _anchor.month
              ? today
              : calendarDay(_anchor.year, _anchor.month, 1));
    }
    _isMonth = !_isMonth;
    if (_day case final day?
        when !_isMonth && weekStart(day) != weekStart(_anchor)) {
      _day = null;
    }
    _load();
  });

  void _reviewOverdue() => setState(() {
    _day = null;
    _show = _Show.overdue;
    // The banner is about payments; income alone would hide them.
    if (!_type.isPayments) _type = _Type.all;
  });

  bool _shows(Occurrence occurrence) =>
      _type.includes(_plans[occurrence.planId]);

  List<Occurrence> _ofType(List<Occurrence> occurrences) => [
    for (final occurrence in occurrences)
      if (_shows(occurrence)) occurrence,
  ];

  /// What a list says when there's nothing in it for this choice.
  String get _emptyLabel {
    final what = switch (_type) {
      _Type.all => null,
      _Type.bills => 'bills',
      _Type.subscriptions => 'subscriptions',
      _Type.income => 'income',
    };
    return switch (_show) {
      _Show.upcoming =>
        what == null ? 'Nothing coming up.' : 'No $what coming up.',
      _Show.overdue => what == null ? 'Nothing overdue.' : 'No $what overdue.',
      _Show.done => switch (_type) {
        _Type.all => 'Nothing done yet.',
        _Type.income => 'No income received yet.',
        _ => 'No $what paid yet.',
      },
      _Show.archived =>
        what == null ? 'Nothing archived.' : 'No archived $what.',
    };
  }

  void _tapDay(DateTime day) => setState(() {
    final tapped = calendarDay(day.year, day.month, day.day);
    _day = tapped == _day ? null : tapped;
  });

  /// A dot for each day something is due: warning when overdue, quiet when
  /// all of it is done.
  Map<DateTime, Color> get _marks {
    final marks = <DateTime, Color>{};
    for (final occurrence in _inView) {
      if (!_shows(occurrence)) continue;
      final day = occurrence.dueOn;
      final colour = switch (occurrence.status) {
        OccurrenceStatus.overdue => TungaColors.warningText,
        final status when status.isOpen => TungaColors.primary,
        _ => TungaColors.tertiaryText,
      };
      final before = marks[day];
      if (before == null ||
          before == TungaColors.tertiaryText ||
          colour == TungaColors.warningText) {
        marks[day] = colour;
      }
    }
    return marks;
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
    final occurrences = _ofType(switch (_show) {
      _Show.upcoming => _upcoming,
      _Show.overdue => _overdue,
      _Show.done => _done,
      _Show.archived => const <Occurrence>[],
    });
    final overdue = _ofType(_overdue);
    final archived = [
      for (final plan in _archived)
        if (_type.includes(plan)) plan,
    ];
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text('Planned payments', style: TungaText.screenTitle),
        ),
      ),
      floatingActionButton: isEmpty
          ? null
          : AddButton(tooltip: 'Add planned payment', onPressed: _add),
      body: SafeArea(
        child: isEmpty
            ? _Empty(
                onAdd: _add,
                spotted: switch (_suggestion) {
                  final suggestion? => SuggestionBanner(
                    suggestion: suggestion,
                    isHidden: false,
                    onAct: () => _plan(suggestion),
                    onSnooze: () => _answer(widget.ledger.discovery.snooze),
                    onDismiss: () => _answer(widget.ledger.discovery.dismiss),
                  ),
                  null => null,
                },
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(
                  TungaSpacing.gutter,
                  TungaSpacing.base,
                  TungaSpacing.gutter,
                  TungaSpacing.fabClearance,
                ),
                children: staggered([
                  if (_overdue.any((o) => !o.isIncome)) ...[
                    _OverdueBanner(
                      overdue: [
                        for (final occurrence in _overdue)
                          if (!occurrence.isIncome) occurrence,
                      ],
                      today: today,
                      onReview: _reviewOverdue,
                    ),
                    const SizedBox(height: TungaSpacing.screen),
                  ],
                  PlannedCalendar(
                    anchor: _anchor,
                    isMonth: _isMonth,
                    today: today,
                    selectedDay: _day,
                    marks: _marks,
                    onMove: _move,
                    onToggle: _toggle,
                    onDayTap: _tapDay,
                  ),
                  const SizedBox(height: TungaSpacing.base),
                  Divider(color: TungaColors.border, height: 1),
                  const SizedBox(height: TungaSpacing.screen),
                  // Which kind shows applies to the calendar, a chosen day and
                  // each list, so it stays above them all.
                  // One line when both fit; else the menu goes under the kinds.
                  OverflowBar(
                    alignment: MainAxisAlignment.spaceBetween,
                    spacing: TungaSpacing.base,
                    overflowSpacing: TungaSpacing.base,
                    children: [
                      Wrap(
                        spacing: TungaSpacing.base,
                        runSpacing: TungaSpacing.base,
                        children: [
                          for (final type in _Type.values)
                            PlanChip(
                              label: type.label,
                              isSelected: type == _type,
                              onTap: () => setState(() => _type = type),
                            ),
                        ],
                      ),
                      // A chosen day shows everything due on it, whatever
                      // became of it.
                      if (_day == null)
                        _StatusFilter(
                          show: _show,
                          overdue: overdue.length,
                          hasArchived: _archived.isNotEmpty,
                          onChanged: (show) => setState(() => _show = show),
                        ),
                    ],
                  ),
                  const SizedBox(height: TungaSpacing.screen),
                  if (_day case final day?)
                    ..._dayList(day, today)
                  else ...[
                    _MonthSummary(
                      due: _ofType(_thisMonth),
                      today: today,
                      ledger: widget.ledger,
                      type: _type,
                    ),
                    if (_type != _Type.income)
                      _PeriodBreakdown(
                        due: [
                          for (final occurrence in _ofType(_period))
                            if (!occurrence.isIncome) occurrence,
                        ],
                        ledger: widget.ledger,
                      ),
                    const SizedBox(height: TungaSpacing.screen + 4),
                    if (_show == _Show.archived && archived.isNotEmpty)
                      for (final plan in archived) ...[
                        Divider(color: TungaColors.border, height: 1),
                        _PlanRow(
                          plan: plan,
                          subtitle: [
                            TextSpan(
                              text: 'Archived · ${plan.schedule.repeatText}',
                            ),
                          ],
                          amountMinor: plan.schedule.amountMinor,
                          ledger: widget.ledger,
                          onTap: () => _open(plan.id),
                        ),
                      ]
                    else if (occurrences.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: TungaSpacing.screen,
                        ),
                        child: Text(_emptyLabel, style: TungaText.bodySmall),
                      )
                    else if (_show == _Show.upcoming)
                      for (final (index, group) in _byDay(
                        occurrences,
                      ).indexed) ...[
                        if (index > 0)
                          const SizedBox(height: TungaSpacing.screen + 8),
                        _DayHeading(
                          day: group.first.dueOn,
                          today: today,
                          total: _totalLabel(group, widget.ledger),
                        ),
                        for (final (position, occurrence) in group.indexed)
                          if (_plans[occurrence.planId] case final plan?) ...[
                            if (position > 0)
                              Divider(color: TungaColors.border, height: 1),
                            _PlanRow(
                              plan: plan,
                              subtitle: _planLabel(
                                widget.ledger,
                                plan,
                                occurrence,
                                today,
                              ),
                              amountMinor: occurrence.remainingMinor,
                              ledger: widget.ledger,
                              onTap: () => _open(plan.id),
                            ),
                          ],
                      ]
                    else
                      for (final occurrence in occurrences)
                        if (_plans[occurrence.planId] case final plan?) ...[
                          Divider(color: TungaColors.border, height: 1),
                          _PlanRow(
                            plan: plan,
                            subtitle: [
                              TextSpan(
                                text: occurrenceLabel(occurrence, today),
                                style:
                                    occurrence.status ==
                                        OccurrenceStatus.overdue
                                    ? TextStyle(color: TungaColors.warningText)
                                    : null,
                              ),
                            ],
                            amountMinor: occurrence.status.isOpen
                                ? occurrence.remainingMinor
                                : occurrence.expectedMinor,
                            ledger: widget.ledger,
                            onTap: () => _open(plan.id),
                          ),
                        ],
                  ],
                ]),
              ),
      ),
    );
  }

  /// What's due on [day], whatever became of it.
  List<Widget> _dayList(DateTime day, DateTime today) {
    final due = [
      for (final occurrence in _inView)
        if (occurrence.dueOn == day && _shows(occurrence)) occurrence,
    ];
    return [
      _DayHeading(
        day: day,
        today: today,
        total: due.isEmpty ? null : _totalLabel(due, widget.ledger),
      ),
      if (due.isEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: TungaSpacing.base),
          child: Text('Nothing due.', style: TungaText.bodySmall),
        ),
      for (final (position, occurrence) in due.indexed)
        if (_plans[occurrence.planId] case final plan?) ...[
          if (position > 0) Divider(color: TungaColors.border, height: 1),
          _PlanRow(
            plan: plan,
            // The heading has the date; say only what became of it.
            subtitle:
                occurrence.status.isOpen &&
                    occurrence.status != OccurrenceStatus.overdue
                ? _planLabel(widget.ledger, plan, occurrence, today)
                : [
                    TextSpan(
                      text: occurrenceLabel(occurrence, today),
                      style: occurrence.status == OccurrenceStatus.overdue
                          ? TextStyle(color: TungaColors.warningText)
                          : null,
                    ),
                  ],
            amountMinor: occurrence.status.isOpen
                ? occurrence.remainingMinor
                : occurrence.expectedMinor,
            ledger: widget.ledger,
            onTap: () => _open(plan.id),
          ),
        ],
      const SizedBox(height: TungaSpacing.base),
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton(
          onPressed: () => setState(() => _day = null),
          child: const Text('Show all'),
        ),
      ),
    ];
  }
}

/// [occurrences] in runs of the same day, in order.
List<List<Occurrence>> _byDay(List<Occurrence> occurrences) {
  final days = <List<Occurrence>>[];
  for (final occurrence in occurrences) {
    if (days.lastOrNull?.last.dueOn == occurrence.dueOn) {
      days.last.add(occurrence);
    } else {
      days.add([occurrence]);
    }
  }
  return days;
}

/// What [occurrences] come to, each currency apart, with income on its own:
/// `RWF 735,000 · +RWF 500,000`.
String _totalLabel(List<Occurrence> occurrences, Ledger ledger) {
  final out = <String, int>{};
  final income = <String, int>{};
  for (final occurrence in occurrences) {
    final totals = occurrence.isIncome ? income : out;
    totals[occurrence.currency] =
        (totals[occurrence.currency] ?? 0) + occurrence.remainingMinor;
  }
  // Several currencies are added up in the reporting currency, if they can be.
  List<String> shown(Map<String, int> totals, String sign) {
    final combined = combinedTotal(
      totals,
      ledger.reportingCurrency,
      ledger.rates,
    );
    if (combined != null) {
      return [
        '$sign${formatMoney(combined.total.minor, combined.total.currency)}',
      ];
    }
    return [
      for (final MapEntry(key: currency, value: minor) in totals.entries)
        '$sign${formatMoney(minor, currency)}',
    ];
  }

  return [...shown(out, ''), ...shown(income, '+')].join(' · ');
}

/// The categories a plan's category is one of: income for income.
LedgerAccountKind _categoryKind(PlannedPayment plan) =>
    plan.isIncome ? LedgerAccountKind.income : LedgerAccountKind.expense;

/// Under an upcoming plan, how often, its category, and whether the amount is
/// an estimate; or what's left when part is paid.
List<InlineSpan> _planLabel(
  Ledger ledger,
  PlannedPayment plan,
  Occurrence occurrence,
  DateTime today,
) {
  if (occurrence.status == OccurrenceStatus.partlyPaid) {
    return [TextSpan(text: occurrenceLabel(occurrence, today))];
  }
  final id = plan.categoryId;
  final category = id == null
      ? null
      : ledger
            .categories(_categoryKind(plan), includeArchived: true)
            .where((category) => category.id == id)
            .firstOrNull;
  return [
    TextSpan(
      text: [
        plan.schedule.repeatText,
        ?category?.name,
        if (plan.amountIsEstimate) 'Estimate',
      ].join(' · '),
    ),
  ];
}

/// A day's heading: `Fri 20 Nov · in 7 days`, and what's due on it.
class _DayHeading extends StatelessWidget {
  const _DayHeading({required this.day, required this.today, this.total});

  final DateTime day;
  final DateTime today;
  final String? total;

  static const _weekdays = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  @override
  Widget build(BuildContext context) {
    final days = day.difference(today).inDays;
    final soon = switch (days) {
      < 0 => null,
      0 => 'today',
      1 => 'tomorrow',
      <= 31 => 'in $days days',
      _ => null,
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: TungaSpacing.fine),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: TungaSpacing.base,
            children: [
              Semantics(
                header: true,
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text:
                            '${_weekdays[day.weekday % 7]} '
                            '${dayLabel(day, today: today)}',
                      ),
                      if (soon != null)
                        TextSpan(
                          text: ' · $soon',
                          style: TextStyle(
                            color: TungaColors.primary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                  style: TungaText.body.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (total case final text?)
                Text(
                  text,
                  style: TungaText.bodySmall.copyWith(
                    color: TungaColors.secondaryText,
                  ),
                ),
            ],
          ),
          const SizedBox(height: TungaSpacing.base),
          Divider(color: TungaColors.border, height: 1),
        ],
      ),
    );
  }
}

/// How many are overdue and since when, with a way to see them.
class _OverdueBanner extends StatelessWidget {
  const _OverdueBanner({
    required this.overdue,
    required this.today,
    required this.onReview,
  });

  final List<Occurrence> overdue;
  final DateTime today;
  final VoidCallback onReview;

  @override
  Widget build(BuildContext context) {
    final oldest = overdue
        .map((occurrence) => occurrence.dueOn)
        .reduce((a, b) => a.isBefore(b) ? a : b);
    final count = overdue.length;
    final colour = TungaColors.warningText;
    // At large text only the arrow says it opens.
    final roomy = MediaQuery.textScalerOf(context).scale(1) <= 1.5;
    return Material(
      color: TungaColors.warningSurface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onReview,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          child: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: colour.withValues(alpha: 0.12),
                ),
                child: Text(
                  '!',
                  style: TungaText.body.copyWith(
                    color: colour,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      count == 1
                          ? '1 payment overdue'
                          : '$count payments overdue',
                      style: TungaText.body.copyWith(
                        color: colour,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${count == 1 ? 'Due' : 'Oldest due'} '
                      '${dayLabel(oldest, today: today)}',
                      style: TungaText.bodySmall.copyWith(
                        fontSize: 13,
                        color: colour,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: TungaSpacing.base),
              if (roomy)
                Text(
                  'Review',
                  style: TungaText.body.copyWith(
                    color: colour,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              Icon(Icons.chevron_right, size: 20, color: colour),
            ],
          ),
        ),
      ),
    );
  }
}

/// The last day of the month [today] is in, as a calendar day: the month's
/// end, or the 24th from payday.
DateTime _monthEnd(DateTime today) {
  final end = lastDay(
    monthBounds(DateTime(today.year, today.month, today.day)),
  );
  return calendarDay(end.year, end.month, end.day);
}

/// What's still due this month, from today, and what's still expected in.
class _MonthSummary extends StatelessWidget {
  const _MonthSummary({
    required List<Occurrence> due,
    required this.today,
    required this.ledger,
    this.type = _Type.all,
  }) : all = due;

  final List<Occurrence> all;
  final DateTime today;
  final Ledger ledger;

  /// Payments alone show what's due; income alone, what's expected in; both,
  /// how the two compare.
  final _Type type;

  @override
  Widget build(BuildContext context) {
    final out = [
      for (final occurrence in all)
        if (!occurrence.isIncome) occurrence,
    ];
    final coming = [
      for (final occurrence in all)
        if (occurrence.isIncome) occurrence,
    ];
    // From payday, the month is named by when it ends.
    final month = monthStart == MonthStart.first
        ? 'in ${monthLabel(today, today)}'
        : 'by ${shortDay(_monthEnd(today))}';
    final showsIncome = switch (type) {
      _Type.income => true,
      _Type.bills || _Type.subscriptions => false,
      // With only one kind planned, both reads as that kind.
      _Type.all => out.isEmpty && coming.isNotEmpty,
    };
    if (type == _Type.all && out.isNotEmpty && coming.isNotEmpty) {
      return _BothSummary(
        overline: 'Still to come $month',
        out: _sum(out, ledger),
        coming: _sum(coming, ledger),
        count: all.length,
      );
    }
    final occurrences = showsIncome ? coming : out;
    final total = _sum(occurrences, ledger);
    final count = occurrences.length;
    final label = switch ((showsIncome, count)) {
      (true, 0) => 'Nothing else expected',
      (true, 1) => '1 payment to come in',
      (true, _) => '$count payments to come in',
      (false, 0) => 'Nothing else due',
      (false, 1) => '1 payment to go',
      (false, _) => '$count payments to go',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Overline(showsIncome ? 'Expected $month' : 'Due $month'),
        const SizedBox(height: TungaSpacing.fine),
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(child: Text(label, style: TungaText.body)),
            const SizedBox(width: TungaSpacing.base),
            Text(
              '${showsIncome && total.minor > 0 ? '+' : ''}'
              '${formatMoney(total.minor, total.currency)}',
              style: TungaText.sectionTitle.copyWith(
                color: showsIncome ? TungaColors.primary : TungaColors.text,
              ),
            ),
          ],
        ),
        if (total.others.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              'plus ${total.others.join(', ')}',
              style: TungaText.bodySmall.copyWith(
                color: TungaColors.secondaryText,
              ),
            ),
          ),
      ],
    );
  }
}

/// What some occurrences come to: in the reporting currency when they can be
/// added up, else in the main currency with the rest listed.
typedef _Total = ({int minor, String currency, List<String> others});

_Total _sum(
  List<Occurrence> occurrences,
  Ledger ledger, [
  int Function(Occurrence) of = _remaining,
]) {
  final totals = <String, int>{};
  for (final occurrence in occurrences) {
    totals[occurrence.currency] =
        (totals[occurrence.currency] ?? 0) + of(occurrence);
  }
  final combined = combinedTotal(
    totals,
    ledger.reportingCurrency,
    ledger.rates,
  );
  if (combined != null) {
    return (
      minor: combined.total.minor,
      currency: combined.total.currency,
      others: const [],
    );
  }
  final main = totals.containsKey('RWF')
      ? 'RWF'
      : totals.keys.firstOrNull ?? 'RWF';
  return (
    minor: totals[main] ?? 0,
    currency: main,
    others: [
      for (final MapEntry(key: currency, value: minor) in totals.entries)
        if (currency != main) formatMoney(minor, currency),
    ],
  );
}

int _remaining(Occurrence occurrence) => occurrence.remainingMinor;

/// Payments due this month, all of them: what they come to, what's paid and
/// what's overdue. What's still to go is the figure above. Skipped and
/// cancelled ones don't count.
class _PeriodBreakdown extends StatelessWidget {
  const _PeriodBreakdown({required this.due, required this.ledger});

  final List<Occurrence> due;
  final Ledger ledger;

  @override
  Widget build(BuildContext context) {
    final counted = [
      for (final occurrence in due)
        if (occurrence.status != OccurrenceStatus.skipped &&
            occurrence.status != OccurrenceStatus.cancelled)
          occurrence,
    ];
    if (counted.isEmpty) return const SizedBox.shrink();
    final total = _sum(
      counted,
      ledger,
      (o) => o.settledMinor + o.remainingMinor,
    );
    final paid = _sum(counted, ledger, (o) => o.settledMinor);
    final overdue = _sum([
      for (final occurrence in counted)
        if (occurrence.status == OccurrenceStatus.overdue) occurrence,
    ], ledger);
    Widget figure(String label, _Total value, {Color? colour}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TungaText.bodySmall.copyWith(
              color: TungaColors.secondaryText,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              formatMoney(value.minor, value.currency),
              style: TungaText.body.copyWith(
                fontWeight: FontWeight.w700,
                color: colour,
              ),
            ),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: TungaSpacing.base),
      child: Row(
        children: [
          figure('This month', total),
          const SizedBox(width: TungaSpacing.base),
          figure('Paid', paid),
          const SizedBox(width: TungaSpacing.base),
          figure(
            'Overdue',
            overdue,
            colour: overdue.minor > 0 ? TungaColors.warningText : null,
          ),
        ],
      ),
    );
  }
}

class _Overline extends StatelessWidget {
  const _Overline(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    header: true,
    child: Text(text.toUpperCase(), style: TungaText.overline),
  );
}

/// Money going out and coming in, side by side: both amounts, a bar of how
/// they compare, and what's left once both happen.
class _BothSummary extends StatelessWidget {
  const _BothSummary({
    required this.overline,
    required this.out,
    required this.coming,
    required this.count,
  });

  final String overline;
  final _Total out;
  final _Total coming;
  final int count;

  @override
  Widget build(BuildContext context) {
    // Compared and netted only in one currency.
    final comparable =
        out.currency == coming.currency &&
        out.others.isEmpty &&
        coming.others.isEmpty;
    final net = coming.minor - out.minor;
    final strong = TungaText.body.copyWith(fontWeight: FontWeight.w700);
    final secondary = TungaText.bodySmall.copyWith(
      color: TungaColors.secondaryText,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Overline(overline),
        const SizedBox(height: TungaSpacing.fine),
        Text.rich(
          TextSpan(
            style: TungaText.body,
            children: [
              TextSpan(
                text: formatMoney(out.minor, out.currency),
                style: strong,
              ),
              const TextSpan(text: ' out  ·  '),
              TextSpan(
                text: '+${formatMoney(coming.minor, coming.currency)}',
                style: strong.copyWith(color: TungaColors.primary),
              ),
              const TextSpan(text: ' in'),
            ],
          ),
        ),
        if (comparable && out.minor + coming.minor > 0) ...[
          const SizedBox(height: TungaSpacing.base),
          ExcludeSemantics(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 8,
                child: Row(
                  // Empty boxes are as tall as they're made to be.
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (out.minor > 0)
                      Expanded(
                        flex: _share(out.minor, out.minor + coming.minor),
                        child: ColoredBox(
                          key: const ValueKey('bar-out'),
                          color: TungaColors.text,
                        ),
                      ),
                    if (out.minor > 0 && coming.minor > 0)
                      const SizedBox(width: 2),
                    if (coming.minor > 0)
                      Expanded(
                        flex: _share(coming.minor, out.minor + coming.minor),
                        child: ColoredBox(
                          key: const ValueKey('bar-in'),
                          color: TungaColors.primary,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
        const SizedBox(height: TungaSpacing.base),
        Text.rich(
          TextSpan(
            style: secondary,
            children: [
              TextSpan(text: count == 1 ? '1 payment' : '$count payments'),
              if (comparable) ...[
                const TextSpan(text: ' · net '),
                TextSpan(
                  text:
                      '${net >= 0 ? '+' : '−'}'
                      '${formatMoney(net.abs(), out.currency)}',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: net >= 0
                        ? TungaColors.primary
                        : TungaColors.warningText,
                  ),
                ),
              ],
              if (!comparable && [...out.others, ...coming.others].isNotEmpty)
                TextSpan(
                  text:
                      ' · plus ${[...out.others, ...coming.others].join(', ')}',
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// A part of the bar, out of 1,000, never so small it disappears.
  static int _share(int part, int whole) =>
      (part * 1000 / whole).round().clamp(20, 980);
}

/// Which occurrences the list shows: a menu on the right of the kinds, with
/// a dot on it while something is overdue and not shown.
class _StatusFilter extends StatelessWidget {
  const _StatusFilter({
    required this.show,
    required this.overdue,
    required this.hasArchived,
    required this.onChanged,
  });

  final _Show show;

  /// How many of the chosen kind are overdue.
  final int overdue;
  final bool hasArchived;
  final ValueChanged<_Show> onChanged;

  static String _label(_Show show) => switch (show) {
    _Show.upcoming => 'Upcoming',
    _Show.overdue => 'Overdue',
    _Show.done => 'Done',
    _Show.archived => 'Archived',
  };

  @override
  Widget build(BuildContext context) {
    final options = [
      _Show.upcoming,
      // Kept while chosen, so changing the kind never moves the list.
      if (overdue > 0 || show == _Show.overdue) _Show.overdue,
      _Show.done,
      if (hasArchived || show == _Show.archived) _Show.archived,
    ];
    final flagsOverdue = overdue > 0 && show != _Show.overdue;
    final badge = BoxDecoration(
      color: TungaColors.warningSurface,
      borderRadius: BorderRadius.circular(999),
    );
    return PopupMenuButton<_Show>(
      tooltip: 'Show',
      initialValue: show,
      onSelected: onChanged,
      position: PopupMenuPosition.under,
      itemBuilder: (context) => [
        for (final option in options)
          PopupMenuItem(
            value: option,
            child: Semantics(
              label: option == _Show.overdue && overdue > 0
                  ? 'Overdue, $overdue'
                  : null,
              excludeSemantics: option == _Show.overdue && overdue > 0,
              child: Row(
                children: [
                  SizedBox(
                    width: 28,
                    child: option == show
                        ? Icon(
                            Icons.check,
                            size: 18,
                            color: TungaColors.primary,
                          )
                        : null,
                  ),
                  Text(_label(option)),
                  if (option == _Show.overdue && overdue > 0) ...[
                    const SizedBox(width: TungaSpacing.base),
                    Container(
                      constraints: const BoxConstraints(minWidth: 22),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      alignment: Alignment.center,
                      decoration: badge,
                      child: Text(
                        '$overdue',
                        style: TungaText.caption.copyWith(
                          color: TungaColors.warningText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
      ],
      child: Semantics(
        button: true,
        label: flagsOverdue
            ? 'Show ${_label(show)}, $overdue overdue'
            : 'Show ${_label(show)}',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: TungaSpacing.tapTarget),
          child: Padding(
            padding: const EdgeInsets.only(left: TungaSpacing.base),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _label(show),
                  style: TungaText.chip.copyWith(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: TungaColors.text,
                  ),
                ),
                if (flagsOverdue) ...[
                  const SizedBox(width: 6),
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: TungaColors.warningText,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
                Icon(Icons.arrow_drop_down, color: TungaColors.secondaryText),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onAdd, this.spotted});

  final VoidCallback onAdd;

  /// Something regular found in the records, ready to plan.
  final Widget? spotted;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(TungaSpacing.screen),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_repeat, size: 48, color: TungaColors.primary),
            const SizedBox(height: TungaSpacing.screen),
            Text(
              'Stay ahead of bills',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: TungaSpacing.base),
            Text(
              'Plan rent, bills and income you expect, and get a reminder '
              'before each is due.',
              textAlign: TextAlign.center,
              style: TungaText.bodySmall,
            ),
            const SizedBox(height: TungaSpacing.screen),
            FilledButton(
              onPressed: onAdd,
              child: const Text('Add a planned payment'),
            ),
            if (spotted case final spotted?) ...[
              const SizedBox(height: TungaSpacing.screen + 8),
              spotted,
            ],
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
  });

  final PlannedPayment plan;
  final List<InlineSpan> subtitle;
  final int amountMinor;
  final Ledger ledger;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // At large text the amount goes under the name, so the name keeps room.
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final amount = Text(
      plan.isIncome
          ? '+${formatMoney(amountMinor, plan.currency)}'
          : formatMoney(amountMinor, plan.currency),
      style: plan.isIncome
          ? TungaText.figure.copyWith(color: TungaColors.primary)
          : TungaText.figure,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            planTile(ledger, plan),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(plan.title, style: TungaText.body),
                  const SizedBox(height: 2),
                  Text.rich(
                    TextSpan(children: subtitle),
                    style: TungaText.bodySmall.copyWith(fontSize: 13),
                  ),
                  if (stacked) ...[const SizedBox(height: 2), amount],
                ],
              ),
            ),
            if (!stacked) ...[const SizedBox(width: TungaSpacing.base), amount],
          ],
        ),
      ),
    );
  }
}

/// The brand a plan is for: the one chosen for it, else one its name says,
/// as with plans from before brands were chosen.
Brand? planBrand(PlannedPayment plan) =>
    BrandResolver.byId(plan.brandId) ?? BrandResolver.forTitle(plan.title);

/// The plan's brand, or else its category icon.
Widget planTile(Ledger ledger, PlannedPayment plan) => BrandIcon(
  brand: planBrand(plan),
  name: plan.title,
  fallback: IconTile(planIcon(ledger, plan)),
);

/// The plan's category icon, or a calendar without one.
IconData planIcon(Ledger ledger, PlannedPayment plan) {
  final id = plan.categoryId;
  if (id == null) return Icons.event_repeat;
  final category = ledger
      .categories(_categoryKind(plan), includeArchived: true)
      .where((category) => category.id == id)
      .firstOrNull;
  return categoryIcon(id, iconKey: category?.iconKey);
}

/// A text chip, with a count when there is one. Chosen, it's filled dark.
class PlanChip extends StatelessWidget {
  const PlanChip({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
    this.count = 0,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  /// Shown in a badge after the label, when more than none.
  final int count;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: isSelected,
      label: count > 0 ? '$label, $count' : null,
      excludeSemantics: count > 0,
      child: Material(
        color: isSelected ? TungaColors.text : Colors.transparent,
        shape: StadiumBorder(
          side: BorderSide(
            color: isSelected ? TungaColors.text : TungaColors.border,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: TungaSpacing.tapTarget,
            ),
            child: Padding(
              padding: EdgeInsets.only(left: 18, right: count > 0 ? 10 : 18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Wraps rather than overflowing a narrow phone at large text.
                  Flexible(
                    child: Text(
                      label,
                      style: TungaText.chip.copyWith(
                        fontSize: 14,
                        color: isSelected
                            ? TungaColors.background
                            : TungaColors.text,
                        fontWeight: isSelected
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ),
                  if (count > 0) ...[
                    const SizedBox(width: TungaSpacing.base),
                    Container(
                      // Grows with the text, so a large count isn't cut.
                      constraints: const BoxConstraints(
                        minWidth: 22,
                        minHeight: 22,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 1,
                      ),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: TungaColors.warningSurface,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '$count',
                        style: TungaText.caption.copyWith(
                          color: TungaColors.warningText,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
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
  Set<DateTime> _toConfirm = const {};
  int _paidMinor = 0;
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
    _toConfirm = plans.settledToConfirm(_plan.id);
    _paidMinor = all
        .where((o) => !o.status.isOpen)
        .fold(0, (sum, o) => sum + o.settledMinor);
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
              .categories(_categoryKind(plan), includeArchived: true)
              .where((c) => c.id == plan.categoryId)
              .firstOrNull;
    final account = plan.sourceAccountId == null
        ? null
        : widget.ledger
              .accounts(includeArchived: true)
              .where((a) => a.id == plan.sourceAccountId)
              .firstOrNull;
    String money(int minor) => formatMoney(minor, plan.currency);
    final schedule = plan.schedule;
    final startedOn = plan.schedules.first.startsOn;
    final isOnce = schedule.repeat == Repeat.once;
    final next = plan.status == PlanStatus.active ? _coming.firstOrNull : null;
    final later = next == null ? _coming : _coming.skip(1).toList();
    final when = isOnce
        ? 'on ${dayLabel(schedule.startsOn)}'
        : startedOn.isAfter(_today)
        ? 'from ${dayLabel(startedOn)}'
        : 'since ${dayLabel(startedOn)}';
    final caption = category == null
        ? '${when[0].toUpperCase()}${when.substring(1)}'
        : '${category.name} · $when';
    const sectionGap = SizedBox(height: TungaSpacing.screen + 12);
    return Scaffold(
      appBar: AppBar(
        leadingWidth: TungaSpacing.gutter - 2 + TungaSpacing.touchTarget,
        leading: const Padding(
          padding: EdgeInsets.only(left: TungaSpacing.gutter - 2),
          child: TungaBackButton(),
        ),
        titleSpacing: 12,
        title: Text(plan.title, style: TungaText.screenTitle),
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
            Align(
              alignment: Alignment.centerLeft,
              child: _RepeatPill(plan: plan),
            ),
            const SizedBox(height: TungaSpacing.screen),
            HeroFigure(
              minor: schedule.amountMinor,
              currency: plan.currency,
              caption: caption,
            ),
            if (next != null) ...[
              const SizedBox(height: TungaSpacing.screen + 12),
              _NextOccurrence(
                occurrence: next,
                today: _today,
                fullMinor: schedule.amountMinor,
                remindBefore: plan.remindBefore,
                money: money,
                onTap: () => _openOccurrence(next),
              ),
            ],
            if (plan.note case final note?) ...[
              const SizedBox(height: TungaSpacing.base),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.receipt_long_outlined,
                      size: 20,
                      color: TungaColors.softText,
                    ),
                    const SizedBox(width: TungaSpacing.screen),
                    Expanded(child: Text(note, style: TungaText.body)),
                  ],
                ),
              ),
            ],
            if (later.isNotEmpty) ...[
              sectionGap,
              const SectionHeading('Coming up'),
              for (final occurrence in later) ...[
                Divider(color: TungaColors.border, height: 1),
                _ComingRow(
                  occurrence: occurrence,
                  today: _today,
                  money: money,
                  onTap: () => _openOccurrence(occurrence),
                ),
              ],
            ],
            if (_past.isNotEmpty) ...[
              sectionGap,
              SectionHeading(
                'History',
                trailing: _paidMinor > 0
                    ? '${money(_paidMinor)} ${plan.isIncome ? 'received' : 'paid'}'
                    : null,
              ),
              for (final occurrence in _past) ...[
                Divider(color: TungaColors.border, height: 1),
                _HistoryRow(
                  occurrence: occurrence,
                  isToConfirm: _toConfirm.contains(occurrence.dueOn),
                  today: _today,
                  money: money,
                  onTap: () => _openOccurrence(occurrence),
                ),
              ],
            ],
            sectionGap,
            Text(
              'DETAILS',
              semanticsLabel: 'Details',
              style: TungaText.overline,
            ),
            const SizedBox(height: TungaSpacing.base),
            for (final (label, value) in [
              if (beneficiary != null) ('Pay to', beneficiary.displayName),
              if (account != null)
                (plan.isIncome ? 'Into' : 'Pay from', account.name),
              ('Remind me', plan.remindBefore?.label ?? 'Off'),
              if (!isOnce) ('Started', dayLabel(startedOn)),
              if (schedule.endsOn case final ends?) ('Ends', dayLabel(ends)),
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

enum _PlanAction { pause, resume, archive, restore }

/// How often the plan repeats, or that it's paused or put away.
class _RepeatPill extends StatelessWidget {
  const _RepeatPill({required this.plan});

  final PlannedPayment plan;

  @override
  Widget build(BuildContext context) {
    final repeat = plan.schedule.repeat;
    final (icon, label) = switch (plan.status) {
      PlanStatus.paused => (Icons.pause, 'Paused'),
      PlanStatus.archived => (Icons.inventory_2_outlined, 'Archived'),
      PlanStatus.active => (
        repeat == Repeat.once ? Icons.event_outlined : Icons.autorenew,
        repeatPhrase(repeat, plan.schedule.every),
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: TungaColors.raised,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: TungaColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: TungaColors.softText),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TungaText.chip.copyWith(
                fontSize: 14,
                color: TungaColors.softText,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The occurrence to deal with first, and when the phone reminds about it.
class _NextOccurrence extends StatelessWidget {
  const _NextOccurrence({
    required this.occurrence,
    required this.today,
    required this.fullMinor,
    required this.money,
    required this.onTap,
    this.remindBefore,
  });

  final Occurrence occurrence;
  final DateTime today;
  final int fullMinor;
  final String Function(int minor) money;
  final VoidCallback onTap;
  final RemindBefore? remindBefore;

  @override
  Widget build(BuildContext context) {
    final isLate = occurrence.dueOn.isBefore(today);
    final left = occurrence.remainingMinor;
    final remindOn = remindBefore == null
        ? null
        : occurrence.dueOn.subtract(Duration(days: remindBefore!.days));
    return FigureCard(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      occurrence.isIncome ? 'EXPECTED NEXT' : 'NEXT PAYMENT',
                      semanticsLabel: occurrence.isIncome
                          ? 'Expected next'
                          : 'Next payment',
                      style: TungaText.overline,
                    ),
                    const SizedBox(height: TungaSpacing.fine),
                    Text(
                      dayLabel(occurrence.dueOn, today: today),
                      style: TungaText.sectionTitle.copyWith(fontSize: 22),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [
                        dueIn(occurrence.dueOn, today),
                        if (left != fullMinor)
                          '${money(left)} ${occurrence.isIncome ? 'to come' : 'left'}',
                      ].join(' · '),
                      style: TungaText.bodySmall.copyWith(
                        color: isLate
                            ? TungaColors.warningText
                            : TungaColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: TungaColors.tertiaryText),
            ],
          ),
          if (remindOn != null && !remindOn.isBefore(today)) ...[
            const SizedBox(height: TungaSpacing.screen),
            Divider(color: TungaColors.border, height: 1),
            const SizedBox(height: TungaSpacing.screen),
            Row(
              children: [
                Icon(
                  Icons.notifications_none,
                  size: 20,
                  color: TungaColors.softText,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    remindOn == today
                        ? 'Reminder today'
                        : 'Reminder on ${dayLabel(remindOn, today: today)}',
                    style: TungaText.bodySmall,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// An occurrence still to pay, after the next one.
class _ComingRow extends StatelessWidget {
  const _ComingRow({
    required this.occurrence,
    required this.today,
    required this.money,
    required this.onTap,
  });

  final Occurrence occurrence;
  final DateTime today;
  final String Function(int minor) money;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isLate = occurrence.dueOn.isBefore(today);
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final day = dayLabel(occurrence.dueOn, today: today);
    final label = Text(
      isLate ? '${occurrence.isIncome ? 'Was expected' : 'Was due'} $day' : day,
      style: TungaText.body.copyWith(
        fontWeight: FontWeight.w400,
        color: isLate ? TungaColors.warningText : null,
      ),
    );
    final amount = Text(
      money(occurrence.remainingMinor),
      style: TungaText.figure,
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16),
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
            const SizedBox(width: TungaSpacing.base),
            Icon(Icons.chevron_right, color: TungaColors.tertiaryText),
          ],
        ),
      ),
    );
  }
}

/// A done occurrence: paid, skipped or cancelled.
class _HistoryRow extends StatelessWidget {
  const _HistoryRow({
    required this.occurrence,
    required this.isToConfirm,
    required this.today,
    required this.money,
    required this.onTap,
  });

  final Occurrence occurrence;

  /// Whether what settled it is still for the person to confirm.
  final bool isToConfirm;
  final DateTime today;
  final String Function(int minor) money;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isPaid = occurrence.status == OccurrenceStatus.paid;
    final stacked = MediaQuery.textScalerOf(context).scale(1) > 1.5;
    final amount = Text(
      money(isPaid ? occurrence.settledMinor : occurrence.expectedMinor),
      style: TungaText.figure.copyWith(
        color: isPaid ? null : TungaColors.secondaryText,
      ),
    );
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isPaid
                    ? TungaColors.primary.withValues(alpha: 0.12)
                    : TungaColors.raised,
              ),
              child: Icon(
                isPaid ? Icons.check : Icons.redo,
                size: 18,
                color: isPaid ? TungaColors.primary : TungaColors.softText,
              ),
            ),
            const SizedBox(width: TungaSpacing.screen),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    dayLabel(occurrence.dueOn, today: today),
                    style: TungaText.body.copyWith(fontWeight: FontWeight.w400),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    [
                      switch (occurrence.status) {
                        OccurrenceStatus.skipped => 'Skipped',
                        OccurrenceStatus.cancelled => 'Cancelled',
                        _ when occurrence.isIncome => 'Received',
                        _ => 'Paid',
                      },
                      if (isPaid && isToConfirm) 'To confirm',
                    ].join(' · '),
                    style: TungaText.bodySmall.copyWith(
                      fontSize: 13,
                      color: isPaid ? TungaColors.primary : null,
                      fontWeight: isPaid ? FontWeight.w500 : null,
                    ),
                  ),
                  if (stacked) amount,
                ],
              ),
            ),
            if (!stacked) amount,
            const SizedBox(width: TungaSpacing.base),
            Icon(Icons.chevron_right, color: TungaColors.tertiaryText),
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
          TungaSpacing.gutter,
          0,
          TungaSpacing.gutter,
          TungaSpacing.screen,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(plan.title, style: TungaText.sectionTitle),
            const SizedBox(height: TungaSpacing.fine),
            Text(
              occurrenceLabel(occurrence, today),
              style: TungaText.bodySmall,
            ),
            const SizedBox(height: TungaSpacing.base),
            Text(
              formatMoney(
                open ? occurrence.remainingMinor : occurrence.expectedMinor,
                occurrence.currency,
              ),
              style: TungaText.amount,
            ),
            for (final settlement in settlements)
              _SettledBy(
                ledger: ledger,
                settlement: settlement,
                now: now,
                onUnlink: () => run(
                  () => unlinkPlanned(
                    ledger,
                    planId: plan.id,
                    dueOn: occurrence.dueOn,
                    transactionId: settlement.transactionId,
                  ),
                ),
              ),
            const SizedBox(height: TungaSpacing.base),
            if (canPay && !plan.isIncome)
              _Action(Icons.send_outlined, 'Pay now', () => _pay(context)),
            if (open) ...[
              _Action(
                Icons.edit_note_outlined,
                plan.isIncome ? 'Record income' : 'Record payment',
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
      leading: Icon(icon, color: TungaColors.primary),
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
    final isAutomatic =
        ledger.plans.autoLinkOf(
          settlement.planId,
          settlement.dueOn,
          settlement.transactionId,
        ) !=
        null;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${itemListTitle(item)} · '
                '${formatMoney(settlement.amountMinor, settlement.currency)} · '
                '${formatActivityWhen(item.occurredAt, now())}',
                style: TungaText.bodySmall,
              ),
              if (isAutomatic || item.needsReview)
                Text(
                  [
                    if (isAutomatic) 'Linked automatically',
                    if (item.needsReview) 'To confirm',
                  ].join(' · '),
                  style: TungaText.caption,
                ),
            ],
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
      adoptPlanCategory(ledger, plan, candidate.transactionId);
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
    adoptPlanCategory(ledger, plan, candidate.transactionId);
    ledger.repayLoanOfPlan(plan.id, candidate.transactionId);
    navigator.pop();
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
                  padding: const EdgeInsets.all(TungaSpacing.screen),
                  child: Text(
                    '${plan.isIncome ? 'Nothing received' : 'No payments'} '
                    'near ${dayLabel(occurrence.dueOn)}.',
                    style: TungaText.bodySmall,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            : ListView(
                padding: const EdgeInsets.symmetric(
                  horizontal: TungaSpacing.gutter - 12,
                  vertical: TungaSpacing.base,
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
                          leading: itemLeading(item),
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
          isIncome: plan.isIncome,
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

/// Whether there's an account tunga can start payments from, in [currency].
bool canPayFrom(Ledger ledger, String currency) => ledger.accounts().any(
  (account) => account.fundingProvider != null && account.currency == currency,
);
