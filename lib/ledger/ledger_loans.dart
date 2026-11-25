part of 'ledger.dart';

const String _loanPrincipal = 'system:loan_principal';

/// The built-in category a loan repayment is recorded under.
const String loanRepaymentCategoryId = 'category:loan_repayment';

/// The built-in category a loan received by text is moved to.
const String loanReceivedCategoryId = 'category:loan_received';

/// A name like "Shuga Loan": money from it is likely a loan payout.
final RegExp _lenderName = RegExp(r'\bloans?\b', caseSensitive: false);

/// Loans: what's left to repay, from each loan's own ledger account.
///
/// A repayment is an ordinary payment, categorised Loan repayment, so all of
/// it counts as spending. Its principal part is then moved off the loan by a
/// linked posting against "Loan principal repaid", which leaves the paying
/// account and spending as they are and keeps net worth right. That posting
/// touches no tracked account, so it doesn't show in Activities.
extension LedgerLoans on Ledger {
  /// Adds a loan. With [received], the money arrived in that account now: the
  /// account goes up by what arrived, the loan by that plus any [feeMinor]
  /// taken from it, and the fee is spending. Without, it's a loan the person
  /// already had: [outstandingMinor] is what's left, set as its opening
  /// balance. Neither is income.
  String addLoan({
    required String name,
    required String lender,
    required String currency,
    required int outstandingMinor,
    String? receivedIntoAccountId,
    int feeMinor = 0,
    int? originalMinor,
    DateTime? startedOn,
    String? rate,
    DateTime? maturityOn,
    int? installmentMinor,
    String? repaidFromProvider,
    String? note,
    DateTime? occurredAt,
    DateTime? interestFrom,
    String? payoutTransactionId,
  }) {
    final cleanName = _requireName(name);
    final cleanLender = _requireName(lender);
    if (payoutTransactionId != null) {
      return _addLoanFromPayout(
        payoutTransactionId,
        name: cleanName,
        lender: cleanLender,
        rate: rate,
        maturityOn: maturityOn,
        installmentMinor: installmentMinor,
        repaidFromProvider: repaidFromProvider,
        note: note,
      );
    }
    if (outstandingMinor <= 0 || feeMinor < 0) {
      throw const LedgerException(
        LedgerErrorCode.invalidAmount,
        'An amount must be greater than zero.',
      );
    }
    return _inTransaction(() {
      final id = _newId();
      final accountId = 'loan:$id';
      final at = _timestamp();
      _db.execute(
        'INSERT INTO ledger_accounts (id, kind, name, currency, created_at) '
        'VALUES (?, ?, ?, ?, ?)',
        [accountId, LedgerAccountKind.liability.wire, cleanName, currency, at],
      );
      final borrowed = outstandingMinor + feeMinor;
      _db.execute(
        'INSERT INTO loans (id, name, lender, currency, ledger_account_id, '
        'original_principal_minor, started_on, rate, maturity_on, '
        'installment_minor, repaid_from_provider, status, note, created_at, '
        'updated_at, interest_from) '
        'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
        [
          id,
          cleanName,
          cleanLender,
          currency,
          accountId,
          receivedIntoAccountId != null ? borrowed : originalMinor,
          _day(startedOn),
          _cleanText(rate),
          _day(maturityOn),
          installmentMinor,
          repaidFromProvider,
          LoanStatus.active.wire,
          _cleanText(note),
          at,
          at,
          // Money received now starts accruing now.
          _day(
            interestFrom ??
                (receivedIntoAccountId == null
                    ? null
                    : (occurredAt ?? _now()).toUtc().add(
                        const Duration(hours: 2),
                      )),
          ),
        ],
      );
      if (receivedIntoAccountId == null) {
        _post(
          type: TransactionType.openingBalance,
          idempotencyKey: 'loan-opening:$id',
          occurredAt: occurredAt,
          description: 'Owed on $cleanName',
          entries: [
            _NewEntry(accountId, -outstandingMinor, currency),
            _NewEntry(_openingBalances, outstandingMinor, currency),
          ],
        );
      } else {
        final account = this.account(receivedIntoAccountId);
        if (account.currency != currency) {
          throw const LedgerException(
            LedgerErrorCode.currencyMismatch,
            'The account must be in the loan\'s currency.',
          );
        }
        _post(
          type: TransactionType.transfer,
          idempotencyKey: 'loan-received:$id',
          occurredAt: occurredAt,
          description: 'Loan from $cleanLender',
          counterpartyName: cleanLender,
          entries: [
            _NewEntry(accountId, -borrowed, currency),
            _NewEntry(receivedIntoAccountId, outstandingMinor, currency),
            if (feeMinor > 0) _NewEntry(_fees, feeMinor, currency, isFee: true),
          ],
        );
      }
      return id;
    });
  }

