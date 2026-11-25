import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../fx/rate_book.dart';
import '../ledger/ledger_types.dart';
import '../planned/due_dates.dart';
import 'debt_calculations.dart';
import 'debt_types.dart';
import 'goal_calculations.dart';
import 'goal_types.dart';

part 'debt_goals.dart';

/// Savings goals and the money reserved for them, and debt goals.
///
/// Reserving is only an intention. Nothing here posts to the ledger, changes a
/// balance, or makes income, spending or a transfer: the balances are the
/// ledger's, and are only read. Backing, shortfalls and progress are worked
/// out each time, so they're never out of date.
///
/// Each `operationId` is one thing the person did: repeating a call with the
/// same one does nothing more. Create it when a form opens.
class GoalBook {
  GoalBook(
    this._db, {
    required this._accounts,
    required this._loans,
    required this._overdueLoans,
    required this._rates,
    required this._reportingCurrency,
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? const Uuid().v7;

  final Database _db;

  /// Every tracked account, archived ones too, with its recorded balance.
  final List<TrackedAccount> Function() _accounts;

  /// Every loan, closed ones too, with its recorded balance.
  final List<Loan> Function() _loans;

  /// Loans with an overdue installment.
  final Set<String> Function() _overdueLoans;
  final RateBook _rates;
  final String Function() _reportingCurrency;
  final DateTime Function() _now;
  final String Function() _newId;

  // ---------------------------------------------------------------- Reading

  /// Every goal with its progress, and every account's funding.
  GoalsSnapshot load() => worksOut(
    goals: [
      for (final row in _db.select(
        "SELECT * FROM goals WHERE type = 'SAVINGS' ORDER BY created_at, id",
      ))
        _goalFrom(row),
    ],
    reserved: _reserved(),
    usages: _usages(),
    accounts: _accounts(),
  );

  /// Each account that can back a goal, or has money reserved: its recorded
  /// balance, and what's reserved, backed, short and unallocated. Whatever
  /// sets reserved money aside can start from this.
  List<AccountFunding> funding() => load().funding.values.toList();

  /// What's reserved in [accountId], and for how many goals.
  ({int minor, int goals}) reservedIn(String accountId) {
    var minor = 0;
    var goals = 0;
    for (final byAccount in _reserved().values) {
      final here = byAccount[accountId] ?? 0;
      if (here <= 0) continue;
      minor += here;
      goals++;
    }
    return (minor: minor, goals: goals);
  }

  Goal goal(String id) {
    final row = _row(id);
    if (row['type'] != 'SAVINGS') throw _noGoal;
    return _goalFrom(row);
  }

  static const _noGoal = GoalException(
    GoalErrorCode.notFound,
    'This goal no longer exists.',
  );

  /// A goal of either kind.
  Row _row(String id) {
    final row = _db.select('SELECT * FROM goals WHERE id = ?', [
      id,
    ]).firstOrNull;
    if (row == null) throw _noGoal;
    return row;
  }

  bool _isDebt(String id) => _row(id)['type'] == 'DEBT';

  /// What's happened to [goalId]'s money, newest first. A move is one entry,
  /// seen from the account it left.
  List<GoalEvent> history(String goalId) => [
    for (final row in _db.select(
      '''
      SELECT e.*, (SELECT o.account_id FROM goal_allocation_events o
                   WHERE o.operation_id = e.operation_id AND o.leg = 2
                     AND e.kind = 'MOVE') AS other
      FROM goal_allocation_events e
      WHERE e.goal_id = ? AND e.leg = 1
      ORDER BY e.created_at DESC, e.rowid DESC
      ''',
      [goalId],
    ))
      GoalEvent(
        operationId: row['operation_id'] as String,
        goalId: goalId,
        accountId: row['account_id'] as String,
        kind: GoalEventKind.fromWire(row['kind'] as String),
        amountMinor: row['amount_minor'] as int,
        otherAccountId: row['other'] as String?,
        note: row['note'] as String?,
        createdAt: DateTime.parse(row['created_at'] as String),
      ),
  ];

  /// Whether money was ever reserved for [goalId], which fixes its currency.
  bool hasHistory(String goalId) => _db.select(
    'SELECT 1 FROM goal_allocation_events WHERE goal_id = ? LIMIT 1',
    [goalId],
  ).isNotEmpty;

  /// Payments from [accountId] that could be what reserved money was spent on,
  /// newest first: money out of it, with nothing given back, confirmed as the
  /// person's, and not counted for a goal yet.
  List<GoalPayment> payments(String accountId, {int limit = 100}) => [
    for (final row in _db.select(
      '$_payable ORDER BY t.occurred_at DESC, t.id DESC LIMIT ?',
      [accountId, limit],
    ))
      _paymentFrom(row),
  ];

  // ------------------------------------------------------------------ Goals

  // Pausing, completing, archiving and back are for either kind of goal.

  String create({
    required String name,
    required int targetMinor,
    required String currency,
    DateTime? targetOn,
  }) {
    final cleanName = _requireName(name);
    _requirePositive(targetMinor);
    final id = _newId();
    final at = _timestamp();
    _inTransaction(() {
      _db.execute(
        'INSERT INTO goals (id, type, name, currency, target_minor, '
        'target_on, status, created_at, updated_at) '
        "VALUES (?, 'SAVINGS', ?, ?, ?, ?, ?, ?, ?)",
        [
          id,
          cleanName,
          currency,
          targetMinor,
          targetOn == null ? null : dayKey(dayOf(targetOn)),
          GoalStatus.active.wire,
          at,
          at,
        ],
      );
    });
    return id;
  }

  /// Changes a goal's details, keeping an audit trail. Its currency can only
  /// change before any money is reserved, and a completed goal's target can
  /// only go up once it's reopened.
  void update({
    required String id,
    required String name,
    required int targetMinor,
    required String currency,
    DateTime? targetOn,
  }) {
    final cleanName = _requireName(name);
    _requirePositive(targetMinor);
    _inTransaction(() {
      final current = goal(id);
      if (current.status == GoalStatus.archived) {
        throw const GoalException(
          GoalErrorCode.wrongStatus,
          'Restore this goal first.',
        );
      }
      if (current.status == GoalStatus.completed &&
          targetMinor > current.targetMinor) {
        throw const GoalException(
          GoalErrorCode.wrongStatus,
          'Reopen this goal to raise its target.',
        );
      }
      if (currency != current.currency && hasHistory(id)) {
        throw const GoalException(
          GoalErrorCode.currencyFixed,
          'Money has been reserved, so the currency can\'t change.',
        );
      }
      final day = targetOn == null ? null : dayKey(dayOf(targetOn));
      final before = current.targetOn == null
          ? null
          : dayKey(current.targetOn!);
      final at = _timestamp();
      _db.execute(
        'UPDATE goals SET name = ?, target_minor = ?, currency = ?, '
        'target_on = ?, updated_at = ? WHERE id = ?',
        [cleanName, targetMinor, currency, day, at, id],
      );
      for (final (field, old, now) in [
        ('name', current.name, cleanName),
        ('target_minor', '${current.targetMinor}', '$targetMinor'),
        ('currency', current.currency, currency),
        ('target_on', before, day),
      ]) {
        if (old != now) _audit(id, field, old, now, at);
      }
    });
  }

  void pause(String id) =>
      _setStatus(id, GoalStatus.paused, {GoalStatus.active});

  void resume(String id) =>
      _setStatus(id, GoalStatus.active, {GoalStatus.paused});

  /// The person says it's done. It keeps what's reserved, or its loans.
  void complete(String id) => _inTransaction(() {
    if (_isDebt(id)) {
      _completeDebt(id);
    } else if (!_progress(id).isTargetReached) {
      throw const GoalException(
        GoalErrorCode.targetNotReached,
        'The target isn\'t reached with money that\'s there.',
      );
    }
    _setStatus(id, GoalStatus.completed, {
      GoalStatus.active,
      GoalStatus.paused,
    });
  });

  void reopen(String id) =>
      _setStatus(id, GoalStatus.active, {GoalStatus.completed});

  /// Puts a goal away. With money still reserved, [releaseReserved] must say
  /// to release it, and both happen together. A debt goal's loans leave it.
  void archive(String id, {bool releaseReserved = false}) => _inTransaction(() {
    if (_isDebt(id)) _archiveDebt(id);
    final reserved = _reserved()[id] ?? const <String, int>{};
    for (final MapEntry(key: account, value: minor) in reserved.entries) {
      if (minor <= 0) continue;
      if (!releaseReserved) {
        throw const GoalException(
          GoalErrorCode.stillReserved,
          'Money is still reserved for this goal.',
        );
      }
      _insert(
        operationId: _newId(),
        goalId: id,
        accountId: account,
        kind: GoalEventKind.release,
        amountMinor: -minor,
      );
    }
    _setStatus(id, GoalStatus.archived, {
      GoalStatus.active,
      GoalStatus.paused,
      GoalStatus.completed,
    });
  });

  void restore(String id) =>
      _setStatus(id, GoalStatus.active, {GoalStatus.archived});

  // ------------------------------------------------------------------ Money

  /// Reserves money already in [accountId]. It stays there.
  void allocate({
    required String goalId,
    required String accountId,
    required int amountMinor,
    required String operationId,
    String? note,
  }) => _once(operationId, () {
    _requirePositive(amountMinor);
    final current = _requireStatus(goalId, {
      GoalStatus.active,
      GoalStatus.paused,
    });
    _requireRoom(_eligible(accountId, current), amountMinor);
    _insert(
      operationId: operationId,
      goalId: goalId,
      accountId: accountId,
      kind: GoalEventKind.allocate,
      amountMinor: amountMinor,
      note: note,
    );
  });

  /// Stops reserving money. It's allowed whatever the account's state.
  void release({
    required String goalId,
    required String accountId,
    required int amountMinor,
    required String operationId,
    String? note,
  }) => _once(operationId, () {
    _requirePositive(amountMinor);
    _requireStatus(goalId, _open);
    _requireReserved(goalId, accountId, amountMinor);
    _insert(
      operationId: operationId,
      goalId: goalId,
      accountId: accountId,
      kind: GoalEventKind.release,
      amountMinor: -amountMinor,
      note: note,
    );
  });

  /// Reserves the money in another account instead. No money is transferred.
  void move({
    required String goalId,
    required String fromAccountId,
    required String toAccountId,
    required int amountMinor,
    required String operationId,
    String? note,
  }) => _once(operationId, () {
    _requirePositive(amountMinor);
    if (fromAccountId == toAccountId) {
      throw const GoalException(
        GoalErrorCode.sameAccount,
        'Choose two different accounts.',
      );
    }
    final current = _requireStatus(goalId, _open);
    _requireReserved(goalId, fromAccountId, amountMinor);
    _requireRoom(_eligible(toAccountId, current), amountMinor);
    for (final (leg, account, minor) in [
      (1, fromAccountId, -amountMinor),
      (2, toAccountId, amountMinor),
    ]) {
      _insert(
        operationId: operationId,
        leg: leg,
        goalId: goalId,
        accountId: account,
        kind: GoalEventKind.move,
        amountMinor: minor,
        note: note,
      );
    }
  });

  /// The person says reserved money was spent on the goal. It records no
  /// payment; [transactionId] can point at one already recorded.
  void use({
    required String goalId,
    required String accountId,
    required int amountMinor,
    required String operationId,
    String? transactionId,
    String? note,
  }) => _once(operationId, () {
    _requirePositive(amountMinor);
    _requireStatus(goalId, _open);
    _requireReserved(goalId, accountId, amountMinor);
    _insert(
      operationId: operationId,
      goalId: goalId,
      accountId: accountId,
      kind: GoalEventKind.use,
      amountMinor: -amountMinor,
      note: note,
    );
    if (transactionId != null) {
      _link(operationId, accountId, amountMinor, transactionId);
    }
  });

  /// Says which payment a usage was, when none is linked yet.
  void linkUsage({
    required String operationId,
    required String transactionId,
  }) => _inTransaction(() {
    final usage = _usage(operationId);
    _requireStatus(usage.goalId, _open);
    if (usage.isUndone) {
      throw const GoalException(
        GoalErrorCode.paymentNotEligible,
        'This was undone.',
      );
    }
    if (usage.isLinked) {
      throw const GoalException(
        GoalErrorCode.paymentAlreadyCounted,
        'This already has a payment.',
      );
    }
    _link(operationId, usage.accountId, usage.amountMinor, transactionId);
  });

  /// Takes back a usage: the money is reserved again, where it was. Not after
  /// some of its payment came back, as that money can be reserved normally.
  void undoUse({
    required String usageOperationId,
    required String operationId,
  }) => _once(operationId, () {
    final usage = _usage(usageOperationId);
    final current = _requireStatus(usage.goalId, _open);
    if (usage.isUndone || usage.isReturned) {
      throw GoalException(
        GoalErrorCode.cannotUndo,
        usage.isUndone
            ? 'This was already undone.'
            : 'Its payment was returned. Reserve the money again instead.',
      );
    }
    _requireRoom(_eligible(usage.accountId, current), usage.amountMinor);
    _insert(
      operationId: operationId,
      goalId: usage.goalId,
      accountId: usage.accountId,
      kind: GoalEventKind.undoUse,
      amountMinor: usage.amountMinor,
      undoes: usageOperationId,
    );
    _db.execute(
      'UPDATE goal_usage_links SET ended_at = ? '
      'WHERE operation_id = ? AND ended_at IS NULL',
      [_timestamp(), usageOperationId],
    );
  });

  // ---------------------------------------------------------------- Helpers

  /// Not archived: an archived goal holds nothing, and is restored first.
  static const Set<GoalStatus> _open = {
    GoalStatus.active,
    GoalStatus.paused,
    GoalStatus.completed,
  };

  static const String _payable = '''
    SELECT t.id, t.occurred_at, t.counterparty_name, t.description,
           -SUM(e.amount_minor) AS paid
    FROM transactions t
    JOIN ledger_entries e ON e.transaction_id = t.id
    WHERE e.ledger_account_id = ?
      AND t.type IN ('EXPENSE', 'PAYMENT')
      AND NOT EXISTS (SELECT 1 FROM transactions back
                      WHERE back.reverses_transaction_id = t.id)
      AND NOT EXISTS (SELECT 1 FROM message_reviews r
                      WHERE r.transaction_id = t.id)
      AND NOT EXISTS (SELECT 1 FROM goal_usage_links l
                      WHERE l.transaction_id = t.id AND l.ended_at IS NULL)
    GROUP BY t.id
    HAVING SUM(e.amount_minor) < 0
  ''';

  GoalPayment _paymentFrom(Row row) => GoalPayment(
    transactionId: row['id'] as String,
    occurredAt: DateTime.parse(row['occurred_at'] as String),
    paidMinor: row['paid'] as int,
    counterpartyName: row['counterparty_name'] as String?,
    description: row['description'] as String?,
  );

  void _link(
    String operationId,
    String accountId,
    int amountMinor,
    String transactionId,
  ) {
    if (_db.select(
      'SELECT 1 FROM goal_usage_links '
      'WHERE transaction_id = ? AND ended_at IS NULL',
      [transactionId],
    ).isNotEmpty) {
      throw const GoalException(
        GoalErrorCode.paymentAlreadyCounted,
        'This payment already counts for a goal.',
      );
    }
    final payment = _db
        .select('$_payable AND t.id = ?', [accountId, transactionId])
        .map(_paymentFrom)
        .firstOrNull;
    if (payment == null) {
      throw const GoalException(
        GoalErrorCode.paymentNotEligible,
        'This payment can\'t count for the goal.',
      );
    }
    if (amountMinor > payment.paidMinor) {
      throw const GoalException(
        GoalErrorCode.paymentNotEligible,
        'That\'s more than the payment.',
      );
    }
    _db.execute(
      'INSERT INTO goal_usage_links (id, operation_id, transaction_id, '
      'created_at) VALUES (?, ?, ?, ?)',
      [_newId(), operationId, transactionId, _timestamp()],
    );
  }

  /// What's reserved, by goal and then account.
  Map<String, Map<String, int>> _reserved() {
    final reserved = <String, Map<String, int>>{};
    for (final row in _db.select(
      'SELECT goal_id, account_id, SUM(amount_minor) AS total '
      'FROM goal_allocation_events GROUP BY goal_id, account_id',
    )) {
      (reserved[row['goal_id'] as String] ??= {})[row['account_id'] as String] =
          row['total'] as int;
    }
    return reserved;
  }

  List<GoalUsage> _usages() => [
    for (final row in _db.select('''
      SELECT e.*, l.transaction_id,
        EXISTS (SELECT 1 FROM goal_allocation_events u
                WHERE u.undoes_operation_id = e.operation_id) AS undone,
        (SELECT -COALESCE(SUM(x.amount_minor), 0) FROM ledger_entries x
         WHERE x.transaction_id = l.transaction_id
           AND x.ledger_account_id = e.account_id) AS paid,
        (SELECT COALESCE(SUM(x.amount_minor), 0) FROM ledger_entries x
         JOIN transactions c ON c.id = x.transaction_id
         WHERE c.reverses_transaction_id = l.transaction_id
           AND x.ledger_account_id = e.account_id) AS returned
      FROM goal_allocation_events e
      LEFT JOIN goal_usage_links l
        ON l.operation_id = e.operation_id AND l.ended_at IS NULL
      WHERE e.kind = 'USE'
      ORDER BY e.created_at DESC, e.rowid DESC
      '''))
      GoalUsage(
        operationId: row['operation_id'] as String,
        goalId: row['goal_id'] as String,
        accountId: row['account_id'] as String,
        amountMinor: -(row['amount_minor'] as int),
        createdAt: DateTime.parse(row['created_at'] as String),
        isUndone: row['undone'] == 1,
        note: row['note'] as String?,
        transactionId: row['transaction_id'] as String?,
        paidMinor: row['paid'] as int,
        returnedMinor: row['returned'] as int,
      ),
  ];

  GoalUsage _usage(String operationId) {
    final usage = _usages()
        .where((usage) => usage.operationId == operationId)
        .firstOrNull;
    if (usage == null) {
      throw const GoalException(
        GoalErrorCode.notFound,
        'This is no longer here.',
      );
    }
    return usage;
  }

  GoalProgress _progress(String id) {
    goal(id);
    return load().of(id)!;
  }

  AccountFunding _eligible(String accountId, Goal goal) {
    final funding = load().funding[accountId];
    if (funding == null || !funding.isEligible) {
      throw const GoalException(
        GoalErrorCode.accountNotEligible,
        'This account can\'t hold money for a goal.',
      );
    }
    if (funding.account.currency != goal.currency) {
      throw const GoalException(
        GoalErrorCode.currencyMismatch,
        'The account must be in the goal\'s currency.',
      );
    }
    return funding;
  }

  void _requireRoom(AccountFunding funding, int amountMinor) {
    if (amountMinor > funding.unallocatedMinor) {
      throw const GoalException(
        GoalErrorCode.notEnoughAvailable,
        'That\'s more than the account has free.',
      );
    }
  }

  void _requireReserved(String goalId, String accountId, int amountMinor) {
    if (amountMinor > (_reserved()[goalId]?[accountId] ?? 0)) {
      throw const GoalException(
        GoalErrorCode.notEnoughReserved,
        'That\'s more than is reserved there.',
      );
    }
  }

  Goal _requireStatus(String id, Set<GoalStatus> allowed) {
    final current = goal(id);
    _checkStatus(current.status, allowed);
    return current;
  }

  void _checkStatus(GoalStatus status, Set<GoalStatus> allowed) {
    if (allowed.contains(status)) return;
    throw GoalException(GoalErrorCode.wrongStatus, switch (status) {
      GoalStatus.archived => 'Restore this goal first.',
      GoalStatus.completed => 'Reopen this goal first.',
      _ => 'This can\'t be done now.',
    });
  }

  void _setStatus(String id, GoalStatus status, Set<GoalStatus> from) =>
      _inTransaction(() {
        final row = _row(id);
        final current = GoalStatus.fromWire(row['status'] as String);
        _checkStatus(current, from);
        final at = _timestamp();
        _db.execute(
          'UPDATE goals SET status = ?, completed_at = ?, updated_at = ? '
          'WHERE id = ?',
          [
            status.wire,
            switch (status) {
              GoalStatus.completed => at,
              // Put away, it still says when it was completed.
              GoalStatus.archived => row['completed_at'],
              _ => null,
            },
            at,
            id,
          ],
        );
        _audit(id, 'status', current.wire, status.wire, at);
      });

  void _insert({
    required String operationId,
    required String goalId,
    required String accountId,
    required GoalEventKind kind,
    required int amountMinor,
    int leg = 1,
    String? undoes,
    String? note,
  }) {
    final clean = note?.trim();
    _db.execute(
      'INSERT INTO goal_allocation_events (operation_id, leg, goal_id, '
      'account_id, kind, amount_minor, undoes_operation_id, note, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        operationId,
        leg,
        goalId,
        accountId,
        kind.wire,
        amountMinor,
        undoes,
        clean == null || clean.isEmpty ? null : clean,
        _timestamp(),
      ],
    );
  }

  void _audit(String id, String field, String? old, String? now, String at) =>
      _db.execute(
        'INSERT INTO audit_log (id, entity_type, entity_id, field, old_value, '
        "new_value, changed_at) VALUES (?, 'goal', ?, ?, ?, ?, ?)",
        [_newId(), id, field, old, now, at],
      );

  String _requireName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw const GoalException(GoalErrorCode.nameRequired, 'Enter a name.');
    }
    return clean;
  }

  void _requirePositive(int amountMinor) {
    if (amountMinor <= 0) {
      throw const GoalException(
        GoalErrorCode.invalidAmount,
        'Enter an amount above zero.',
      );
    }
  }

  Goal _goalFrom(Row row) => Goal(
    id: row['id'] as String,
    name: row['name'] as String,
    currency: row['currency'] as String,
    targetMinor: row['target_minor'] as int,
    targetOn: switch (row['target_on']) {
      final String day => parseDay(day),
      _ => null,
    },
    status: GoalStatus.fromWire(row['status'] as String),
    completedAt: switch (row['completed_at']) {
      final String at => DateTime.parse(at),
      _ => null,
    },
    createdAt: DateTime.parse(row['created_at'] as String),
  );

  String _timestamp() => _now().toUtc().toIso8601String();

  /// Runs [action] unless [operationId] has already been done.
  void _once(String operationId, void Function() action) => _inTransaction(() {
    final done = _db.select(
      'SELECT 1 FROM goal_allocation_events WHERE operation_id = ?',
      [operationId],
    ).isNotEmpty;
    if (!done) action();
  });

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
