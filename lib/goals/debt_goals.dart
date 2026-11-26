part of 'goal_book.dart';

/// Debt goals: paying off loans already in tunga.
///
/// A goal only links loans and remembers what each owed. It never changes a
/// loan, its balance or its repayments, and starts no payment.
extension DebtGoals on GoalBook {
  /// Every debt goal, with its loans and how far along they are.
  List<DebtProgress> loadDebts() {
    final goals = [
      for (final row in _db.select(
        "SELECT * FROM goals WHERE type = 'DEBT' ORDER BY created_at, id",
      ))
        _debtFrom(row),
    ];
    if (goals.isEmpty) return const [];
    final links = _debtLoans();
    final currency = _reportingCurrency();
    final rates = <String, CachedRate?>{};
    return [
      for (final goal in goals)
        worksOutDebt(
          goal: goal,
          links: links[goal.id] ?? const [],
          reportingCurrency: currency,
          rateFor: (from) =>
              rates.putIfAbsent(from, () => _rates.latest(from, currency)),
          now: _now(),
        ),
    ];
  }

  DebtProgress debt(String goalId) {
    debtGoal(goalId);
    return loadDebts().firstWhere((progress) => progress.goal.id == goalId);
  }

  DebtGoal debtGoal(String id) {
    final row = _row(id);
    if (row['type'] != 'DEBT') throw GoalBook._noGoal;
    return _debtFrom(row);
  }

  /// The goal each loan is in now, by loan.
  Map<String, String> loansInGoals() => {
    for (final row in _db.select(
      'SELECT loan_id, goal_id FROM goal_loans WHERE unlinked_at IS NULL',
    ))
      row['loan_id'] as String: row['goal_id'] as String,
  };

  /// Active loans with something left to repay, whichever goal they're in.
  List<Loan> loansToRepay() => [
    for (final loan in _loans())
      if (loan.status == LoanStatus.active && loan.outstandingMinor > 0) loan,
  ];

  String createDebt({
    required String name,
    required Set<String> loanIds,
    DateTime? targetOn,
    int? extraMinor,
    String? extraCurrency,
  }) {
    final cleanName = _requireName(name);
    _requireExtra(extraMinor, extraCurrency);
    _requireLoans(loanIds);
    final id = _newId();
    final at = _timestamp();
    _inTransaction(() {
      _db.execute(
        'INSERT INTO goals (id, type, name, target_on, status, '
        'repayment_strategy, extra_repayment_minor, '
        'extra_repayment_currency, created_at, updated_at) '
        "VALUES (?, 'DEBT', ?, ?, ?, 'SNOWBALL', ?, ?, ?, ?)",
        [
          id,
          cleanName,
          targetOn == null ? null : dayKey(dayOf(targetOn)),
          GoalStatus.active.wire,
          extraMinor,
          extraCurrency,
          at,
          at,
        ],
      );
      for (final loanId in loanIds) {
        _addLoan(id, loanId);
      }
    });
    return id;
  }

  /// Changes a goal's details, keeping an audit trail, and which loans are in
  /// it. A loan that stays keeps its baseline; one added gets a new one.
  void updateDebt({
    required String id,
    required String name,
    required Set<String> loanIds,
    DateTime? targetOn,
    int? extraMinor,
    String? extraCurrency,
  }) {
    final cleanName = _requireName(name);
    _requireExtra(extraMinor, extraCurrency);
    _requireLoans(loanIds);
    _inTransaction(() {
      final current = debtGoal(id);
      if (current.status == GoalStatus.archived) {
        _checkStatus(current.status, GoalBook._open);
      }
      final day = targetOn == null ? null : dayKey(dayOf(targetOn));
      final before = current.targetOn;
      final at = _timestamp();
      _db.execute(
        'UPDATE goals SET name = ?, target_on = ?, extra_repayment_minor = ?, '
        'extra_repayment_currency = ?, updated_at = ? WHERE id = ?',
        [cleanName, day, extraMinor, extraCurrency, at, id],
      );
      for (final (field, old, now) in [
        ('name', current.name, cleanName),
        ('target_on', before == null ? null : dayKey(before), day),
        (
          'extra_repayment_minor',
          current.extraMinor?.toString(),
          extraMinor?.toString(),
        ),
        ('extra_repayment_currency', current.extraCurrency, extraCurrency),
      ]) {
        if (old != now) _audit(id, field, old, now, at);
      }
      final linked = {
        for (final MapEntry(key: loanId, value: goalId)
            in loansInGoals().entries)
          if (goalId == id) loanId,
      };
      final added = loanIds.difference(linked);
      final removed = linked.difference(loanIds);
      if (added.isEmpty && removed.isEmpty) return;
      _checkStatus(current.status, {GoalStatus.active, GoalStatus.paused});
      removed.forEach(_removeLoan);
      for (final loanId in added) {
        _addLoan(id, loanId);
      }
    });
  }