  /// Changes what a loan is called and its details. Its balance only changes
  /// through repayments.
  void updateLoan({
    required String id,
    required String name,
    required String lender,
    int? originalMinor,
    DateTime? startedOn,
    String? rate,
    DateTime? maturityOn,
    int? installmentMinor,
    String? repaidFromProvider,
    String? note,
    DateTime? interestFrom,
  }) {
    final cleanName = _requireName(name);
    final cleanLender = _requireName(lender);
    _inTransaction(() {
      final current = loan(id);
      _db.execute(
        'UPDATE loans SET name = ?, lender = ?, original_principal_minor = ?, '
        'started_on = ?, rate = ?, maturity_on = ?, installment_minor = ?, '
        'repaid_from_provider = ?, note = ?, updated_at = ?, interest_from = ? '
        'WHERE id = ?',
        [
          cleanName,
          cleanLender,
          originalMinor,
          _day(startedOn),
          _cleanText(rate),
          _day(maturityOn),
          installmentMinor,
          repaidFromProvider,
          _cleanText(note),
          _timestamp(),
          _day(interestFrom),
          id,
        ],
      );
      _db.execute('UPDATE ledger_accounts SET name = ? WHERE id = ?', [
        cleanName,
        current.ledgerAccountId,
      ]);
    });
  }

  /// Closing a loan puts its installments away too; reopening brings them
  /// back.
  void closeLoan(String id) => _inTransaction(() {
    _setLoanStatus(id, LoanStatus.closed);
    if (loanPlan(id) case final plan?) plans.archive(plan.id);
  });

  void reopenLoan(String id) => _inTransaction(() {
    _setLoanStatus(id, LoanStatus.active);
    if (loanPlan(id) case final plan?) plans.restore(plan.id);
  });

  /// The planned payment [loanId]'s installments fall due on, if it has one.
  PlannedPayment? loanPlan(String loanId) => plans
      .plans(includeArchived: true)
      .where((plan) => plan.loanId == loanId)
      .firstOrNull;

  /// Sets [loanId]'s installments: [amountMinor] from [firstDueOn], monthly
  /// by default, until [endsOn]. Changing them only changes what's due from
  /// [firstDueOn] on.
  String setLoanInstallments({
    required String loanId,
    required int amountMinor,
    required DateTime firstDueOn,
    Repeat repeat = Repeat.monthly,
    DateTime? endsOn,
    String? sourceAccountId,
  }) => _inTransaction(() {
    final current = loan(loanId);
    final existing = loanPlan(loanId);
    if (existing != null) {
      plans.changeSchedule(
        id: existing.id,
        from: firstDueOn,
        repeat: repeat,
        amountMinor: amountMinor,
        endsOn: endsOn,
      );
      plans.setSourceAccount(existing.id, sourceAccountId);
      return existing.id;
    }
    return plans.add(
      title: current.name,
      amountMinor: amountMinor,
      currency: current.currency,
      firstDueOn: firstDueOn,
      repeat: repeat,
      endsOn: endsOn,
      categoryId: loanRepaymentCategoryId,
      sourceAccountId: sourceAccountId,
      kind: PlanKind.loanInstallment,
      loanId: loanId,
    );
  });

  /// When a payment settles one of a loan's installments, it repays that
  /// loan, if it doesn't already.
  void repayLoanOfPlan(String planId, String transactionId) {
    final loanId = plans.plan(planId).loanId;
    if (loanId == null || loanRepaidBy(transactionId) != null) return;
    linkLoanRepayment(loanId: loanId, transactionId: transactionId);
  }

