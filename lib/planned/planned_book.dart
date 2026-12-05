import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'due_dates.dart';
import 'planned_types.dart';

/// Planned payments: commitments, when they fall due, and the transactions
/// that settled them.
///
/// Nothing here posts to the ledger or changes a balance. An occurrence is
/// settled only by linking a transaction that was posted on its own, and one
/// transaction's amount can't be counted twice.
class PlannedBook {
  PlannedBook(this._db, {DateTime Function()? now, String Function()? newId})
    : _now = now ?? DateTime.now,
      _newId = newId ?? const Uuid().v7;

  final Database _db;
  final DateTime Function() _now;
  final String Function() _newId;

  DateTime get today => rwandaToday(_now());

  // ------------------------------------------------------------------ Plans

  /// Saves a new plan. Throws [PlannedException] if it isn't valid.
  String add({
    required String title,
    required int amountMinor,
    required DateTime firstDueOn,
    String currency = 'RWF',
    Repeat repeat = Repeat.once,
    DateTime? endsOn,
    String? beneficiaryId,
    String? categoryId,
    String? sourceAccountId,
    String? note,
    PlanKind? kind,
    String? loanId,
    PlanDirection direction = PlanDirection.payment,
    PlannedType? type,
    String? brandId,
    bool amountIsEstimate = false,
    int every = 1,
  }) {
    final cleanTitle = _requireTitle(title);
    final first = dayOf(firstDueOn);
    _requireSchedule(amountMinor, first, endsOn, every);
    // Only payments are bills or subscriptions; a loan's installments aren't.
    final isTyped =
        direction == PlanDirection.payment &&
        (kind ?? _kindFor(repeat)) != PlanKind.loanInstallment;
    return _inTransaction(() {
      final id = _newId();
      final at = _timestamp();
      _db.execute(
        'INSERT INTO planned_payments (id, kind, title, currency, '
        'beneficiary_id, category_id, source_account_id, status, note, '
        'created_at, updated_at, loan_id, direction, payment_type, brand_id, '
        'amount_is_estimate) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          id,
          (kind ?? _kindFor(repeat)).wire,
          cleanTitle,
          currency,
          beneficiaryId,
          categoryId,
          sourceAccountId,
          PlanStatus.active.wire,
          _clean(note),
          at,
          at,
          loanId,
          direction.wire,
          isTyped ? (type ?? PlannedType.bill).wire : null,
          brandId,
          amountIsEstimate ? 1 : 0,
        ],
      );
      _insertSchedule(id, first, repeat, amountMinor, endsOn, at, every);
      return id;
    });
  }

  /// Changes what a plan is and who it's for, everywhere it shows. Leaving
  /// out [brandId] keeps its brand; null removes it. Its
  /// schedule changes only through [changeSchedule].
  void update({
    required String id,
    required String title,
    String? beneficiaryId,
    String? categoryId,
    String? sourceAccountId,
    String? note,
    PlannedType? type,
    Object? brandId = _unchanged,
    bool? amountIsEstimate,
  }) {
    final cleanTitle = _requireTitle(title);
    _inTransaction(() {
      final current = plan(id);
      // Income and loan installments stay untyped.
      final newType = current.type == null ? null : (type ?? current.type);
      _db.execute(
        'UPDATE planned_payments SET title = ?, beneficiary_id = ?, '
        'category_id = ?, source_account_id = ?, note = ?, payment_type = ?, '
        'brand_id = ?, amount_is_estimate = ?, updated_at = ? '
        'WHERE id = ?',
        [
          cleanTitle,
          beneficiaryId,
          categoryId,
          sourceAccountId,
          _clean(note),
          newType?.wire,
          brandId == _unchanged ? current.brandId : brandId as String?,
          (amountIsEstimate ?? current.amountIsEstimate) ? 1 : 0,
          _timestamp(),
          id,
        ],
      );
    });
  }

  /// A new schedule from [from] on. Occurrences before it keep the old one,
  /// and any something happened to keep their own amounts.
  void changeSchedule({
    required String id,
    required DateTime from,
    required Repeat repeat,
    required int amountMinor,
    DateTime? endsOn,
    int every = 1,
  }) {
    final first = dayOf(from);
    _requireSchedule(amountMinor, first, endsOn, every);
    _inTransaction(() {
      final current = plan(id);
      final at = _timestamp();
      _db.execute(
        'DELETE FROM planned_schedules WHERE plan_id = ? AND starts_on >= ?',
        [id, dayKey(first)],
      );
      _insertSchedule(id, first, repeat, amountMinor, endsOn, at, every);
      final kind = current.kind == PlanKind.loanInstallment
          ? current.kind
          : _kindFor(repeat);
      _db.execute(
        'UPDATE planned_payments SET kind = ?, updated_at = ? WHERE id = ?',
        [kind.wire, at, id],
      );
    });
  }

  /// Stops occurrences falling due from [from] (today by default) until it's
  /// resumed.
  void pause(String id, {DateTime? from}) => _inTransaction(() {
    final current = plan(id);
    if (current.status != PlanStatus.active) return;
    _db.execute(
      'INSERT OR REPLACE INTO planned_pauses (plan_id, from_on, to_on) '
      'VALUES (?, ?, NULL)',
      [id, dayKey(dayOf(from ?? today))],
    );
    _setStatus(id, PlanStatus.paused);
  });

  /// Occurrences fall due again from today; those while it was paused don't.
  void resume(String id) => _inTransaction(() {
    plan(id);
    _closePauses(id);
    _setStatus(id, PlanStatus.active);
  });

  void archive(String id) => _inTransaction(() {
    plan(id);
    _setStatus(id, PlanStatus.archived);
  });

  void restore(String id) => _inTransaction(() {
    plan(id);
    _closePauses(id);
    _setStatus(id, PlanStatus.active);
  });

  PlannedPayment plan(String id) {
    final rows = _db.select('SELECT * FROM planned_payments WHERE id = ?', [
      id,
    ]);
    if (rows.isEmpty) {
      throw const PlannedException(
        PlannedErrorCode.notFound,
        'This planned payment no longer exists.',
      );
    }
    return _planFrom(rows.first);
  }

  /// Plans by title.
  List<PlannedPayment> plans({bool includeArchived = false}) => [
    for (final row in _db.select(
      'SELECT * FROM planned_payments '
      '${includeArchived ? '' : "WHERE status != 'ARCHIVED' "}'
      'ORDER BY title COLLATE NOCASE, id',
    ))
      _planFrom(row),
  ];

  /// Sets when the phone reminds about [id]'s due dates, or turns it off
  /// with null.
  void setReminder(
    String id,
    RemindBefore? before, {
    bool showAmount = false,
  }) => _inTransaction(() {
    plan(id);
    _db.execute(
      'UPDATE planned_payments SET remind_days = ?, remind_amount = ?, '
      'updated_at = ? WHERE id = ?',
      [before?.days, before != null && showAmount ? 1 : 0, _timestamp(), id],
    );
  });

  // ------------------------------------------------------------ Occurrences

  /// The occurrences due from [from] to [to], both included, by due date. An
  /// archived plan shows only occurrences something happened to.
  List<Occurrence> occurrences({
    required DateTime from,
    required DateTime to,
    String? planId,
    bool includeArchived = false,
  }) {
    final start = dayOf(from);
    final end = dayOf(to);
    final plans = planId == null
        ? this.plans(includeArchived: includeArchived)
        : [plan(planId)];
    return [for (final plan in plans) ..._occurrencesOf(plan, start, end)]
      ..sort((x, y) {
        final byDate = x.dueOn.compareTo(y.dueOn);
        return byDate != 0 ? byDate : x.planId.compareTo(y.planId);
      });
  }

  /// Every occurrence still waiting for money that's due by [day]: overdue,
  /// due, partly paid, and upcoming up to that day.
  List<Occurrence> openUpTo(DateTime day) {
    final end = dayOf(day);
    return [
      for (final plan in plans())
        for (final occurrence in _occurrencesOf(
          plan,
          plan.schedules.first.startsOn,
          end,
        ))
          if (occurrence.status.isOpen) occurrence,
    ]..sort((x, y) => x.dueOn.compareTo(y.dueOn));
  }

  /// The occurrence of [planId] due on [dueOn]. Throws if it isn't one.
  Occurrence occurrence(String planId, DateTime dueOn) {
    final day = dayOf(dueOn);
    final found = _occurrencesOf(plan(planId), day, day);
    if (found.isEmpty) {
      throw const PlannedException(
        PlannedErrorCode.notFound,
        'This plan isn\'t due on that day.',
      );
    }
    return found.single;
  }

  List<Settlement> settlementsOf(String planId, DateTime dueOn) => [
    for (final row in _db.select(
      'SELECT * FROM planned_settlements WHERE plan_id = ? AND due_on = ? '
      'ORDER BY created_at, transaction_id',
      [planId, dayKey(dayOf(dueOn))],
    ))
      _settlementFrom(row),
  ];

  /// Settlements of occurrences due from [from] to [to], both included, with
  /// when each transaction happened and whether it was reversed since.
  List<DatedSettlement> settlementsBetween(DateTime from, DateTime to) => [
    for (final row in _db.select(
      '''
      SELECT s.*, t.occurred_at,
             EXISTS (SELECT 1 FROM transactions r
                     WHERE r.reverses_transaction_id = t.id) AS reversed
      FROM planned_settlements s
      JOIN transactions t ON t.id = s.transaction_id
      WHERE s.due_on BETWEEN ? AND ?
      ORDER BY s.due_on, s.plan_id, t.occurred_at, s.transaction_id
      ''',
      [dayKey(dayOf(from)), dayKey(dayOf(to))],
    ))
      DatedSettlement(
        planId: row['plan_id'] as String,
        dueOn: parseDay(row['due_on'] as String),
        transactionId: row['transaction_id'] as String,
        amountMinor: row['amount_minor'] as int,
        currency: row['currency'] as String,
        occurredAt: DateTime.parse(row['occurred_at'] as String),
        isReversed: row['reversed'] == 1,
      ),
  ];

  /// The occurrences [transactionId] was counted towards.
  List<Settlement> settlementsBy(String transactionId) => [
    for (final row in _db.select(
      'SELECT * FROM planned_settlements WHERE transaction_id = ? '
      'ORDER BY due_on, plan_id',
      [transactionId],
    ))
      _settlementFrom(row),
  ];

  // ------------------------------------------------------------- Settling

  /// Counts [amountMinor] of [transactionId] towards an occurrence. With
  /// [amountWasDifferent], the occurrence is done whatever the amount;
  /// otherwise it can't take more than what's left. A transaction can't be
  /// counted for more than it moved, across all occurrences.
  void settle({
    required String planId,
    required DateTime dueOn,
    required String transactionId,
    required int amountMinor,
    bool amountWasDifferent = false,
  }) {
    if (amountMinor <= 0) {
      throw const PlannedException(
        PlannedErrorCode.invalidAmount,
        'Enter an amount above zero.',
      );
    }
    final day = dayOf(dueOn);
    _inTransaction(() {
      final current = occurrence(planId, day);
      if (!current.status.isOpen) {
        throw const PlannedException(
          PlannedErrorCode.notOpen,
          'This one is already done.',
        );
      }
      final already = _allocated(planId, day, transactionId);
      final moved = _transactionTotal(transactionId, current.currency);
      final elsewhere =
          _db.select(
                'SELECT COALESCE(SUM(amount_minor), 0) AS total '
                'FROM planned_settlements WHERE transaction_id = ? '
                'AND NOT (plan_id = ? AND due_on = ?)',
                [transactionId, planId, dayKey(day)],
              ).first['total']
              as int;
      final inAnother = _db.select(
        'SELECT 1 FROM planned_settlements '
        'WHERE transaction_id = ? AND currency <> ?',
        [transactionId, current.currency],
      ).isNotEmpty;
      if (inAnother || elsewhere + already + amountMinor > moved) {
        throw const PlannedException(
          PlannedErrorCode.overAllocated,
          'That\'s more than this transaction moved.',
        );
      }
      if (!amountWasDifferent && amountMinor > current.remainingMinor) {
        throw const PlannedException(
          PlannedErrorCode.overAllocated,
          'That\'s more than what\'s left. Mark the amount as different '
          'instead.',
        );
      }
      _keep(current);
      final at = _timestamp();
      _db.execute(
        'INSERT INTO planned_settlements (plan_id, due_on, transaction_id, '
        'amount_minor, currency, created_at) VALUES (?, ?, ?, ?, ?, ?) '
        'ON CONFLICT (plan_id, due_on, transaction_id) DO UPDATE SET '
        'amount_minor = amount_minor + excluded.amount_minor',
        [planId, dayKey(day), transactionId, amountMinor, current.currency, at],
      );
      if (amountWasDifferent) {
        _setChoice(planId, day, OccurrenceChoice.settledDifferent);
      }
    });
  }

  /// Counts all of [amountMinor] towards an occurrence: what's left at most as
  /// part of it, or more as "amount was different".
  void settleWith({
    required String planId,
    required DateTime dueOn,
    required String transactionId,
    required int amountMinor,
  }) => settle(
    planId: planId,
    dueOn: dueOn,
    transactionId: transactionId,
    amountMinor: amountMinor,
    amountWasDifferent: amountMinor > occurrence(planId, dueOn).remainingMinor,
  );

  /// Each plan's next occurrence still waiting for money, due today or later,
  /// by due date.
  List<Occurrence> upcoming({int days = 400}) {
    final today = this.today;
    final until = today.add(Duration(days: days));
    return [
      for (final plan in plans())
        if (plan.status == PlanStatus.active)
          ?_occurrencesOf(
            plan,
            today,
            until,
          ).where((occurrence) => occurrence.status.isOpen).firstOrNull,
    ]..sort((x, y) => x.dueOn.compareTo(y.dueOn));
  }

  /// Payments still waiting for money that are due by [day], leaving out
  /// income: what has to go out.
  List<Occurrence> paymentsOpenUpTo(DateTime day) => [
    for (final occurrence in openUpTo(day))
      if (!occurrence.isIncome) occurrence,
  ];

  /// Occurrences still waiting for money that were due before today.
  List<Occurrence> overdue() =>
      openUpTo(today.subtract(const Duration(days: 1)));

  /// Occurrences paid, skipped or cancelled in the last [days], newest first.
  List<Occurrence> done({int days = 365}) =>
      occurrences(
          from: today.subtract(Duration(days: days)),
          to: today.add(const Duration(days: 400)),
          includeArchived: true,
        ).where((occurrence) => !occurrence.status.isOpen).toList()
        ..sort((x, y) => y.dueOn.compareTo(x.dueOn));

  /// Posted transactions that could have paid an occurrence, most likely
  /// first: in its currency, or paid in it, within six weeks of its due date,
  /// not reversed, with some of their amount not yet counted anywhere, and none
  /// of it counted in another currency. Paid to the plan's
  /// beneficiary, or for exactly what's left, ranks higher.
  List<LinkCandidate> linkCandidates(String planId, DateTime dueOn) {
    final plan = this.plan(planId);
    final current = occurrence(planId, dueOn);
    final day = dayOf(dueOn);
    final rows = _db.select(
      '''
      SELECT t.id, t.occurred_at, t.beneficiary_id,
             COALESCE(NULLIF((SELECT SUM(e.amount_minor) FROM ledger_entries e
              WHERE e.transaction_id = t.id AND e.currency = ?
                AND e.amount_minor > 0), 0), (SELECT c.original_amount_minor FROM transaction_conversions c
                WHERE c.transaction_id = t.id AND c.original_currency = ?), 0) AS moved,
             (SELECT COALESCE(SUM(s.amount_minor), 0) FROM planned_settlements s
              WHERE s.transaction_id = t.id) AS counted,
             EXISTS (SELECT 1 FROM planned_settlements s
              WHERE s.transaction_id = t.id AND s.currency <> ?) AS elsewhere,
             (SELECT COUNT(*) FROM planned_settlements s
              WHERE s.transaction_id = t.id AND s.plan_id = ?
                AND s.due_on = ?) AS here
      FROM transactions t
      WHERE t.type IN ${_typesFor(plan)}
        AND t.reverses_transaction_id IS NULL
        AND NOT EXISTS (SELECT 1 FROM transactions r
                        WHERE r.reverses_transaction_id = t.id)
        AND t.occurred_at BETWEEN ? AND ?
      ''',
      [
        plan.currency,
        plan.currency,
        plan.currency,
        planId,
        dayKey(day),
        day.subtract(const Duration(days: 42)).toIso8601String(),
        day.add(const Duration(days: 43)).toIso8601String(),
      ],
    );
    final candidates = [
      for (final row in rows)
        if ((row['moved'] as int) > (row['counted'] as int) &&
            row['here'] == 0 &&
            row['elsewhere'] == 0)
          LinkCandidate(
            transactionId: row['id'] as String,
            availableMinor: (row['moved'] as int) - (row['counted'] as int),
            occurredAt: DateTime.parse(row['occurred_at'] as String),
            isSamePerson:
                plan.beneficiaryId != null &&
                row['beneficiary_id'] == plan.beneficiaryId,
          ),
    ];
    int score(LinkCandidate candidate) =>
        (candidate.isSamePerson ? 2 : 0) +
        (candidate.availableMinor == current.remainingMinor ? 2 : 0);
    return candidates..sort((x, y) {
      final byScore = score(y).compareTo(score(x));
      if (byScore != 0) return byScore;
      return x.occurredAt
          .difference(day)
          .abs()
          .compareTo(y.occurredAt.difference(day).abs());
    });
  }

  /// Transactions recorded from texts that look like they paid an open
  /// occurrence, for the person to confirm. Nothing is linked by itself.
  ///
  /// A transaction fits when it's to the plan's beneficiary within ten days of
  /// the due date, or for exactly what's left within three days. It isn't
  /// counted towards anything yet, and the person hasn't turned it down for
  /// that occurrence. Each transaction, and each occurrence, is suggested at
  /// most once: the closest fit wins.
  List<PlanSuggestion> suggestions({int days = 45}) {
    final today = this.today;
    final open = [
      for (final occurrence in openUpTo(today.add(const Duration(days: 7))))
        if (!occurrence.dueOn.isBefore(today.subtract(Duration(days: days))))
          occurrence,
    ];
    if (open.isEmpty) return const [];
    final plans = {for (final plan in this.plans()) plan.id: plan};
    final dismissed = {
      for (final row in _db.select(
        'SELECT transaction_id, plan_id, due_on '
        'FROM planned_suggestions_dismissed',
      ))
        '${row['transaction_id']}|${row['plan_id']}|${row['due_on']}',
    };
    final pairs = <(int, PlanSuggestion)>[];
    for (final occurrence in open) {
      final plan = plans[occurrence.planId];
      if (plan == null) continue;
      final rows = _db.select(
        '''
        SELECT t.id, t.occurred_at, t.beneficiary_id,
               COALESCE(NULLIF((SELECT SUM(e.amount_minor) FROM ledger_entries e
                WHERE e.transaction_id = t.id AND e.currency = ?
                  AND e.amount_minor > 0 AND e.line = 'PRINCIPAL'), 0),
                (SELECT c.original_amount_minor FROM transaction_conversions c
                WHERE c.transaction_id = t.id AND c.original_currency = ?), 0) AS amount
        FROM transactions t
        WHERE t.origin = 'IMPORTED'
          AND t.type IN ${_typesFor(plan)}
          AND t.reverses_transaction_id IS NULL
          AND NOT EXISTS (SELECT 1 FROM transactions r
                          WHERE r.reverses_transaction_id = t.id)
          AND NOT EXISTS (SELECT 1 FROM planned_settlements s
                          WHERE s.transaction_id = t.id)
          AND t.occurred_at BETWEEN ? AND ?
        ''',
        [
          plan.currency,
          plan.currency,
          occurrence.dueOn.subtract(const Duration(days: 10)).toIso8601String(),
          occurrence.dueOn.add(const Duration(days: 11)).toIso8601String(),
        ],
      );
      for (final row in rows) {
        final id = row['id'] as String;
        if (dismissed.contains('$id|${plan.id}|${dayKey(occurrence.dueOn)}')) {
          continue;
        }
        final amount = row['amount'] as int;
        final beneficiary = row['beneficiary_id'] as String?;
        final days = dayOf(
          DateTime.parse(row['occurred_at'] as String)
              .toUtc()
              .add(const Duration(hours: 2)),
        ).difference(occurrence.dueOn).inDays.abs();
        // A repayment already counted towards the plan's loan is its own.
        final sameLoan =
            plan.loanId != null &&
            _db.select(
              'SELECT 1 FROM loan_repayments WHERE transaction_id = ? '
              'AND loan_id = ?',
              [id, plan.loanId],
            ).isNotEmpty;
        final samePerson =
            sameLoan ||
            (plan.beneficiaryId != null && beneficiary == plan.beneficiaryId);
        final someoneElse =
            plan.beneficiaryId != null &&
            beneficiary != null &&
            beneficiary != plan.beneficiaryId;
        final exact = amount == occurrence.remainingMinor;
        if (someoneElse || amount <= 0) continue;
        if (!(samePerson && days <= 10) && !(exact && days <= 3)) continue;
        pairs.add((
          (samePerson ? 0 : 20) + (exact ? 0 : 10) + days,
          PlanSuggestion(
            transactionId: id,
            planId: plan.id,
            dueOn: occurrence.dueOn,
            amountMinor: amount,
          ),
        ));
      }
    }
    pairs.sort((x, y) => x.$1.compareTo(y.$1));
    final usedTransactions = <String>{};
    final usedOccurrences = <String>{};
    return [
      for (final (_, suggestion) in pairs)
        if (usedTransactions.add(suggestion.transactionId) &&
            usedOccurrences.add(
              '${suggestion.planId}|${dayKey(suggestion.dueOn)}',
            ))
          suggestion,
    ];
  }

  // ------------------------------------------------------- Automatic links

  static const String _autoLinkKey = 'planned_auto_link';

  /// Whether what's certain is linked by itself. On, unless turned off.
  bool get linksAutomatically =>
      _db.select('SELECT value FROM app_settings WHERE key = ?', [
        _autoLinkKey,
      ]).firstOrNull?['value'] !=
      'off';

  void setLinksAutomatically(bool on) => _db.execute(
    'INSERT INTO app_settings (key, value) VALUES (?, ?) '
    'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
    [_autoLinkKey, on ? 'on' : 'off'],
  );

  /// Transactions seen in texts that are certainly what was planned.
  ///
  /// One is, when it moved exactly what's expected through the plan's own
  /// account, in its currency or paid in it, within [within] days of the due
  /// date, and it's to the plan's beneficiary if it has one. A loan's
  /// installments with no account of their own take one whose text named the
  /// loan. It has to be the only transaction that fits that due date, typed in
  /// ones too, and that due date the only one it fits. Due dates from before
  /// the plan was made aren't touched, nor any partly settled, or turned down.
  List<PlanSuggestion> autoMatches({int days = 45, int within = 3}) {
    final today = this.today;
    final plans = {
      for (final plan in this.plans())
        if (plan.status == PlanStatus.active) plan.id: plan,
    };
    final dismissed = {
      for (final row in _db.select(
        'SELECT transaction_id, plan_id, due_on '
        'FROM planned_suggestions_dismissed',
      ))
        '${row['transaction_id']}|${row['plan_id']}|${row['due_on']}',
    };
    final found = <(PlanSuggestion, bool)>[];
    for (final occurrence in openUpTo(today.add(Duration(days: within)))) {
      final plan = plans[occurrence.planId];
      if (plan == null ||
          occurrence.settledMinor != 0 ||
          occurrence.expectedMinor <= 0 ||
          occurrence.dueOn.isBefore(today.subtract(Duration(days: days))) ||
          occurrence.dueOn.isBefore(_rwandaDay(plan.createdAt))) {
        continue;
      }
      final account = plan.sourceAccountId;
      if (account == null && plan.loanId == null) continue;
      for (final row in _db.select(
        '''
        SELECT t.id, t.occurred_at, t.beneficiary_id,
               (t.origin = 'IMPORTED'
                OR t.evidence IN ('CONFIRMED_BY_MESSAGE', 'PROVIDER_CONFIRMED')
                OR EXISTS (SELECT 1 FROM message_claims c
                           WHERE c.transaction_id = t.id)) AS seen_in_text,
               (SELECT r.loan_id FROM loan_repayments r
                WHERE r.transaction_id = t.id) AS loan_id
        FROM transactions t
        JOIN ledger_entries e ON e.transaction_id = t.id
        JOIN tracked_accounts a ON a.ledger_account_id = e.ledger_account_id
        WHERE t.type IN ${_typesFor(plan)}
          AND t.reverses_transaction_id IS NULL
          AND NOT EXISTS (SELECT 1 FROM transactions r
                          WHERE r.reverses_transaction_id = t.id)
          AND NOT EXISTS (SELECT 1 FROM planned_settlements s
                          WHERE s.transaction_id = t.id)
          AND t.occurred_at BETWEEN ? AND ?
          AND e.line = 'PRINCIPAL'
          AND (? IS NULL OR e.ledger_account_id = ?)
        GROUP BY t.id
        HAVING SUM(CASE WHEN e.currency = ? THEN e.amount_minor ELSE 0 END) = ?
          OR (SUM(e.amount_minor) < 0
              AND (SELECT -c.original_amount_minor FROM transaction_conversions c
                   WHERE c.transaction_id = t.id AND c.original_currency = ?) = ?)
        ''',
        [
          occurrence.dueOn
              .subtract(Duration(days: within + 1))
              .toIso8601String(),
          occurrence.dueOn.add(Duration(days: within + 2)).toIso8601String(),
          account,
          account,
          plan.currency,
          plan.isIncome ? occurrence.expectedMinor : -occurrence.expectedMinor,
          plan.currency,
          plan.isIncome ? occurrence.expectedMinor : -occurrence.expectedMinor,
        ],
      )) {
        final id = row['id'] as String;
        final loan = row['loan_id'] as String?;
        final apart = _rwandaDay(DateTime.parse(row['occurred_at'] as String))
            .difference(occurrence.dueOn)
            .inDays
            .abs();
        if (apart > within ||
            // Counted on a loan, it's that loan's, and no other plan's.
            (loan != null && loan != plan.loanId) ||
            // With no account to go by, only its text can say.
            (account == null && loan == null) ||
            (plan.beneficiaryId != null &&
                row['beneficiary_id'] != plan.beneficiaryId) ||
            dismissed.contains('$id|${plan.id}|${dayKey(occurrence.dueOn)}')) {
          continue;
        }
        found.add((
          PlanSuggestion(
            transactionId: id,
            planId: plan.id,
            dueOn: occurrence.dueOn,
            amountMinor: occurrence.expectedMinor,
          ),
          row['seen_in_text'] == 1,
        ));
      }
    }
    String due(PlanSuggestion match) =>
        '${match.planId}|${dayKey(match.dueOn)}';
    final byTransaction = <String, int>{};
    final byDue = <String, int>{};
    for (final (match, _) in found) {
      byTransaction[match.transactionId] =
          (byTransaction[match.transactionId] ?? 0) + 1;
      byDue[due(match)] = (byDue[due(match)] ?? 0) + 1;
    }
    return [
      for (final (match, seenInText) in found)
        if (seenInText &&
            byTransaction[match.transactionId] == 1 &&
            byDue[due(match)] == 1)
          match,
    ];
  }

  DateTime _rwandaDay(DateTime at) =>
      dayOf(at.toUtc().add(const Duration(hours: 2)));

  /// Says tunga made a settlement by itself.
  void noteAutoLink(AutoLink link) => _db.execute(
    'INSERT INTO planned_auto_links (plan_id, due_on, transaction_id, '
    'category_before, category_set, repays_loan, created_at) '
    'VALUES (?, ?, ?, ?, ?, ?, ?)',
    [
      link.planId,
      dayKey(dayOf(link.dueOn)),
      link.transactionId,
      link.categoryBefore,
      link.categorySet,
      link.repaysLoan ? 1 : 0,
      _timestamp(),
    ],
  );

  /// How [transactionId] was linked to the occurrence, if by itself.
  AutoLink? autoLinkOf(String planId, DateTime dueOn, String transactionId) {
    final row = _db.select(
      'SELECT * FROM planned_auto_links WHERE plan_id = ? AND due_on = ? '
      'AND transaction_id = ?',
      [planId, dayKey(dayOf(dueOn)), transactionId],
    ).firstOrNull;
    return row == null
        ? null
        : AutoLink(
            planId: planId,
            dueOn: dayOf(dueOn),
            transactionId: transactionId,
            categoryBefore: row['category_before'] as String?,
            categorySet: row['category_set'] as String?,
            repaysLoan: row['repays_loan'] == 1,
          );
  }

  /// [planId]'s due dates settled by something recorded from a text that the
  /// person hasn't said is theirs.
  Set<DateTime> settledToConfirm(String planId) => {
    for (final row in _db.select(
      '''
      SELECT DISTINCT s.due_on FROM planned_settlements s
      JOIN message_reviews m ON m.transaction_id = s.transaction_id
      WHERE s.plan_id = ?
        AND NOT EXISTS (SELECT 1 FROM transactions r
                        WHERE r.reverses_transaction_id = s.transaction_id)
      ''',
      [planId],
    ))
      parseDay(row['due_on'] as String),
  };

  /// The account a plan is paid from or received into, for a loan's
  /// installments, which have no form of their own.
  void setSourceAccount(String id, String? accountId) => _inTransaction(() {
    plan(id);
    _db.execute(
      'UPDATE planned_payments SET source_account_id = ?, updated_at = ? '
      'WHERE id = ?',
      [accountId, _timestamp(), id],
    );
  });

  /// Links a suggestion the person confirmed.
  void confirmSuggestion(PlanSuggestion suggestion) => settleWith(
    planId: suggestion.planId,
    dueOn: suggestion.dueOn,
    transactionId: suggestion.transactionId,
    amountMinor: suggestion.amountMinor,
  );

  /// The person said this transaction didn't pay that occurrence.
  void dismissSuggestion(PlanSuggestion suggestion) => _db.execute(
    'INSERT OR IGNORE INTO planned_suggestions_dismissed '
    '(transaction_id, plan_id, due_on) VALUES (?, ?, ?)',
    [suggestion.transactionId, suggestion.planId, dayKey(suggestion.dueOn)],
  );

  /// The open payment to show first: the oldest overdue, or else the next one
  /// due. Income isn't paid, so it's never this.
  Occurrence? next() =>
      overdue().where((o) => !o.isIncome).firstOrNull ??
      upcoming().where((o) => !o.isIncome).firstOrNull;

  /// Stops counting [transactionId] towards the occurrence, and remembers that,
  /// so it isn't suggested or linked there again.
  void unsettle({
    required String planId,
    required DateTime dueOn,
    required String transactionId,
  }) {
    final day = dayOf(dueOn);
    _inTransaction(() {
      _db.execute(
        'DELETE FROM planned_settlements WHERE plan_id = ? AND due_on = ? '
        'AND transaction_id = ?',
        [planId, dayKey(day), transactionId],
      );
      _db.execute(
        'DELETE FROM planned_auto_links WHERE plan_id = ? AND due_on = ? '
        'AND transaction_id = ?',
        [planId, dayKey(day), transactionId],
      );
      _db.execute(
        'INSERT OR IGNORE INTO planned_suggestions_dismissed '
        '(transaction_id, plan_id, due_on) VALUES (?, ?, ?)',
        [transactionId, planId, dayKey(day)],
      );
      if (settlementsOf(planId, day).isEmpty) {
        _db.execute(
          "UPDATE planned_occurrences SET state = NULL, updated_at = ? "
          "WHERE plan_id = ? AND due_on = ? AND state = 'SETTLED_DIFFERENT'",
          [_timestamp(), planId, dayKey(day)],
        );
      }
    });
  }

  /// Not paid this time, by choice.
  void skip(String planId, DateTime dueOn) =>
      _choose(planId, dueOn, OccurrenceChoice.skipped);

  /// Won't be paid at all.
  void cancel(String planId, DateTime dueOn) =>
      _choose(planId, dueOn, OccurrenceChoice.cancelled);

  /// Undoes skipping, cancelling or "amount was different".
  void reopen(String planId, DateTime dueOn) {
    final day = dayOf(dueOn);
    _inTransaction(() {
      occurrence(planId, day);
      _db.execute(
        'UPDATE planned_occurrences SET state = NULL, updated_at = ? '
        'WHERE plan_id = ? AND due_on = ?',
        [_timestamp(), planId, dayKey(day)],
      );
    });
  }

  /// This occurrence is for [amountMinor] instead of the plan's amount.
  void setAmount(String planId, DateTime dueOn, int amountMinor) {
    if (amountMinor <= 0) {
      throw const PlannedException(
        PlannedErrorCode.invalidAmount,
        'Enter an amount above zero.',
      );
    }
    final day = dayOf(dueOn);
    _inTransaction(() {
      _keep(occurrence(planId, day));
      _db.execute(
        'UPDATE planned_occurrences SET amount_minor = ?, updated_at = ? '
        'WHERE plan_id = ? AND due_on = ?',
        [amountMinor, _timestamp(), planId, dayKey(day)],
      );
    });
  }

  // -------------------------------------------------------------- Helpers

  void _choose(String planId, DateTime dueOn, OccurrenceChoice choice) {
    final day = dayOf(dueOn);
    _inTransaction(() {
      final current = occurrence(planId, day);
      if (!current.status.isOpen || current.settledMinor > 0) {
        throw const PlannedException(
          PlannedErrorCode.notOpen,
          'Only one with nothing paid yet can be skipped or cancelled.',
        );
      }
      _keep(current);
      _setChoice(planId, day, choice);
    });
  }

  void _setChoice(String planId, DateTime day, OccurrenceChoice choice) =>
      _db.execute(
        'UPDATE planned_occurrences SET state = ?, updated_at = ? '
        'WHERE plan_id = ? AND due_on = ?',
        [choice.wire, _timestamp(), planId, dayKey(day)],
      );

  /// Stores an occurrence, with the amount it's for now, so later schedule
  /// changes leave it as it is.
  void _keep(Occurrence occurrence) => _db.execute(
    'INSERT OR IGNORE INTO planned_occurrences (plan_id, due_on, '
    'amount_minor, state, updated_at) VALUES (?, ?, ?, NULL, ?)',
    [
      occurrence.planId,
      dayKey(occurrence.dueOn),
      occurrence.expectedMinor,
      _timestamp(),
    ],
  );

  int _allocated(String planId, DateTime day, String transactionId) =>
      _db.select(
            'SELECT amount_minor FROM planned_settlements WHERE plan_id = ? '
            'AND due_on = ? AND transaction_id = ?',
            [planId, dayKey(day), transactionId],
          ).firstOrNull?['amount_minor']
          as int? ??
      0;

  /// How much [transactionId] moved in [currency]: in its entries, or as the
  /// amount it was paid in, when it was paid in [currency] from an account in
  /// another. Throws if it can't settle
  /// anything: it doesn't exist, it's a correction, or it's been reversed.
  int _transactionTotal(String transactionId, String currency) {
    final rows = _db.select(
      '''
      SELECT t.type, t.reverses_transaction_id,
             EXISTS (SELECT 1 FROM transactions r
                     WHERE r.reverses_transaction_id = t.id) AS reversed,
             COALESCE(NULLIF((SELECT SUM(e.amount_minor) FROM ledger_entries e
              WHERE e.transaction_id = t.id AND e.currency = ?
                AND e.amount_minor > 0), 0), (SELECT c.original_amount_minor FROM transaction_conversions c
                WHERE c.transaction_id = t.id AND c.original_currency = ?), 0) AS moved
      FROM transactions t WHERE t.id = ?
      ''',
      [currency, currency, transactionId],
    );
    final row = rows.firstOrNull;
    if (row == null ||
        row['reverses_transaction_id'] != null ||
        row['reversed'] == 1 ||
        const {
          'OPENING_BALANCE',
          'ADJUSTMENT',
          'REVERSAL',
        }.contains(row['type']) ||
        (row['moved'] as int) == 0) {
      throw const PlannedException(
        PlannedErrorCode.invalidTransaction,
        'This transaction can\'t settle a planned payment.',
      );
    }
    return row['moved'] as int;
  }

  List<Occurrence> _occurrencesOf(
    PlannedPayment plan,
    DateTime from,
    DateTime to,
  ) {
    if (to.isBefore(from)) return const [];
    final key = (from: dayKey(from), to: dayKey(to));
    final stored = {
      for (final row in _db.select(
        'SELECT * FROM planned_occurrences WHERE plan_id = ? '
        'AND due_on BETWEEN ? AND ?',
        [plan.id, key.from, key.to],
      ))
        row['due_on'] as String: row,
    };
    final settled = <String, int>{
      for (final row in _db.select(
        '''
        SELECT s.due_on, SUM(s.amount_minor) AS total
        FROM planned_settlements s
        JOIN transactions t ON t.id = s.transaction_id
        WHERE s.plan_id = ? AND s.due_on BETWEEN ? AND ?
          AND NOT EXISTS (SELECT 1 FROM transactions r
                          WHERE r.reverses_transaction_id = t.id)
        GROUP BY s.due_on
        ''',
        [plan.id, key.from, key.to],
      ))
        row['due_on'] as String: row['total'] as int,
    };
    final expected = <String, int>{};
    if (plan.status != PlanStatus.archived) {
      final pauses = _pauses(plan.id);
      final schedules = plan.schedules;
      for (var i = 0; i < schedules.length; i++) {
        final schedule = schedules[i];
        final next = i + 1 < schedules.length
            ? schedules[i + 1].startsOn.subtract(const Duration(days: 1))
            : null;
        final until = next != null && next.isBefore(to) ? next : to;
        for (final due in dueDatesBetween(
          first: schedule.startsOn,
          repeat: schedule.repeat,
          from: from,
          to: until,
          endsOn: schedule.endsOn,
          every: schedule.every,
        )) {
          if (pauses.any((pause) => pause.covers(due))) continue;
          expected[dayKey(due)] = schedule.amountMinor;
        }
      }
    }
    final today = this.today;
    // A loan with nothing left has no installment still to pay; those it
    // paid stay in its history.
    final isRepaid = _loanRepaid(plan);
    return [
      for (final day in {...expected.keys, ...stored.keys})
        if (_occurrence(
              plan,
              parseDay(day),
              stored[day]?['amount_minor'] as int? ?? expected[day]!,
              settled[day] ?? 0,
              OccurrenceChoice.fromWire(stored[day]?['state'] as String?),
              today,
            )
            case final occurrence when !(isRepaid && occurrence.status.isOpen))
          occurrence,
    ]..sort((x, y) => x.dueOn.compareTo(y.dueOn));
  }

  /// Whether [plan] is a loan's installments and the loan has nothing left
  /// to repay.
  bool _loanRepaid(PlannedPayment plan) {
    final loanId = plan.loanId;
    if (loanId == null) return false;
    final row = _db
        .select(
          '''
      SELECT CASE WHEN l.direction = 'LENT' THEN 1 ELSE -1 END
               * COALESCE(SUM(e.amount_minor), 0) AS owed
      FROM loans l
      LEFT JOIN ledger_entries e ON e.ledger_account_id = l.ledger_account_id
      WHERE l.id = ?
      GROUP BY l.id
      ''',
          [loanId],
        )
        .firstOrNull;
    // A borrowed loan's account holds what's owed as a negative balance, a
    // lent loan's as a positive one.
    return row != null && (row['owed'] as int) <= 0;
  }

  Occurrence _occurrence(
    PlannedPayment plan,
    DateTime dueOn,
    int expectedMinor,
    int settledMinor,
    OccurrenceChoice? choice,
    DateTime today,
  ) {
    final status = switch (choice) {
      OccurrenceChoice.skipped => OccurrenceStatus.skipped,
      OccurrenceChoice.cancelled => OccurrenceStatus.cancelled,
      OccurrenceChoice.settledDifferent => OccurrenceStatus.paid,
      null when settledMinor >= expectedMinor => OccurrenceStatus.paid,
      null when settledMinor > 0 => OccurrenceStatus.partlyPaid,
      null when dueOn.isAfter(today) => OccurrenceStatus.upcoming,
      null when dueOn == today => OccurrenceStatus.due,
      null => OccurrenceStatus.overdue,
    };
    return Occurrence(
      planId: plan.id,
      dueOn: dueOn,
      expectedMinor: expectedMinor,
      settledMinor: settledMinor,
      currency: plan.currency,
      status: status,
      choice: choice,
      isIncome: plan.isIncome,
    );
  }

  /// The kinds of transaction that can settle [plan]: money out for a
  /// payment, money in for income.
  String _typesFor(PlannedPayment plan) =>
      plan.isIncome ? "('INCOME')" : "('PAYMENT', 'EXPENSE')";

  List<_Pause> _pauses(String planId) => [
    for (final row in _db.select(
      'SELECT from_on, to_on FROM planned_pauses WHERE plan_id = ?',
      [planId],
    ))
      _Pause(parseDay(row['from_on'] as String), switch (row['to_on']) {
        final String to => parseDay(to),
        _ => null,
      }),
  ];

  void _closePauses(String planId) => _db.execute(
    'UPDATE planned_pauses SET to_on = ? WHERE plan_id = ? AND to_on IS NULL',
    [dayKey(today), planId],
  );

  void _setStatus(String id, PlanStatus status) => _db.execute(
    'UPDATE planned_payments SET status = ?, updated_at = ? WHERE id = ?',
    [status.wire, _timestamp(), id],
  );

  void _insertSchedule(
    String planId,
    DateTime first,
    Repeat repeat,
    int amountMinor,
    DateTime? endsOn,
    String at, [
    int every = 1,
  ]) => _db.execute(
    'INSERT INTO planned_schedules (plan_id, starts_on, repeat, amount_minor, '
    'ends_on, created_at, every) VALUES (?, ?, ?, ?, ?, ?, ?)',
    [
      planId,
      dayKey(first),
      repeat.wire,
      amountMinor,
      endsOn == null ? null : dayKey(dayOf(endsOn)),
      at,
      repeat == Repeat.once ? 1 : every,
    ],
  );

  PlannedPayment _planFrom(Row row) {
    final id = row['id'] as String;
    return PlannedPayment(
      id: id,
      kind: PlanKind.fromWire(row['kind'] as String),
      title: row['title'] as String,
      currency: row['currency'] as String,
      status: PlanStatus.fromWire(row['status'] as String),
      createdAt: DateTime.parse(row['created_at'] as String),
      beneficiaryId: row['beneficiary_id'] as String?,
      categoryId: row['category_id'] as String?,
      sourceAccountId: row['source_account_id'] as String?,
      note: row['note'] as String?,
      loanId: row['loan_id'] as String?,
      remindBefore: RemindBefore.fromDays(row['remind_days'] as int?),
      remindShowsAmount: row['remind_amount'] == 1,
      direction: PlanDirection.fromWire(row['direction'] as String),
      type: PlannedType.fromWire(row['payment_type'] as String?),
      brandId: row['brand_id'] as String?,
      amountIsEstimate: row['amount_is_estimate'] == 1,
      schedules: [
        for (final schedule in _db.select(
          'SELECT * FROM planned_schedules WHERE plan_id = ? ORDER BY starts_on',
          [id],
        ))
          PlanSchedule(
            startsOn: parseDay(schedule['starts_on'] as String),
            repeat: Repeat.fromWire(schedule['repeat'] as String),
            amountMinor: schedule['amount_minor'] as int,
            every: schedule['every'] as int? ?? 1,
            endsOn: switch (schedule['ends_on']) {
              final String ends => parseDay(ends),
              _ => null,
            },
          ),
      ],
    );
  }

  Settlement _settlementFrom(Row row) => Settlement(
    planId: row['plan_id'] as String,
    dueOn: parseDay(row['due_on'] as String),
    transactionId: row['transaction_id'] as String,
    amountMinor: row['amount_minor'] as int,
    currency: row['currency'] as String,
  );

  PlanKind _kindFor(Repeat repeat) =>
      repeat == Repeat.once ? PlanKind.oneTime : PlanKind.recurring;

  String _requireTitle(String title) {
    final clean = title.trim();
    if (clean.isEmpty) {
      throw const PlannedException(
        PlannedErrorCode.invalidTitle,
        'A planned payment needs a name.',
      );
    }
    return clean;
  }

  void _requireSchedule(
    int amountMinor,
    DateTime first,
    DateTime? endsOn, [
    int every = 1,
  ]) {
    if (every < 1 || every > 99) {
      throw const PlannedException(
        PlannedErrorCode.invalidSchedule,
        'Repeat every 1 to 99 weeks, months or years.',
      );
    }
    if (amountMinor <= 0) {
      throw const PlannedException(
        PlannedErrorCode.invalidAmount,
        'Enter an amount above zero.',
      );
    }
    if (endsOn != null && dayOf(endsOn).isBefore(first)) {
      throw const PlannedException(
        PlannedErrorCode.invalidSchedule,
        'The end date can\'t be before the first due date.',
      );
    }
  }

  String? _clean(String? text) {
    final clean = text?.trim();
    return clean == null || clean.isEmpty ? null : clean;
  }

  String _timestamp() => _now().toUtc().toIso8601String();

  T _inTransaction<T>(T Function() action) {
    // Inside a larger save, a savepoint undoes just this part if it fails, so
    // a caller that carries on never keeps half of it.
    if (!_db.autocommit) {
      _db.execute('SAVEPOINT part');
      try {
        final result = action();
        _db.execute('RELEASE part');
        return result;
      } catch (_) {
        // Some failures end the whole transaction, savepoint and all.
        if (!_db.autocommit) {
          _db.execute('ROLLBACK TO part');
          _db.execute('RELEASE part');
        }
        rethrow;
      }
    }
    _db.execute('BEGIN IMMEDIATE');
    try {
      final result = action();
      _db.execute('COMMIT');
      return result;
    } catch (_) {
      if (!_db.autocommit) _db.execute('ROLLBACK');
      rethrow;
    }
  }
}

/// Occurrences don't fall due from [from] until [to], or ever while open.
class _Pause {
  const _Pause(this.from, this.to);

  final DateTime from;
  final DateTime? to;

  bool covers(DateTime day) =>
      !day.isBefore(from) && (to == null || day.isBefore(to!));
}

/// Leaves a value as it is.
const Object _unchanged = Object();