  /// Takes a loan out of its goal, which keeps its baseline and what it owed.
  void removeLoan(String goalId, String loanId) => _inTransaction(() {
    _checkStatus(debtGoal(goalId).status, {
      GoalStatus.active,
      GoalStatus.paused,
    });
    if (loansInGoals()[loanId] != goalId) throw _noLoan;
    _removeLoan(loanId);
  });

  /// The person says [loanId] is settled with its lender. It changes nothing
  /// about the loan.
  void confirmSettled(String loanId) => _inTransaction(() {
    if (!loansInGoals().containsKey(loanId)) throw _noLoan;
    if (_settlements().containsKey(loanId)) return;
    _db.execute(
      'INSERT INTO loan_settlement_confirmations (id, loan_id, '
      'recorded_outstanding_minor, confirmed_at) VALUES (?, ?, ?, ?)',
      [_newId(), loanId, _loan(loanId).outstandingMinor, _timestamp()],
    );
  });

  void revokeSettled(String loanId) => _db.execute(
    'UPDATE loan_settlement_confirmations SET revoked_at = ? '
    'WHERE loan_id = ? AND revoked_at IS NULL',
    [_timestamp(), loanId],
  );

  // ---------------------------------------------------------------- Helpers

  void _completeDebt(String id) {
    if (!debt(id).isFinished) {
      throw const GoalException(
        GoalErrorCode.targetNotReached,
        'Every loan has to be settled, with nothing left on record.',
      );
    }
  }

  void _archiveDebt(String id) {
    for (final MapEntry(key: loanId, value: goalId) in loansInGoals().entries) {
      if (goalId == id) _removeLoan(loanId);
    }
  }