  /// The active loan a provider's repayment text is about: the only one
  /// repaid through [provider], or the one whose lender the text names.
  /// Money received by text in the last [days] from a name like a lender's,
  /// such as "Shuga Loan", that's still recorded as income and the person
  /// hasn't said isn't a loan. Newest first.
  List<LoanPayout> loanPayouts({int days = 60}) {
    final from = _now().subtract(Duration(days: days));
    final linked = {
      for (final row in _db.select(
        'SELECT transaction_id FROM loan_payouts '
        'UNION SELECT transaction_id FROM loan_payouts_dismissed',
      ))
        row['transaction_id'] as String,
    };
    final tracked = {for (final account in accounts()) account.id};
    return [
      for (final item in activities(
        types: {TransactionType.income},
        from: from,
      ))
        if (item.messageSender != null &&
            item.reversedMinor == 0 &&
            item.categoryId != loanReceivedCategoryId &&
            !linked.contains(item.id) &&
            _lenderName.hasMatch(item.counterpartyName ?? ''))
          if (item.lines
                  .where(
                    (line) =>
                        tracked.contains(line.accountId) &&
                        line.amountMinor > 0,
                  )
                  .firstOrNull
              case final into?)
            LoanPayout(
              transactionId: item.id,
              lender: item.counterpartyName!.trim(),
              accountId: into.accountId,
              amountMinor: into.amountMinor,
              currency: into.currency,
              occurredAt: item.occurredAt,
            ),
    ];
  }

  /// The person says [transactionId] isn't a loan; it's not offered again.
  void dismissLoanPayout(String transactionId) => _db.execute(
    'INSERT OR IGNORE INTO loan_payouts_dismissed (transaction_id) VALUES (?)',
    [transactionId],
  );

  /// The loan [transactionId] was received as, if it was.
  String? loanReceivedBy(String transactionId) =>
      _db.select('SELECT loan_id FROM loan_payouts WHERE transaction_id = ?', [
            transactionId,
          ]).firstOrNull?['loan_id']
          as String?;

  /// A loan from a payout already recorded from its text. The text stays, moved
  /// to Loan received; a linked posting puts its amount on the loan. Interest
  /// counts from the day it arrived.
  String _addLoanFromPayout(
    String transactionId, {
    required String name,
    required String lender,
    String? rate,
    DateTime? maturityOn,
    int? installmentMinor,
    String? repaidFromProvider,
    String? note,
  }) => _inTransaction(() {
    final payout = loanPayouts(days: 3650)
        .where((p) => p.transactionId == transactionId)
        .firstOrNull;
    if (payout == null) {
      throw const LedgerException(
        LedgerErrorCode.alreadyLinked,
        'This money can\'t be a loan received.',
      );
    }
    final id = _newId();
    final accountId = 'loan:$id';
    final at = _timestamp();
    final local = payout.occurredAt.toUtc().add(const Duration(hours: 2));
    final day = DateTime.utc(local.year, local.month, local.day);
    _db.execute(
      'INSERT INTO ledger_accounts (id, kind, name, currency, created_at) '
      'VALUES (?, ?, ?, ?, ?)',
      [accountId, LedgerAccountKind.liability.wire, name, payout.currency, at],
    );
    _db.execute(
      'INSERT INTO loans (id, name, lender, currency, ledger_account_id, '
      'original_principal_minor, started_on, rate, maturity_on, '
      'installment_minor, repaid_from_provider, status, note, created_at, '
      'updated_at, interest_from) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        id,
        name,
        lender,
        payout.currency,
        accountId,
        payout.amountMinor,
        _day(day),
        _cleanText(rate),
        _day(maturityOn),
        installmentMinor,
        repaidFromProvider,
        LoanStatus.active.wire,
        _cleanText(note),
        at,
        at,
        _day(day),
      ],
    );
    changeCategory(
      transactionId: transactionId,
      categoryId: loanReceivedCategoryId,
    );
    final posted = _post(
      type: TransactionType.adjustment,
      idempotencyKey: 'loan-payout:$transactionId',
      occurredAt: payout.occurredAt,
      description: 'Borrowed · $name',
      relatedTransactionId: transactionId,
      entries: [
        _NewEntry(accountId, -payout.amountMinor, payout.currency),
        _NewEntry(_loanPrincipal, payout.amountMinor, payout.currency),
      ],
    );
    _db.execute(
      'INSERT INTO loan_payouts (transaction_id, loan_id, '
      'principal_transaction_id, created_at) VALUES (?, ?, ?, ?)',
      [transactionId, id, posted, at],
    );
    return id;
  });

  String? loanForText(String provider, String? lender) {
    final candidates = [
      for (final loan in loans())
        if (loan.repaidFromProvider == provider) loan,
    ];
    String plain(String text) =>
        text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final named = lender == null
        ? const <Loan>[]
        : [
            for (final loan in candidates)
              if (plain(loan.lender).isNotEmpty &&
                  (plain(lender).contains(plain(loan.lender)) ||
                      plain(loan.lender).contains(plain(lender))))
                loan,
          ];
    if (named.length == 1) return named.single.id;
    return candidates.length == 1 && named.isEmpty
        ? candidates.single.id
        : null;
  }

  void _setLoanStatus(String id, LoanStatus status) => _inTransaction(() {
    loan(id);
    _db.execute('UPDATE loans SET status = ?, updated_at = ? WHERE id = ?', [
      status.wire,
      _timestamp(),
      id,
    ]);
  });

  Loan loan(String id) {
    final rows = _db.select('SELECT * FROM loans WHERE id = ?', [id]);
    if (rows.isEmpty) {
      throw const LedgerException(
        LedgerErrorCode.accountNotFound,
        'This loan no longer exists.',
      );
    }
    return _loanFrom(rows.first);
  }

  /// Loans by name, active ones only unless [includeClosed].
  List<Loan> loans({bool includeClosed = false}) => [
    for (final row in _db.select(
      'SELECT * FROM loans '
      '${includeClosed ? '' : "WHERE status = 'ACTIVE' "}'
      'ORDER BY name COLLATE NOCASE, id',
    ))
      _loanFrom(row),
  ];

  /// What's left to repay on active loans, per currency.
  Map<String, int> loansOwed() {
    final owed = <String, int>{};
    for (final loan in loans()) {
      owed[loan.currency] = (owed[loan.currency] ?? 0) + loan.outstandingMinor;
    }
    return owed;
  }

  /// Records a repayment from [accountId]: a payment to the lender,
  /// categorised Loan repayment. With [balanceAfterMinor] (what the lender
  /// says is left after it) or [principalMinor], the loan goes down by the
  /// principal; without, it waits for the split.
  String recordLoanRepayment({
    required String loanId,
    required String accountId,
    required int amountMinor,
    required String idempotencyKey,
    int feeMinor = 0,
    int? balanceAfterMinor,
    int? principalMinor,
    DateTime? occurredAt,
    String? note,
  }) => _inTransaction(() {
    final current = loan(loanId);
    final paid = recordManualPayment(
      accountId: accountId,
      amountMinor: amountMinor,
      feeMinor: feeMinor,
      idempotencyKey: idempotencyKey,
      categoryId: loanRepaymentCategoryId,
      counterpartyName: current.lender,
      description: 'Loan repayment · ${current.name}',
      occurredAt: occurredAt,
      note: note,
    );
    linkLoanRepayment(
      loanId: loanId,
      transactionId: paid,
      balanceAfterMinor: balanceAfterMinor,
      principalMinor: principalMinor,
    );
    return paid;
  });

  /// Counts an existing payment, such as one from a text, as a repayment of
  /// [loanId]: it's categorised Loan repayment, and with a split the loan goes
  /// down by the principal. Nothing is paid twice.
  void linkLoanRepayment({
    required String loanId,
    required String transactionId,
    int? balanceAfterMinor,
    int? principalMinor,
  }) => _inTransaction(() {
    loan(loanId);
    final item = activityItem(transactionId);
    if (item.type != TransactionType.payment &&
        item.type != TransactionType.expense) {
      throw const LedgerException(
        LedgerErrorCode.cannotRecategorize,
        'Only a payment can repay a loan.',
      );
    }
    if (_db.select('SELECT 1 FROM loan_repayments WHERE transaction_id = ?', [
      transactionId,
    ]).isNotEmpty) {
      throw const LedgerException(
        LedgerErrorCode.alreadyLinked,
        'This payment already repays a loan.',
      );
    }
    if (item.categoryId != loanRepaymentCategoryId) {
      changeCategory(
        transactionId: transactionId,
        categoryId: loanRepaymentCategoryId,
      );
    }
    _db.execute(
      'INSERT INTO loan_repayments (transaction_id, loan_id, created_at) '
      'VALUES (?, ?, ?)',
      [transactionId, loanId, _timestamp()],
    );
    if (balanceAfterMinor != null || principalMinor != null) {
      splitLoanRepayment(
        transactionId: transactionId,
        balanceAfterMinor: balanceAfterMinor,
        principalMinor: principalMinor,
      );
    } else if (_estimatedPrincipal(loanId, transactionId)
        case final estimate?) {
      _split(transactionId, principalMinor: estimate, isEstimated: true);
    }
  });

  /// Stops counting [transactionId] as a loan's repayment: any principal goes
  /// back on the loan, and the payment stays.
  void unlinkLoanRepayment(String transactionId) => _inTransaction(() {
    final row = _db.select(
      'SELECT principal_transaction_id FROM loan_repayments '
      'WHERE transaction_id = ?',
      [transactionId],
    ).firstOrNull;
    if (row == null) return;
    if (row['principal_transaction_id'] case final String principal
        when _reversedSoFar(principal) == 0) {
      reverse(
        transactionId: principal,
        idempotencyKey: 'loan-principal-unlink:$principal',
        note: 'Not a repayment',
      );
    }
    _db.execute('DELETE FROM loan_repayments WHERE transaction_id = ?', [
      transactionId,
    ]);
  });

  /// The principal part of [transactionId] worked out from [loanId]'s rate:
  /// the payment less what's left times the yearly rate for the days since the
  /// previous repayment, or since the loan's `interestFrom` for the first.
  /// Null without a rate or a day to count from.
  int? _estimatedPrincipal(String loanId, String transactionId) {
    final current = loan(loanId);
    final rate = double.tryParse((current.rate ?? '').replaceAll(',', '.'));
    if (rate == null || rate <= 0) return null;
    DateTime rwandaDay(DateTime at) {
      final local = at.toUtc().add(const Duration(hours: 2));
      return DateTime.utc(local.year, local.month, local.day);
    }

    final paidAt = activityItem(transactionId).occurredAt;
    final previous =
        _db
                .select(
                  '''
          SELECT MAX(t.occurred_at) AS at FROM loan_repayments r
          JOIN transactions t ON t.id = r.transaction_id
          WHERE r.loan_id = ? AND r.transaction_id != ? AND t.occurred_at < ?
            AND NOT EXISTS (SELECT 1 FROM transactions back
                            WHERE back.reverses_transaction_id = t.id)
          ''',
                  [loanId, transactionId, paidAt.toUtc().toIso8601String()],
                )
                .first['at']
            as String?;
    final from = previous != null
        ? rwandaDay(DateTime.parse(previous))
        : current.interestFrom;
    if (from == null) return null;
    final days = rwandaDay(paidAt).difference(from).inDays;
    if (days < 0) return null;
    final interest = (current.outstandingMinor * rate / 100 * days / 365)
        .round();
    final principal =
        _repaymentPaid(transactionId, current.currency) - interest;
    if (principal <= 0) return null;
    return principal > current.outstandingMinor
        ? current.outstandingMinor
        : principal;
  }

  /// Says how much of a repayment was principal: from what the lender says is
  /// left after it, or directly. The loan goes down by that much; the rest of
  /// the payment stays spending as interest and fees.
  void splitLoanRepayment({
    required String transactionId,
    int? balanceAfterMinor,
    int? principalMinor,
  }) => _split(
    transactionId,
    balanceAfterMinor: balanceAfterMinor,
    principalMinor: principalMinor,
  );

  void _split(
    String transactionId, {
    int? balanceAfterMinor,
    int? principalMinor,
    bool isEstimated = false,
  }) => _inTransaction(() {
    final rows = _db.select(
      'SELECT * FROM loan_repayments WHERE transaction_id = ?',
      [transactionId],
    );
    if (rows.isEmpty) {
      throw const LedgerException(
        LedgerErrorCode.transactionNotFound,
        'This payment doesn\'t repay a loan.',
      );
    }
    final row = rows.first;
    // A split already made, worked out or typed, is replaced: its principal
    // goes back on the loan first.
    if (row['principal_transaction_id'] case final String earlier) {
      if (_reversedSoFar(earlier) == 0) {
        reverse(
          transactionId: earlier,
          idempotencyKey: 'loan-principal-undo:$earlier',
          note: 'Split corrected',
        );
      }
      _db.execute(
        'UPDATE loan_repayments SET principal_minor = NULL, '
        'balance_after_minor = NULL, principal_transaction_id = NULL, '
        'is_estimated = 0 WHERE transaction_id = ?',
        [transactionId],
      );
    }
    final current = loan(row['loan_id'] as String);
    final paid = _repaymentPaid(transactionId, current.currency);
    final principal =
        principalMinor ?? current.outstandingMinor - (balanceAfterMinor ?? 0);
    if (balanceAfterMinor != null && balanceAfterMinor < 0) {
      throw const LedgerException(
        LedgerErrorCode.invalidAmount,
        'The balance after can\'t be below zero.',
      );
    }
    if (principal <= 0 ||
        principal > paid ||
        principal > current.outstandingMinor) {
      throw LedgerException(
        LedgerErrorCode.invalidAmount,
        'That makes the principal ${formatMoney(principal, current.currency)}, '
        'which has to be above zero and no more than the payment or '
        'what\'s left.',
      );
    }
    final occurredAt = activityItem(transactionId).occurredAt;
    final posted = _post(
      type: TransactionType.adjustment,
      idempotencyKey: 'loan-principal:$transactionId:${_newId()}',
      occurredAt: occurredAt,
      description: 'Principal repaid · ${current.name}',
      relatedTransactionId: transactionId,
      entries: [
        _NewEntry(current.ledgerAccountId, principal, current.currency),
        _NewEntry(_loanPrincipal, -principal, current.currency),
      ],
    );
    _db.execute(
      'UPDATE loan_repayments SET principal_minor = ?, '
      'balance_after_minor = ?, principal_transaction_id = ?, '
      'is_estimated = ? WHERE transaction_id = ?',
      [
        principal,
        balanceAfterMinor ?? current.outstandingMinor - principal,
        posted,
        isEstimated ? 1 : 0,
        transactionId,
      ],
    );
  });

  /// [loanId]'s repayments, newest first. A reversed one is left out.
  List<LoanRepayment> loanRepayments(String loanId) {
    final current = loan(loanId);
    return [
      for (final row in _db.select(
        '''
        SELECT r.*, t.occurred_at FROM loan_repayments r
        JOIN transactions t ON t.id = r.transaction_id
        WHERE r.loan_id = ?
          AND NOT EXISTS (SELECT 1 FROM transactions back
                          WHERE back.reverses_transaction_id = t.id)
        ORDER BY t.occurred_at DESC, t.id DESC
        ''',
        [loanId],
      ))
        LoanRepayment(
          transactionId: row['transaction_id'] as String,
          loanId: loanId,
          occurredAt: DateTime.parse(row['occurred_at'] as String),
          paidMinor: _repaymentPaid(
            row['transaction_id'] as String,
            current.currency,
          ),
          principalMinor: row['principal_minor'] as int?,
          balanceAfterMinor: row['balance_after_minor'] as int?,
          isEstimated: row['is_estimated'] == 1,
        ),
    ];
  }

  /// The loan [transactionId] repays, if it repays one.
  String? loanRepaidBy(String transactionId) =>
      _db.select(
            'SELECT loan_id FROM loan_repayments WHERE transaction_id = ?',
            [transactionId],
          ).firstOrNull?['loan_id']
          as String?;

  /// What a repayment paid, without its fee.
  int _repaymentPaid(String transactionId, String currency) =>
      _db.select(
            'SELECT COALESCE(SUM(amount_minor), 0) AS paid '
            'FROM ledger_entries e '
            'JOIN ledger_accounts a ON a.id = e.ledger_account_id '
            "WHERE e.transaction_id = ? AND e.currency = ? AND a.kind = 'EXPENSE' "
            "AND e.line = 'PRINCIPAL'",
            [transactionId, currency],
          ).first['paid']
          as int;

  Loan _loanFrom(Row row) {
    final accountId = row['ledger_account_id'] as String;
    final total =
        _db.select(
              'SELECT COALESCE(SUM(amount_minor), 0) AS total FROM ledger_entries '
              'WHERE ledger_account_id = ?',
              [accountId],
            ).first['total']
            as int;
    DateTime? day(Object? value) =>
        value is String ? DateTime.parse('${value}T00:00:00Z') : null;
    return Loan(
      id: row['id'] as String,
      name: row['name'] as String,
      lender: row['lender'] as String,
      currency: row['currency'] as String,
      ledgerAccountId: accountId,
      status: LoanStatus.fromWire(row['status'] as String),
      outstandingMinor: -total,
      originalMinor: row['original_principal_minor'] as int?,
      startedOn: day(row['started_on']),
      rate: row['rate'] as String?,
      maturityOn: day(row['maturity_on']),
      installmentMinor: row['installment_minor'] as int?,
      repaidFromProvider: row['repaid_from_provider'] as String?,
      note: row['note'] as String?,
      interestFrom: day(row['interest_from']),
    );
  }

  String? _day(DateTime? day) => day == null
      ? null
      : '${day.year.toString().padLeft(4, '0')}-'
            '${day.month.toString().padLeft(2, '0')}-'
            '${day.day.toString().padLeft(2, '0')}';

  String? _cleanText(String? text) {
    final clean = text?.trim();
    return clean == null || clean.isEmpty ? null : clean;
  }
}