  void _addLoan(String goalId, String loanId) {
    final loan = _loan(loanId);
    if (loan.status != LoanStatus.active || loan.outstandingMinor <= 0) {
      throw const GoalException(
        GoalErrorCode.loanNotEligible,
        'Only an active loan with a balance can be added.',
      );
    }
    if (loansInGoals().containsKey(loanId)) {
      throw const GoalException(
        GoalErrorCode.loanInAnotherGoal,
        'This loan is already in a goal.',
      );
    }
    final repayments = _repayments()[loanId] ?? const [];
    // It's being repaid again, so an earlier confirmation no longer holds.
    revokeSettled(loanId);
    _db.execute(
      'INSERT INTO goal_loans (id, goal_id, loan_id, baseline_minor, '
      'baseline_currency, baseline_at, baseline_quality) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        _newId(),
        goalId,
        loanId,
        loan.outstandingMinor,
        loan.currency,
        _timestamp(),
        balanceQuality(loan, repayments).wire,
      ],
    );
  }

  void _removeLoan(String loanId) => _db.execute(
    'UPDATE goal_loans SET unlinked_at = ?, unlinked_outstanding_minor = ? '
    'WHERE loan_id = ? AND unlinked_at IS NULL',
    [_timestamp(), _loan(loanId).outstandingMinor, loanId],
  );

  Loan _loan(String id) {
    final loan = _loans().where((loan) => loan.id == id).firstOrNull;
    if (loan == null) throw _noLoan;
    return loan;
  }

  /// Every link, by goal.
  Map<String, List<DebtLoan>> _debtLoans() {
    final loans = {for (final loan in _loans()) loan.id: loan};
    final repayments = _repayments();
    final settlements = _settlements();
    final overdue = _overdueLoans();
    final links = <String, List<DebtLoan>>{};
    for (final row in _db.select(
      'SELECT * FROM goal_loans ORDER BY baseline_at, id',
    )) {
      final goalId = row['goal_id'] as String;
      final loanId = row['loan_id'] as String;
      (links[goalId] ??= []).add(
        DebtLoan(
          id: row['id'] as String,
          goalId: goalId,
          loan: loans[loanId]!,
          baselineMinor: row['baseline_minor'] as int,
          baselineAt: DateTime.parse(row['baseline_at'] as String),
          baselineQuality: BalanceQuality.fromWire(
            row['baseline_quality'] as String,
          ),
          repayments: repayments[loanId] ?? const [],
          settlement: settlements[loanId],
          isOverdue: overdue.contains(loanId),
          removedAt: switch (row['unlinked_at']) {
            final String at => DateTime.parse(at),
            _ => null,
          },
          removedLeftMinor: row['unlinked_outstanding_minor'] as int?,
        ),
      );
    }
    return links;
  }

  /// Repayments by loan, newest first, without those corrected in full. Unlike
  /// the loan's own list, it has those corrected in part, whose principal is
  /// still off the loan.
  Map<String, List<DebtRepayment>> _repayments() {
    final repayments = <String, List<DebtRepayment>>{};
    for (final row in _db.select('''
      SELECT r.*, t.occurred_at,
        (SELECT COALESCE(SUM(e.amount_minor), 0) FROM ledger_entries e
         JOIN ledger_accounts a ON a.id = e.ledger_account_id
         WHERE e.transaction_id = r.transaction_id AND e.currency = l.currency
           AND a.kind = 'EXPENSE' AND e.line = 'PRINCIPAL') AS paid,
        (SELECT COALESCE(SUM(e.amount_minor), 0) FROM ledger_entries e
         WHERE e.transaction_id = r.transaction_id
           AND e.amount_minor > 0) AS total,
        (SELECT COALESCE(SUM(e.amount_minor), 0) FROM ledger_entries e
         JOIN transactions c ON c.id = e.transaction_id
         WHERE c.reverses_transaction_id = r.transaction_id
           AND e.amount_minor > 0) AS returned
      FROM loan_repayments r
      JOIN loans l ON l.id = r.loan_id
      JOIN transactions t ON t.id = r.transaction_id
      ORDER BY t.occurred_at DESC, t.id DESC
      ''')) {
      final returned = row['returned'] as int;
      if (returned >= (row['total'] as int)) continue;
      (repayments[row['loan_id'] as String] ??= []).add(
        DebtRepayment(
          transactionId: row['transaction_id'] as String,
          occurredAt: DateTime.parse(row['occurred_at'] as String),
          recordedAt: DateTime.parse(row['created_at'] as String),
          paidMinor: row['paid'] as int,
          principalMinor: row['principal_minor'] as int?,
          isEstimated: row['is_estimated'] == 1,
          isPartlyCorrected: returned > 0,
        ),
      );
    }
    return repayments;
  }

  Map<String, LoanSettlement> _settlements() => {
    for (final row in _db.select(
      'SELECT * FROM loan_settlement_confirmations WHERE revoked_at IS NULL',
    ))
      row['loan_id'] as String: LoanSettlement(
        confirmedAt: DateTime.parse(row['confirmed_at'] as String),
        leftMinor: row['recorded_outstanding_minor'] as int,
      ),
  };

  void _requireExtra(int? minor, String? currency) {
    if ((minor == null) != (currency == null)) {
      throw ArgumentError('An extra amount needs its currency.');
    }
    if (minor != null) _requirePositive(minor);
  }

  void _requireLoans(Set<String> loanIds) {
    if (loanIds.isEmpty) {
      throw const GoalException(GoalErrorCode.loanRequired, 'Choose a loan.');
    }
  }

  static const _noLoan = GoalException(
    GoalErrorCode.notFound,
    'This loan isn\'t in the goal.',
  );

  DebtGoal _debtFrom(Row row) => DebtGoal(
    id: row['id'] as String,
    name: row['name'] as String,
    status: GoalStatus.fromWire(row['status'] as String),
    createdAt: DateTime.parse(row['created_at'] as String),
    targetOn: switch (row['target_on']) {
      final String day => parseDay(day),
      _ => null,
    },
    completedAt: switch (row['completed_at']) {
      final String at => DateTime.parse(at),
      _ => null,
    },
    extraMinor: row['extra_repayment_minor'] as int?,
    extraCurrency: row['extra_repayment_currency'] as String?,
  );
}
