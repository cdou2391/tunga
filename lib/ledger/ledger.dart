import 'package:sqlite3/sqlite3.dart';

import '../fx/exchange_rate.dart';
import '../fx/rate_book.dart';
import '../categories/category_keys.dart';
import 'currency.dart';

import 'package:uuid/uuid.dart';

import '../backup/backup.dart' as backup;
import '../beneficiaries/beneficiary_book.dart';
import '../beneficiaries/beneficiary_matching.dart';
import '../budgets/budget_book.dart';
import '../categories/category_habits.dart';
import '../discovery/discovery_book.dart';
import '../updates/whats_new.dart';
import '../notifications/service_notice_book.dart';
import '../places/merchant_places.dart';
import '../planned/due_dates.dart';
import '../goals/goal_book.dart';
import '../insights/safety_cushions.dart';
import '../planned/planned_book.dart';
import '../planned/planned_types.dart';
import 'ledger_types.dart';
import 'wallet_funding.dart';
import 'reference.dart';

part 'ledger_loans.dart';

const String _openingBalances = 'system:opening_balances';
const String _balanceAdjustments = 'system:balance_adjustments';
const String _currencyExchange = 'system:currency_exchange';
const String _uncategorizedIncome = 'system:uncategorized_income';
const String _uncategorizedExpense = 'system:uncategorized_expense';
const String _fees = 'system:fees';

class _NewEntry {
  const _NewEntry(
    this.accountId,
    this.amountMinor,
    this.currency, {
    this.isFee = false,
  });

  final String accountId;
  final int amountMinor;
  final String currency;
  final bool isFee;
}

/// Posts financial movements and reads balances.
///
/// This class owns the accounting rules. Each `idempotencyKey` identifies one
/// user action: repeating a call with the same key returns the original
/// transaction and posts nothing new. Create the key when a form opens, so a
/// double tap or a retry can't post twice.
class Ledger {
  Ledger(
    this._db, {
    DateTime Function()? now,
    String Function()? newId,
    String Function()? makeReference,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? const Uuid().v7,
       _newReference = makeReference ?? newReference;

  /// Called inside the database transaction when a reversal leaves nothing of a
  /// payment's transaction, wherever the reversal came from. It takes the
  /// payment's id, so the payment can't go on saying it completed.
  void Function(String paymentIntentId)? onPaymentReversed;

  final Database _db;
  final DateTime Function() _now;
  final String Function() _newId;
  final String Function() _newReference;

  /// Writes an encrypted copy of all the data to [path], opened with
  /// [password] instead of this device's key, with the phone's [settings].
  void writeBackup(
    String path,
    String password, {
    Map<String, String> settings = const {},
  }) => backup.writeBackup(_db, path, password, settings: settings);

  /// Published exchange rates, cached for reporting in one currency. They never
  /// change what's been posted.
  late final RateBook rates = RateBook(_db);

  /// The currency totals across currencies are shown in. The app keeps it
  /// as the person chose it in Profile.
  String reportingCurrency = 'RWF';

  /// Provider announcements, separate from balances and financial activity.
  late final ServiceNoticeBook serviceNotices = ServiceNoticeBook(
    _db,
    now: _now,
  );

  /// The saved recipients. They aren't ledger accounts: a payment only copies
  /// their details.
  late final BeneficiaryBook beneficiaries = BeneficiaryBook(
    _db,
    now: _now,
    newId: _newId,
  );

  /// Whether loans can be lent as well as borrowed, from schema version 31.
  /// A database being brought up to date from before then, as upgrades are
  /// tested, has borrowed loans only.
  late final bool _hasLentLoans = _db
      .select(
        "SELECT 1 FROM pragma_table_info('loans') WHERE name = 'direction'",
      )
      .isNotEmpty;

  /// Planned payments. They never post anything; they're settled only by
  /// linking transactions posted on their own.
  late final PlannedBook plans = PlannedBook(_db, now: _now, newId: _newId);

  /// The person's answers to suggestions, and which one Home shows.
  late final DiscoveryBook discovery = DiscoveryBook(_db, now: _now);

  /// Which what's-new notes have been seen.
  late final WhatsNewBook whatsNew = WhatsNewBook(_db);

  /// Categories from habit, for Uncategorized transactions with someone.
  late final CategoryHabits categoryHabits = CategoryHabits(_db, this);

  /// The safety cushion kept aside in each currency, for To spend.
  late final SafetyCushions cushions = SafetyCushions(_db);

  /// Spending limits by category. They never post anything: a budget is a
  /// plan, and what was spent comes from this ledger.
  late final BudgetBook budgets = BudgetBook(
    _db,
    this,
    now: _now,
    newId: _newId,
  );

  /// Savings and debt goals. They never post anything either: they only say
  /// what money already in an account is for, and which loans to pay off.
  late final GoalBook goals = GoalBook(
    _db,
    accounts: () => accounts(includeArchived: true),
    // Debt goals pay off what the person owes, never what they're owed.
    loans: () => loans(includeClosed: true, direction: LoanDirection.borrowed),
    overdueLoans: () {
      final loanOf = {for (final plan in plans.plans()) plan.id: plan.loanId};
      return {
        for (final occurrence in plans.overdue()) ?loanOf[occurrence.planId],
      };
    },
    rates: rates,
    reportingCurrency: () => reportingCurrency,
    now: _now,
    newId: _newId,
  );

  /// Where merchants were paid, for suggesting them on Pay. They never change
  /// a balance.
  late final MerchantPlaces places = MerchantPlaces(
    _db,
    now: _now,
    newId: _newId,
  );

  // ---------------------------------------------------------------- Accounts

  /// Creates a tracked account and posts its opening balance once.
  ///
  /// [openingBalanceMinor] is the balance as a person reads it: what an asset
  /// holds, or what a liability owes.
  String createAccount({
    required String name,
    required TrackedAccountType type,
    String currency = 'RWF',
    required int openingBalanceMinor,
    String? institution,
    String? maskedIdentifier,
    String? fundingProvider,
    DateTime? openedAt,
    bool countsInNetWorth = true,
    int? creditLimitMinor,
  }) {
    final cleanName = _requireName(name);
    _checkCreditLimit(type, creditLimitMinor);
    // A Bank of Kigali account pays through BK Mobile, without being asked.
    if (type == TrackedAccountType.bank) {
      fundingProvider ??= fundingProviderFor(
        type: type,
        currency: currency,
        institution: institution,
      );
    }
    final id = _newId();
    final at = _timestamp();
    _inTransaction(() {
      _db.execute(
        'INSERT INTO ledger_accounts (id, kind, name, currency, created_at) '
        'VALUES (?, ?, ?, ?, ?)',
        [id, type.kind.wire, cleanName, currency, at],
      );
      _db.execute(
        'INSERT INTO tracked_accounts (ledger_account_id, account_type, '
        'institution, masked_identifier, in_net_worth, updated_at) '
        'VALUES (?, ?, ?, ?, ?, ?)',
        [
          id,
          type.wire,
          institution,
          maskedIdentifier,
          countsInNetWorth ? 1 : 0,
          at,
        ],
      );
      if (creditLimitMinor != null) {
        _db.execute(
          'UPDATE tracked_accounts SET credit_limit_minor = ? '
          'WHERE ledger_account_id = ?',
          [creditLimitMinor, id],
        );
      }
      if (fundingProvider != null) {
        _db.execute(
          'INSERT INTO funding_sources (ledger_account_id, provider, '
          'updated_at) VALUES (?, ?, ?)',
          [id, fundingProvider, at],
        );
      }
      if (openingBalanceMinor != 0) {
        final entry = _displayBalance(type.kind, openingBalanceMinor);
        _post(
          type: TransactionType.openingBalance,
          occurredAt: openedAt,
          idempotencyKey: 'opening:$id',
          entries: [
            _NewEntry(id, entry, currency),
            _NewEntry(_openingBalances, -entry, currency),
          ],
        );
      }
    });
    return id;
  }

  /// Updates an account's descriptive details, keeping an audit trail. Its
  /// type can change between kinds that hold money; its currency and balance
  /// can't change here. Payment eligibility follows its type and provider in
  /// the same transaction.
  void updateAccount({
    required String accountId,
    required String name,
    String? institution,
    String? maskedIdentifier,
    bool? countsInNetWorth,
    TrackedAccountType? type,
  }) {
    final cleanName = _requireName(name);
    _inTransaction(() {
      final current = account(accountId);
      final newType = type ?? current.type;
      // Owing and holding post the opposite way, so the balance would flip.
      if (newType.kind != current.type.kind) {
        throw const LedgerException(
          LedgerErrorCode.cannotChangeKind,
          'A credit card can\'t become an account that holds money, or the '
          'other way round.',
        );
      }
      final at = _timestamp();
      if (newType != current.type) {
        _audit(
          'account',
          accountId,
          'account_type',
          current.type.wire,
          newType.wire,
          at,
        );
      }
      final counts = countsInNetWorth ?? current.countsInNetWorth;
      if (current.countsInNetWorth != counts) {
        _audit(
          'account',
          accountId,
          'in_net_worth',
          current.countsInNetWorth ? '1' : '0',
          counts ? '1' : '0',
          at,
        );
      }
      if (current.name != cleanName) {
        _db.execute('UPDATE ledger_accounts SET name = ? WHERE id = ?', [
          cleanName,
          accountId,
        ]);
        _audit('account', accountId, 'name', current.name, cleanName, at);
      }
      if (current.institution != institution) {
        _audit(
          'account',
          accountId,
          'institution',
          current.institution,
          institution,
          at,
        );
      }
      if (current.maskedIdentifier != maskedIdentifier) {
        _audit(
          'account',
          accountId,
          'masked_identifier',
          current.maskedIdentifier,
          maskedIdentifier,
          at,
        );
      }
      _db.execute(
        'UPDATE tracked_accounts SET account_type = ?, institution = ?, '
        'masked_identifier = ?, in_net_worth = ?, updated_at = ? '
        'WHERE ledger_account_id = ?',
        [
          newType.wire,
          institution,
          maskedIdentifier,
          counts ? 1 : 0,
          at,
          accountId,
        ],
      );
      if (newType != current.type ||
          current.type == TrackedAccountType.mobileWallet ||
          current.type == TrackedAccountType.bank) {
        _syncFunding(accountId, newType, current.currency, institution, at);
      }
    });
  }

  void _syncFunding(
    String accountId,
    TrackedAccountType type,
    String currency,
    String? institution,
    String at,
  ) {
    final provider = fundingProviderFor(
      type: type,
      currency: currency,
      institution: institution,
    );
    final stored = _db.select(
      'SELECT provider, enabled FROM funding_sources WHERE ledger_account_id = ?',
      [accountId],
    ).firstOrNull;
    final previous = stored?['enabled'] == 1
        ? stored!['provider'] as String
        : null;
    if (previous == provider) return;
    if (provider == null) {
      // Saved payments reference this row. Keep it for their history.
      _db.execute(
        'UPDATE funding_sources SET enabled = 0, updated_at = ? '
        'WHERE ledger_account_id = ?',
        [at, accountId],
      );
    } else {
      _db.execute(
        'INSERT INTO funding_sources (ledger_account_id, provider, enabled, '
        'updated_at) VALUES (?, ?, 1, ?) '
        'ON CONFLICT(ledger_account_id) DO UPDATE SET '
        'provider = excluded.provider, enabled = 1, updated_at = excluded.updated_at',
        [accountId, provider, at],
      );
    }
    _audit('account', accountId, 'funding_provider', previous, provider, at);
  }

  /// Saves or clears a credit card's limit, keeping an audit trail.
  void setCreditLimit(String accountId, int? limitMinor) {
    _inTransaction(() {
      final current = account(accountId);
      _checkCreditLimit(current.type, limitMinor);
      if (current.creditLimitMinor == limitMinor) return;
      final at = _timestamp();
      _audit(
        'account',
        accountId,
        'credit_limit_minor',
        current.creditLimitMinor?.toString(),
        limitMinor?.toString(),
        at,
      );
      _db.execute(
        'UPDATE tracked_accounts SET credit_limit_minor = ?, updated_at = ? '
        'WHERE ledger_account_id = ?',
        [limitMinor, at, accountId],
      );
    });
  }

  void _checkCreditLimit(TrackedAccountType type, int? limitMinor) {
    if (limitMinor == null) return;
    if (type != TrackedAccountType.creditCard) {
      throw const LedgerException(
        LedgerErrorCode.invalidCreditLimit,
        'Only a credit card has a limit.',
      );
    }
    if (limitMinor <= 0) {
      throw const LedgerException(
        LedgerErrorCode.invalidCreditLimit,
        'A limit must be more than zero.',
      );
    }
  }

  String _requireName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw const LedgerException(
        LedgerErrorCode.invalidName,
        'An account needs a name.',
      );
    }
    return clean;
  }

  /// One tracked account with its balance.
  TrackedAccount account(String accountId) {
    _trackedRow(accountId);
    return _selectAccounts('WHERE t.ledger_account_id = ?', [accountId]).single;
  }

  /// What has happened on an account, newest first.
  List<AccountActivity> activityOf(String accountId) {
    _trackedRow(accountId);
    return [
      for (final item in activities(accountId: accountId))
        AccountActivity(
          transactionId: item.id,
          type: item.type,
          occurredAt: item.occurredAt,
          amountMinor: item.amountOn(accountId),
          description: item.description,
          note: item.note,
          counterpartyName: item.counterpartyName,
          counterpartyIdentifier: item.counterpartyIdentifier,
          categoryName: item.categoryName,
          otherAccountName: item.lines
              .where((line) => line.accountId != accountId)
              .map((line) => line.accountName)
              .firstOrNull,
        ),
    ];
  }

  /// Posted transactions, newest first. Every filter is optional.
  ///
  /// [from] is inclusive and [until] is exclusive. [search] matches the
  /// description, note, recipient, category, and account names.
  List<ActivityItem> activities({
    String? transactionId,
    String? correctsTransactionId,
    String? accountId,
    String? beneficiaryId,
    Payee? payee,
    String? categoryId,
    Set<String>? categoryIds,
    Set<TransactionType>? types,
    bool withFeeOnly = false,
    DateTime? from,
    DateTime? until,
    String? search,
    bool needingReviewOnly = false,
    int? limit,
    int offset = 0,
  }) {
    const category = '''
      (SELECT %s FROM ledger_entries ce
       JOIN ledger_accounts ca ON ca.id = ce.ledger_account_id
       LEFT JOIN categories cc ON cc.ledger_account_id = ca.id
       WHERE ce.transaction_id = t.id AND ce.line = 'PRINCIPAL'
         AND ca.kind IN ('INCOME', 'EXPENSE')
       LIMIT 1)
    ''';
    final conditions = <String>[];
    final parameters = <Object?>[];
    if (needingReviewOnly) conditions.add(_needsReview);

    if (transactionId != null) {
      conditions.add('t.id = ?');
      parameters.add(transactionId);
    } else {
      // A loan's own postings, such as its opening balance or principal
      // repaid, touch no account the person tracks.
      conditions.add('''
        (EXISTS (SELECT 1 FROM ledger_entries te
                 JOIN tracked_accounts tt
                   ON tt.ledger_account_id = te.ledger_account_id
                 WHERE te.transaction_id = t.id)
         OR NOT EXISTS (SELECT 1 FROM ledger_entries le
                        JOIN loans l ON l.ledger_account_id = le.ledger_account_id
                        WHERE le.transaction_id = t.id))
      ''');
    }
    if (correctsTransactionId != null) {
      conditions.add('t.reverses_transaction_id = ?');
      parameters.add(correctsTransactionId);
    }
    if (accountId != null) {
      conditions.add(
        'EXISTS (SELECT 1 FROM ledger_entries fe WHERE '
        'fe.transaction_id = t.id AND fe.ledger_account_id = ?)',
      );
      parameters.add(accountId);
    }
    if (beneficiaryId != null) {
      conditions.add('t.beneficiary_id = ?');
      parameters.add(beneficiaryId);
    }
    if (payee != null) {
      _payeeFunctions;
      // A number decides it. Without one, the name does.
      conditions.add(
        payee.numberKey == null
            ? 'recipient_name_key(t.counterparty_name) = ?'
            : '''
        (recipient_number_key(t.counterparty_identifier) = ?
         OR (recipient_number_key(t.counterparty_identifier) IS NULL
             AND recipient_name_key(t.counterparty_name) = ?))
      ''',
      );
      parameters.addAll([?payee.numberKey, payee.nameKey]);
      conditions.add("t.type IN ('INCOME', 'EXPENSE', 'PAYMENT', 'REFUND')");
    }
    // [categoryId] and [categoryIds] together mean any of them.
    final inCategories = {?categoryId, ...?categoryIds};
    if (categoryId != null || categoryIds != null) {
      // Its own amount, not a fee, in one of them: corrections included.
      conditions.add(
        inCategories.isEmpty
            ? '0'
            : '''
        EXISTS (SELECT 1 FROM ledger_entries ke
                JOIN categories kc ON kc.ledger_account_id = ke.ledger_account_id
                WHERE ke.transaction_id = t.id AND ke.line = 'PRINCIPAL'
                  AND kc.id IN (${List.filled(inCategories.length, '?').join(', ')}))
      ''',
      );
      parameters.addAll(inCategories);
    }
    if (types != null) {
      final marks = List.filled(types.length, '?').join(', ');
      conditions.add('t.type IN ($marks)');
      parameters.addAll(types.map((type) => type.wire));
    }
    if (withFeeOnly) {
      // Fees and signed fee corrections, excluding those already reversed.
      conditions.add('''
        EXISTS (SELECT 1 FROM ledger_entries fee
                JOIN tracked_accounts ft
                  ON ft.ledger_account_id = fee.ledger_account_id
                WHERE fee.transaction_id = t.id
                  AND fee.line = 'FEE'
                  AND (fee.amount_minor < 0 OR t.type = 'FEE')
                  AND t.type NOT IN ('REVERSAL', 'REFUND')
                  AND (? IS NULL OR fee.ledger_account_id = ?))
        AND NOT EXISTS (SELECT 1 FROM transactions back
                        JOIN ledger_entries be ON be.transaction_id = back.id
                        WHERE back.reverses_transaction_id = t.id
                          AND be.line = 'FEE')
      ''');
      parameters.addAll([accountId, accountId]);
    }
    if (from != null) {
      conditions.add('t.occurred_at >= ?');
      parameters.add(from.toUtc().toIso8601String());
    }
    if (until != null) {
      conditions.add('t.occurred_at < ?');
      parameters.add(until.toUtc().toIso8601String());
    }
    final term = search?.trim() ?? '';
    if (term.isNotEmpty) {
      final like =
          '%${term.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';
      conditions.add('''
        (t.description LIKE ? ESCAPE '\\'
         OR t.note LIKE ? ESCAPE '\\'
         OR t.counterparty_name LIKE ? ESCAPE '\\'
         OR t.reference LIKE ? ESCAPE '\\'
         OR ${category.replaceFirst('%s', 'ca.name')} LIKE ? ESCAPE '\\'
         OR EXISTS (SELECT 1 FROM ledger_entries se
                    JOIN tracked_accounts st
                      ON st.ledger_account_id = se.ledger_account_id
                    JOIN ledger_accounts sa ON sa.id = st.ledger_account_id
                    WHERE se.transaction_id = t.id
                      AND sa.name LIKE ? ESCAPE '\\'))
      ''');
      parameters.addAll(List.filled(6, like));
    }

    final where = conditions.isEmpty ? '' : 'WHERE ${conditions.join(' AND ')}';
    final page = limit == null ? '' : 'LIMIT ? OFFSET ?';
    if (limit != null) parameters.addAll([limit, offset]);

    final rows = _db.select('''
      SELECT t.*,
             ${category.replaceFirst('%s', 'ca.name')} AS category_name,
             ${category.replaceFirst('%s', 'cc.id')} AS category_id,
             ${category.replaceFirst('%s', 'cc.icon_key')} AS category_icon_key,
             (SELECT COALESCE(SUM(re.amount_minor), 0)
              FROM ledger_entries re
              JOIN transactions r ON r.id = re.transaction_id
              WHERE r.reverses_transaction_id = t.id
                AND re.amount_minor > 0) AS reversed_minor,
             (SELECT c.source FROM message_claims c
              WHERE c.transaction_id = t.id ORDER BY c.rowid LIMIT 1) AS message_source,
             (EXISTS (SELECT 1 FROM message_reviews mr WHERE mr.transaction_id = t.id)
              AND NOT EXISTS (SELECT 1 FROM transactions back
                              WHERE back.reverses_transaction_id = t.id)) AS needs_review,
             COALESCE((SELECT ev.provider_reference FROM payment_status_events ev
              WHERE ev.intent_id = t.payment_intent_id
                AND ev.provider_reference IS NOT NULL
              ORDER BY ev.rowid DESC
              LIMIT 1),
              CASE WHEN t.origin = 'IMPORTED' AND substr(t.idempotency_key, 1, 8) = 'message:'
                   THEN NULLIF(substr(t.idempotency_key, 9), '') END) AS provider_reference,
             (SELECT pi.destination_kind FROM payment_intents pi
              WHERE pi.id = t.payment_intent_id) AS destination_kind,
             cv.original_amount_minor AS cv_original_minor,
             cv.original_currency AS cv_original_currency,
             cv.settled_amount_minor AS cv_settled_minor,
             cv.settled_currency AS cv_settled_currency,
             cv.rate AS cv_rate,
             cv.rate_base AS cv_rate_base,
             cv.rate_kind AS cv_rate_kind
      FROM transactions t
      LEFT JOIN transaction_conversions cv ON cv.transaction_id = t.id
      $where
      ORDER BY t.occurred_at DESC, t.id DESC
      $page
    ''', parameters);

    final lines = _linesFor([for (final row in rows) row['id'] as String]);
    return [for (final row in rows) _activityItem(row, lines)];
  }

  /// When the earliest posted transaction happened, or null if there's none.
  DateTime? firstTransactionAt() {
    final at =
        _db
                .select('SELECT MIN(occurred_at) AS at FROM transactions')
                .single['at']
            as String?;
    return at == null ? null : DateTime.parse(at);
  }

  /// Changes whenever anything is written: here, or by another connection,
  /// as when a text is saved in the background. Equal values mean nothing
  /// read since can have changed.
  Object get dataVersion => (
    _db.select('SELECT total_changes() AS c').single['c'] as int,
    _db.select('PRAGMA data_version').single.values.first as int,
  );

  ({Object version, MoneyLinks links})? _moneyLinks;

  /// What month figures need to know beyond a transaction itself: which
  /// transfers move loan money, which payments repay a loan, which income is
  /// a loan payout, and what each correction corrects. Worked out again only
  /// after something is written, as several screens need it at once.
  MoneyLinks moneyLinks() {
    final version = dataVersion;
    if (_moneyLinks case (:final links, version: final at) when at == version) {
      return links;
    }
    final read = _readMoneyLinks();
    // Shared between callers, so none can change it for the others.
    final links = MoneyLinks(
      loanTransfers: Set.unmodifiable(read.loanTransfers),
      loanRepayments: Set.unmodifiable(read.loanRepayments),
      loanPayouts: Set.unmodifiable(read.loanPayouts),
      lentTransfers: Set.unmodifiable(read.lentTransfers),
      lendings: Set.unmodifiable(read.lendings),
      collections: Set.unmodifiable(read.collections),
      corrected: Map.unmodifiable(read.corrected),
      reversed: Map.unmodifiable(read.reversed),
    );
    _moneyLinks = (version: version, links: links);
    return links;
  }

  MoneyLinks _readMoneyLinks() {
    final lent = LoanDirection.lent.wire;
    Set<String> loanTransfers(String direction) => {
      if (_hasLentLoans || direction != lent)
        for (final row in _db.select('''
          SELECT DISTINCT e.transaction_id FROM ledger_entries e
          JOIN loans l ON l.ledger_account_id = e.ledger_account_id
          JOIN transactions t ON t.id = e.transaction_id
          WHERE t.type = 'TRANSFER'
            ${_hasLentLoans ? "AND l.direction = '$direction'" : ''}
          '''))
          row['transaction_id'] as String,
    };
    Set<String> repayments(String direction) => {
      if (_hasLentLoans || direction != lent)
        for (final row in _db.select(
          'SELECT r.transaction_id FROM loan_repayments r '
          'JOIN loans l ON l.id = r.loan_id '
          "${_hasLentLoans ? "WHERE l.direction = '$direction'" : ''}",
        ))
          row['transaction_id'] as String,
    };
    return MoneyLinks(
      loanTransfers: loanTransfers(LoanDirection.borrowed.wire),
      loanRepayments: repayments(LoanDirection.borrowed.wire),
      loanPayouts: {
        for (final row in _db.select('SELECT transaction_id FROM loan_payouts'))
          row['transaction_id'] as String,
      },
      lentTransfers: loanTransfers(LoanDirection.lent.wire),
      lendings: {
        if (_hasLentLoans)
          for (final row in _db.select(
            'SELECT transaction_id FROM loan_lendings',
          ))
            row['transaction_id'] as String,
      },
      collections: repayments(LoanDirection.lent.wire),
      corrected: {
        for (final row in _db.select('''
        SELECT t.id, o.id AS original_id, o.type AS original_type
        FROM transactions t
        JOIN transactions o ON o.id = t.reverses_transaction_id
      '''))
          row['id'] as String: (
            id: row['original_id'] as String,
            type: TransactionType.fromWire(row['original_type'] as String),
          ),
      },
      reversed: {
        for (final row in _db.select('''
        SELECT o.id,
               (SELECT SUM(amount_minor) FROM ledger_entries
                WHERE transaction_id = o.id AND amount_minor > 0) AS total,
               SUM(e.amount_minor) AS undone
        FROM transactions r
        JOIN transactions o ON o.id = r.reverses_transaction_id
        JOIN ledger_entries e ON e.transaction_id = r.id AND e.amount_minor > 0
        WHERE r.type = 'REVERSAL'
        GROUP BY o.id
      '''))
          row['id'] as String: (
            kept: (row['total'] as int) - (row['undone'] as int),
            total: row['total'] as int,
          ),
      },
    );
  }

  /// For transactions from [from] until [until] paid to a saved beneficiary,
  /// that beneficiary's ID and name, by transaction. A correction is its
  /// original's.
  Map<String, ({String id, String name})> beneficiariesBetween(
    DateTime from,
    DateTime until,
  ) => {
    for (final row in _db.select(
      '''
      SELECT t.id, b.id AS beneficiary_id, b.display_name
      FROM transactions t
      JOIN transactions o ON o.id = COALESCE(t.reverses_transaction_id, t.id)
      JOIN beneficiaries b ON b.id = o.beneficiary_id
      WHERE t.occurred_at >= ? AND t.occurred_at < ?
      ''',
      [from.toUtc().toIso8601String(), until.toUtc().toIso8601String()],
    ))
      row['id'] as String: (
        id: row['beneficiary_id'] as String,
        name: row['display_name'] as String,
      ),
  };

  /// What each transaction from [from] until [until] did to [accountIds]
  /// together, in each currency: below zero for money out. Money moved
  /// between them nets to nothing, and is left out. A reversal or refund
  /// names the transaction it corrects.
  List<
    ({String transactionId, String? correctsId, String currency, int netMinor})
  >
  movementsBetween(Set<String> accountIds, DateTime from, DateTime until) {
    if (accountIds.isEmpty) return const [];
    final marks = List.filled(accountIds.length, '?').join(', ');
    return [
      for (final row in _db.select(
        '''
        SELECT e.transaction_id, t.reverses_transaction_id, e.currency,
               SUM(e.amount_minor) AS net
        FROM ledger_entries e JOIN transactions t ON t.id = e.transaction_id
        WHERE t.occurred_at >= ? AND t.occurred_at < ?
          AND e.ledger_account_id IN ($marks)
        GROUP BY e.transaction_id, e.currency
        HAVING SUM(e.amount_minor) <> 0
        ''',
        [
          from.toUtc().toIso8601String(),
          until.toUtc().toIso8601String(),
          ...accountIds,
        ],
      ))
        (
          transactionId: row['transaction_id'] as String,
          correctsId: row['reverses_transaction_id'] as String?,
          currency: row['currency'] as String,
          netMinor: row['net'] as int,
        ),
    ];
  }

  /// Every transaction counted towards a planned payment.
  Set<String> plannedSettlementTransactions() => {
    for (final row in _db.select(
      'SELECT DISTINCT transaction_id FROM planned_settlements',
    ))
      row['transaction_id'] as String,
  };

  /// One posted transaction, as the screens show it.
  ActivityItem activityItem(String transactionId) {
    _requireTransaction(transactionId);
    return activities(transactionId: transactionId).single;
  }

  /// The reversals and refunds linked to a transaction, newest first.
  List<ActivityItem> correctionsOf(String transactionId) =>
      activities(correctsTransactionId: transactionId);

  /// What can still be corrected on a posted transaction.
  CorrectionOptions correctionOptions(String transactionId) {
    final row = _requireTransaction(transactionId);
    final type = TransactionType.fromWire(row['type'] as String);
    final entries = _entriesOf(transactionId);
    final currency = entries.first.currency;
    if (type == TransactionType.reversal || type == TransactionType.refund) {
      return CorrectionOptions(
        remainingMinor: 0,
        currency: currency,
        allowsPartial: false,
        canRefund: false,
      );
    }
    final total = entries
        .where((entry) => entry.amountMinor > 0)
        .fold(0, (sum, entry) => sum + entry.amountMinor);
    final remaining = total - _reversedSoFar(transactionId);
    final isSimple = entries.length == 2;
    return CorrectionOptions(
      remainingMinor: isSimple || remaining == total ? remaining : 0,
      currency: currency,
      allowsPartial: isSimple,
      canRefund:
          remaining > 0 &&
          (type == TransactionType.expense || type == TransactionType.payment),
    );
  }

  /// Active categories of one kind, with Uncategorized last.
  List<LedgerCategory> categories(
    LedgerAccountKind kind, {
    bool includeArchived = false,
  }) {
    final rows = _db.select(
      '''
      SELECT c.id, a.name, a.kind, a.system_key, c.icon_key, c.archived_at
      FROM categories c
      JOIN ledger_accounts a ON a.id = c.ledger_account_id
      WHERE a.kind = ? AND (? OR c.archived_at IS NULL) AND a.id <> ?
      ORDER BY a.system_key IS NOT NULL, a.name
      ''',
      [kind.wire, includeArchived ? 1 : 0, _fees],
    );
    return [for (final row in rows) _categoryFrom(row)];
  }

  /// How many times each category was spent on in the last [days] days, by
  /// category id. Payments reversed since don't count.
  Map<String, int> categoryUse({int days = 30}) => {
    for (final row in _db.select(
      '''
      SELECT c.id, COUNT(*) AS times
      FROM transactions t
      JOIN ledger_entries e ON e.transaction_id = t.id AND e.line = 'PRINCIPAL'
      JOIN categories c ON c.ledger_account_id = e.ledger_account_id
      WHERE t.type IN ('EXPENSE', 'PAYMENT')
        AND t.occurred_at >= ?
        AND NOT EXISTS (SELECT 1 FROM transactions r
                        WHERE r.reverses_transaction_id = t.id)
      GROUP BY c.id
      ''',
      [_now().toUtc().subtract(Duration(days: days)).toIso8601String()],
    ))
      row['id'] as String: row['times'] as int,
  };

  /// Reads a category even when archived, so history can still display it.
  LedgerCategory category(String id) {
    final rows = _db.select(
      '''
      SELECT c.id, a.name, a.kind, a.system_key, c.icon_key, c.archived_at
      FROM categories c JOIN ledger_accounts a ON a.id = c.ledger_account_id
      WHERE c.id = ?
    ''',
      [id],
    );
    if (rows.isEmpty) {
      throw const LedgerException(
        LedgerErrorCode.categoryNotFound,
        'This category no longer exists.',
      );
    }
    return _categoryFrom(rows.single);
  }

  LedgerCategory _categoryFrom(Row row) => LedgerCategory(
    id: row['id'] as String,
    name: row['name'] as String,
    kind: LedgerAccountKind.fromWire(row['kind'] as String),
    iconKey: row['icon_key'] as String,
    archivedAt: row['archived_at'] == null
        ? null
        : DateTime.parse(row['archived_at'] as String),
    isProtected: row['system_key'] != null,
  );

  /// Validates a new selection. Already-saved payments retain their category.
  void validatePaymentCategory(String? id) =>
      _categoryAccount(id, LedgerAccountKind.expense, _uncategorizedExpense);

  Map<String, List<ActivityLine>> _linesFor(List<String> transactionIds) {
    final lines = <String, List<ActivityLine>>{};
    const chunkSize = 500;
    for (var start = 0; start < transactionIds.length; start += chunkSize) {
      final end = (start + chunkSize).clamp(0, transactionIds.length);
      final chunk = transactionIds.sublist(start, end);
      final marks = List.filled(chunk.length, '?').join(', ');
      final rows = _db.select('''
        SELECT e.transaction_id, e.ledger_account_id, e.amount_minor,
               e.currency, e.line, a.name
        FROM ledger_entries e
        JOIN tracked_accounts t ON t.ledger_account_id = e.ledger_account_id
        JOIN ledger_accounts a ON a.id = e.ledger_account_id
        WHERE e.transaction_id IN ($marks)
        ORDER BY e.rowid
      ''', chunk);
      for (final row in rows) {
        (lines[row['transaction_id'] as String] ??= []).add(
          ActivityLine(
            accountId: row['ledger_account_id'] as String,
            accountName: row['name'] as String,
            amountMinor: row['amount_minor'] as int,
            currency: row['currency'] as String,
            isFee: row['line'] == 'FEE',
          ),
        );
      }
    }
    return lines;
  }

  ActivityItem _activityItem(Row row, Map<String, List<ActivityLine>> lines) {
    final id = row['id'] as String;
    return ActivityItem(
      id: id,
      reference: row['reference'] as String,
      providerReference: row['provider_reference'] as String?,
      type: TransactionType.fromWire(row['type'] as String),
      occurredAt: DateTime.parse(row['occurred_at'] as String),
      origin: TransactionOrigin.fromWire(row['origin'] as String),
      evidence: TransactionEvidence.fromWire(row['evidence'] as String),
      lines: lines[id] ?? const [],
      reversedMinor: row['reversed_minor'] as int,
      description: row['description'] as String?,
      note: row['note'] as String?,
      counterpartyName: row['counterparty_name'] as String?,
      counterpartyIdentifier: row['counterparty_identifier'] as String?,
      categoryId: row['category_id'] as String?,
      categoryName: row['category_name'] as String?,
      categoryIconKey: row['category_icon_key'] as String?,
      reversesTransactionId: row['reverses_transaction_id'] as String?,
      relatedTransactionId: row['related_transaction_id'] as String?,
      conversion: _conversionFrom(row),
      needsReview: row['needs_review'] == 1,
      messageSender: _messageSender(row),
      isTax: row['destination_kind'] == 'TAX',
      beneficiaryId: row['beneficiary_id'] as String?,
    );
  }

  /// Lets SQL compare numbers and names the way beneficiaries are matched.
  late final bool _payeeFunctions = () {
    for (final (name, key) in [
      ('recipient_number_key', recipientNumberKey),
      ('recipient_name_key', recipientNameKey),
    ]) {
      _db.createFunction(
        functionName: name,
        argumentCount: const AllowedArgumentCount(1),
        deterministic: true,
        function: (arguments) => key(arguments[0] as String?),
      );
    }
    return true;
  }();

  /// Who sent the message behind a transaction: the kind of message that
  /// recorded it, or, for a payment tunga started, the provider that confirmed
  /// it.
  String? _messageSender(Row row) {
    final source = row['message_source'] as String?;
    if (source != null) return senderIdFor(source);
    if (row['payment_intent_id'] == null ||
        row['evidence'] != TransactionEvidence.confirmedByMessage.wire) {
      return null;
    }
    final reference = row['provider_reference'] as String?;
    return senderIdFor(
      reference != null && reference.startsWith('bank-')
          ? 'bank transfer'
          : 'mtn',
    );
  }

  Conversion? _conversionFrom(Row row) {
    final originalCurrency = row['cv_original_currency'] as String?;
    if (originalCurrency == null) return null;
    final settledCurrency = row['cv_settled_currency'] as String;
    return Conversion(
      original: Money(row['cv_original_minor'] as int, originalCurrency),
      settled: Money(row['cv_settled_minor'] as int, settledCurrency),
      rate: ExchangeRate.tryParse(
        row['cv_rate_base'] as String,
        row['cv_rate_base'] == originalCurrency
            ? settledCurrency
            : originalCurrency,
        row['cv_rate'] as String,
      )!,
      kind: RateKind.fromWire(row['cv_rate_kind'] as String),
    );
  }

  /// Archives an account. Its balance leaves net worth, and its history stays.
  void archiveAccount(String accountId) {
    final account = _trackedRow(accountId);
    if (account['archived_at'] != null) {
      throw const LedgerException(
        LedgerErrorCode.accountAlreadyArchived,
        'This account is already archived.',
      );
    }
    _setArchived(accountId, _timestamp());
  }

  void unarchiveAccount(String accountId) {
    final account = _trackedRow(accountId);
    if (account['archived_at'] == null) {
      throw const LedgerException(
        LedgerErrorCode.accountNotArchived,
        'This account is not archived.',
      );
    }
    _setArchived(accountId, null);
  }

  /// Makes this the one favorite account, replacing any previous favorite. A
  /// favorite holds money and is active, so debts and archived accounts can't
  /// be one.
  void setFavorite(String accountId) {
    _inTransaction(() {
      final current = account(accountId);
      if (current.isArchived || current.kind == LedgerAccountKind.liability) {
        throw const LedgerException(
          LedgerErrorCode.cannotBeFavorite,
          'Only an active account that holds money can be your favorite.',
        );
      }
      if (current.isFavorite) return;
      final at = _timestamp();
      _db.execute(
        'UPDATE tracked_accounts SET is_favorite = 0, updated_at = ? '
        'WHERE is_favorite = 1',
        [at],
      );
      _db.execute(
        'UPDATE tracked_accounts SET is_favorite = 1, updated_at = ? '
        'WHERE ledger_account_id = ?',
        [at, accountId],
      );
      _audit('account', accountId, 'is_favorite', '0', '1', at);
    });
  }

  /// Stops this account being the favorite.
  void clearFavorite(String accountId) {
    _inTransaction(() {
      if (!account(accountId).isFavorite) return;
      final at = _timestamp();
      _db.execute(
        'UPDATE tracked_accounts SET is_favorite = 0, updated_at = ? '
        'WHERE ledger_account_id = ?',
        [at, accountId],
      );
      _audit('account', accountId, 'is_favorite', '1', '0', at);
    });
  }

  void _setArchived(String accountId, String? archivedAt) {
    final at = _timestamp();
    _inTransaction(() {
      // An archived account can't stay the favorite.
      _db.execute(
        'UPDATE tracked_accounts SET archived_at = ?, updated_at = ?, '
        'is_favorite = CASE WHEN ? IS NULL THEN is_favorite ELSE 0 END '
        'WHERE ledger_account_id = ?',
        [archivedAt, at, archivedAt, accountId],
      );
      _audit('account', accountId, 'archived_at', null, archivedAt, at);
    });
  }

  /// Tracked accounts with their balances, leaving out archived ones by default.
  List<TrackedAccount> accounts({bool includeArchived = false}) =>
      _selectAccounts(includeArchived ? '' : 'WHERE t.archived_at IS NULL');

  List<TrackedAccount> _selectAccounts(
    String where, [
    List<Object?> parameters = const [],
  ]) {
    final rows = _db.select('''
      SELECT a.id, a.name, a.kind, a.currency, t.account_type, t.institution,
             t.masked_identifier, t.archived_at, t.is_favorite, t.in_net_worth,
             t.credit_limit_minor, f.provider,
             COALESCE((SELECT SUM(e.amount_minor) FROM ledger_entries e
                       WHERE e.ledger_account_id = a.id), 0) AS total
      FROM tracked_accounts t
      JOIN ledger_accounts a ON a.id = t.ledger_account_id
      LEFT JOIN funding_sources f
        ON f.ledger_account_id = t.ledger_account_id AND f.enabled = 1
      $where
      ORDER BY t.sort_order IS NULL, t.sort_order, a.name, a.id
    ''', parameters);
    return [
      for (final row in rows)
        TrackedAccount(
          id: row['id'] as String,
          name: row['name'] as String,
          kind: LedgerAccountKind.fromWire(row['kind'] as String),
          type: TrackedAccountType.fromWire(row['account_type'] as String),
          currency: row['currency'] as String,
          balanceMinor: _displayBalance(
            LedgerAccountKind.fromWire(row['kind'] as String),
            row['total'] as int,
          ),
          institution: row['institution'] as String?,
          maskedIdentifier: row['masked_identifier'] as String?,
          archivedAt: _parseTime(row['archived_at'] as String?),
          fundingProvider:
              row['provider'] != null &&
                  fundingProviderMatchesAccount(
                    provider: row['provider'] as String,
                    type: TrackedAccountType.fromWire(
                      row['account_type'] as String,
                    ),
                    currency: row['currency'] as String,
                    institution: row['institution'] as String?,
                  )
              ? row['provider'] as String
              : null,
          isFavorite: row['is_favorite'] == 1,
          countsInNetWorth: row['in_net_worth'] == 1,
          creditLimitMinor: row['credit_limit_minor'] as int?,
        ),
    ];
  }

  /// The balance as a person reads it: what an asset holds, or what a
  /// liability owes. Archived accounts keep their balance.
  int balanceOf(String accountId) {
    final account = _trackedRow(accountId);
    final total =
        _db.select(
              'SELECT COALESCE(SUM(amount_minor), 0) AS total FROM ledger_entries '
              'WHERE ledger_account_id = ?',
              [accountId],
            ).first['total']
            as int;
    return _displayBalance(
      LedgerAccountKind.fromWire(account['kind'] as String),
      total,
    );
  }

  int _displayBalance(LedgerAccountKind kind, int total) =>
      kind == LedgerAccountKind.liability ? -total : total;

  /// Net worth per currency, leaving out archived accounts and those marked
  /// not to count. Amounts in different
  /// currencies aren't added together. A liability's negative entries reduce
  /// the total.
  /// Net worth as it stood just before [until], per currency, counted the way
  /// [netWorth] counts now: the accounts in net worth today and the loans
  /// still active, from what was recorded before then.
  Map<String, int> netWorthAt(DateTime until) {
    final at = until.toUtc().toIso8601String();
    final totals = <String, int>{};
    for (final query in [
      '''
      SELECT a.currency AS currency, COALESCE(SUM(e.amount_minor), 0) AS total
      FROM tracked_accounts t
      JOIN ledger_accounts a ON a.id = t.ledger_account_id
      JOIN ledger_entries e ON e.ledger_account_id = a.id
      JOIN transactions x ON x.id = e.transaction_id
      WHERE t.archived_at IS NULL AND t.in_net_worth = 1 AND x.occurred_at < ?
      GROUP BY a.currency
      ''',
      '''
      SELECT a.currency AS currency, COALESCE(SUM(e.amount_minor), 0) AS total
      FROM loans l
      JOIN ledger_accounts a ON a.id = l.ledger_account_id
      JOIN ledger_entries e ON e.ledger_account_id = a.id
      JOIN transactions x ON x.id = e.transaction_id
      WHERE l.status = 'ACTIVE' AND x.occurred_at < ?
      GROUP BY a.currency
      ''',
    ]) {
      for (final row in _db.select(query, [at])) {
        final currency = row['currency'] as String;
        totals[currency] = (totals[currency] ?? 0) + (row['total'] as int);
      }
    }
    return totals;
  }

  Map<String, int> netWorth() {
    final rows = _db.select('''
      SELECT a.currency AS currency,
             COALESCE(SUM(e.amount_minor), 0) AS total
      FROM tracked_accounts t
      JOIN ledger_accounts a ON a.id = t.ledger_account_id
      LEFT JOIN ledger_entries e ON e.ledger_account_id = a.id
      WHERE t.archived_at IS NULL AND t.in_net_worth = 1
      GROUP BY a.currency
      ORDER BY a.currency
    ''');
    final totals = {
      for (final row in rows) row['currency'] as String: row['total'] as int,
    };
    // Active loans are money owed, though they aren't accounts.
    for (final row in _db.select('''
      SELECT a.currency AS currency, COALESCE(SUM(e.amount_minor), 0) AS total
      FROM loans l
      JOIN ledger_accounts a ON a.id = l.ledger_account_id
      LEFT JOIN ledger_entries e ON e.ledger_account_id = a.id
      WHERE l.status = 'ACTIVE'
      GROUP BY a.currency
    ''')) {
      final currency = row['currency'] as String;
      totals[currency] = (totals[currency] ?? 0) + (row['total'] as int);
    }
    return Map.fromEntries(
      totals.entries.toList()..sort((x, y) => x.key.compareTo(y.key)),
    );
  }

  /// What the person holds per currency, leaving out money owed, archived
  /// accounts, and those marked not to count in net worth.
  Map<String, int> totalBalance() {
    final rows = _db.select(
      '''
      SELECT a.currency AS currency,
             COALESCE(SUM(e.amount_minor), 0) AS total
      FROM tracked_accounts t
      JOIN ledger_accounts a ON a.id = t.ledger_account_id
      LEFT JOIN ledger_entries e ON e.ledger_account_id = a.id
      WHERE t.archived_at IS NULL AND t.in_net_worth = 1 AND a.kind = ?
      GROUP BY a.currency
      ORDER BY a.currency
      ''',
      [LedgerAccountKind.asset.wire],
    );
    return {
      for (final row in rows) row['currency'] as String: row['total'] as int,
    };
  }

  // -------------------------------------------------------------- Categories

  /// Creates an income or expense category and returns its ID.
  String createCategory({
    required String name,
    required LedgerAccountKind kind,
    String iconKey = 'category',
  }) {
    if (kind != LedgerAccountKind.income && kind != LedgerAccountKind.expense) {
      throw const LedgerException(
        LedgerErrorCode.categoryKindMismatch,
        'A category must be for income or expenses.',
      );
    }
    final id = _newId();
    final accountId = _newId();
    final at = _timestamp();
    _inTransaction(() {
      final cleanName = _categoryName(name, kind);
      _requireCategoryIcon(iconKey);
      _db.execute(
        'INSERT INTO ledger_accounts (id, kind, name, created_at) '
        'VALUES (?, ?, ?, ?)',
        [accountId, kind.wire, cleanName, at],
      );
      _db.execute(
        'INSERT INTO categories (id, ledger_account_id, updated_at, icon_key) '
        'VALUES (?, ?, ?, ?)',
        [id, accountId, at, iconKey],
      );
      _audit('category', id, 'name', null, cleanName, at);
      _audit('category', id, 'icon_key', null, iconKey, at);
    });
    return id;
  }

  void updateCategory({
    required String categoryId,
    required String name,
    required String iconKey,
  }) => _inTransaction(() {
    final current = category(categoryId);
    _requireEditableCategory(current);
    final cleanName = _categoryName(name, current.kind, except: categoryId);
    _requireCategoryIcon(iconKey);
    final at = _timestamp();
    if (current.name != cleanName) {
      _db.execute(
        'UPDATE ledger_accounts SET name = ? WHERE id = '
        '(SELECT ledger_account_id FROM categories WHERE id = ?)',
        [cleanName, categoryId],
      );
      _audit('category', categoryId, 'name', current.name, cleanName, at);
    }
    if (current.iconKey != iconKey) {
      _audit('category', categoryId, 'icon_key', current.iconKey, iconKey, at);
    }
    _db.execute(
      'UPDATE categories SET icon_key = ?, updated_at = ? WHERE id = ?',
      [iconKey, at, categoryId],
    );
  });

  void archiveCategory(String id) => _setCategoryArchived(id, true);
  void restoreCategory(String id) => _setCategoryArchived(id, false);

  void _setCategoryArchived(String id, bool archived) => _inTransaction(() {
    final current = category(id);
    _requireEditableCategory(current);
    if (current.isArchived == archived) return;
    if (!archived) _categoryName(current.name, current.kind, except: id);
    final at = _timestamp();
    final value = archived ? at : null;
    _db.execute(
      'UPDATE categories SET archived_at = ?, updated_at = ? WHERE id = ?',
      [value, at, id],
    );
    _audit(
      'category',
      id,
      'archived_at',
      current.archivedAt?.toUtc().toIso8601String(),
      value,
      at,
    );
  });

  void _requireEditableCategory(LedgerCategory category) {
    if (category.isProtected) {
      throw const LedgerException(
        LedgerErrorCode.protectedCategory,
        'This built-in fallback category cannot be changed.',
      );
    }
  }

  void _requireCategoryIcon(String key) {
    if (!categoryIconKeys.contains(key)) {
      throw const LedgerException(
        LedgerErrorCode.invalidCategoryIcon,
        'Choose an icon from the collection.',
      );
    }
  }

  String _categoryName(String name, LedgerAccountKind kind, {String? except}) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw const LedgerException(
        LedgerErrorCode.invalidName,
        'A category needs a name.',
      );
    }
    // Check archived categories too: restoring must never create ambiguity.
    if (categories(kind, includeArchived: true).any(
      (c) =>
          c.id != except && c.name.trim().toLowerCase() == clean.toLowerCase(),
    )) {
      throw const LedgerException(
        LedgerErrorCode.duplicateCategoryName,
        'A category with this name already exists, including archived categories.',
      );
    }
    return clean;
  }

  // ----------------------------------------------------------------- Posting

  /// Records money received into [accountId].
  String recordIncome({
    required String accountId,
    required int amountMinor,
    required String idempotencyKey,
    String? categoryId,
    DateTime? occurredAt,
    String? description,
    String? note,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    _requirePositive(amountMinor);
    final currency = _requireActiveAccount(accountId);
    final category = _categoryAccount(
      categoryId,
      LedgerAccountKind.income,
      _uncategorizedIncome,
    );
    return _post(
      type: TransactionType.income,
      occurredAt: occurredAt,
      description: description,
      note: note,
      idempotencyKey: idempotencyKey,
      entries: [
        _NewEntry(accountId, amountMinor, currency),
        _NewEntry(category, -amountMinor, currency),
      ],
    );
  });

  /// Records spending from [accountId].
  String recordExpense({
    required String accountId,
    required int amountMinor,
    required String idempotencyKey,
    String? categoryId,
    DateTime? occurredAt,
    String? description,
    String? note,
  }) => _postOutgoing(
    // The app no longer records these: spending is always a payment, with who
    // it went to. Transactions already saved as expenses stay as they are.
    type: TransactionType.expense,
    accountId: accountId,
    amountMinor: amountMinor,
    idempotencyKey: idempotencyKey,
    categoryId: categoryId,
    occurredAt: occurredAt,
    description: description,
    note: note,
  );

  /// Records a payment made outside the app, with who it went to.
  ///
  /// The recipient's name and destination are copied onto the transaction, so
  /// editing a beneficiary later doesn't change history. A known fee posts in
  /// the same transaction.
  String recordManualPayment({
    required String accountId,
    required int amountMinor,
    required String idempotencyKey,
    String? categoryId,
    String? beneficiaryId,
    String? counterpartyName,
    String? counterpartyIdentifier,
    int feeMinor = 0,
    Money? originalAmount,
    String? manualRate,
    String? manualRateBase,
    DateTime? occurredAt,
    String? description,
    String? note,
  }) => _postOutgoing(
    type: TransactionType.payment,
    originalAmount: originalAmount,
    manualRate: manualRate,
    manualRateBase: manualRateBase,
    accountId: accountId,
    amountMinor: amountMinor,
    idempotencyKey: idempotencyKey,
    categoryId: categoryId,
    beneficiaryId: beneficiaryId,
    counterpartyName: counterpartyName,
    counterpartyIdentifier: counterpartyIdentifier,
    feeMinor: feeMinor,
    occurredAt: occurredAt,
    description: description,
    note: note,
  );

  String _postOutgoing({
    required TransactionType type,
    required String accountId,
    required int amountMinor,
    required String idempotencyKey,
    String? categoryId,
    String? beneficiaryId,
    String? counterpartyName,
    String? counterpartyIdentifier,
    int feeMinor = 0,
    Money? originalAmount,
    String? manualRate,
    String? manualRateBase,
    DateTime? occurredAt,
    String? description,
    String? note,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    _requirePositive(amountMinor);
    if (feeMinor < 0) {
      throw const LedgerException(
        LedgerErrorCode.invalidAmount,
        'A fee can\'t be negative.',
      );
    }
    final currency = _requireActiveAccount(accountId);
    final category = _categoryAccount(
      categoryId,
      LedgerAccountKind.expense,
      _uncategorizedExpense,
    );
    // Paid in another currency: the account is charged in its own, and what it
    // was in the other is kept with the rate.
    final conversion = originalAmount == null
        ? null
        : _conversion(
            original: originalAmount,
            settled: Money(amountMinor, currency),
            manualRate: manualRate,
            manualRateBase: manualRateBase,
          );
    final id = _post(
      type: type,
      occurredAt: occurredAt,
      description: description,
      note: note,
      beneficiaryId: beneficiaryId,
      counterpartyName: counterpartyName,
      counterpartyIdentifier: counterpartyIdentifier,
      idempotencyKey: idempotencyKey,
      entries: [
        _NewEntry(accountId, -amountMinor, currency),
        _NewEntry(category, amountMinor, currency),
        if (feeMinor > 0) ...[
          _NewEntry(accountId, -feeMinor, currency, isFee: true),
          _NewEntry(_fees, feeMinor, currency, isFee: true),
        ],
      ],
    );
    if (conversion != null) _recordConversion(id, conversion);
    return id;
  });

  /// Posts a payment made through tunga, once, with the payment's reference.
  ///
  /// Only the payment orchestrator calls this. Paying the person's own account
  /// is a transfer, so it doesn't count as spending. Either account may have
  /// since been archived, because the money has already moved.
  String postInitiatedPayment({
    required String intentId,
    required String reference,
    required String accountId,
    required int amountMinor,
    required TransactionEvidence evidence,
    int feeMinor = 0,
    String? categoryId,
    String? beneficiaryId,
    String? counterpartyName,
    String? counterpartyIdentifier,
    String? destinationAccountId,
    DateTime? occurredAt,
    String? note,
  }) => _inTransaction(() {
    final idempotencyKey = 'intent:$intentId';
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    _requirePositive(amountMinor);
    final currency =
        _db.select('SELECT currency FROM ledger_accounts WHERE id = ?', [
              accountId,
            ]).first['currency']
            as String;
    final String otherSide;
    if (destinationAccountId == null) {
      otherSide = _categoryAccount(
        categoryId,
        LedgerAccountKind.expense,
        _uncategorizedExpense,
        allowArchived: true,
      );
    } else {
      if (_trackedRow(destinationAccountId)['currency'] != currency) {
        throw const LedgerException(
          LedgerErrorCode.currencyMismatch,
          'A payment can only reach an account in the same currency.',
        );
      }
      otherSide = destinationAccountId;
    }
    return _post(
      type: destinationAccountId == null
          ? TransactionType.payment
          : TransactionType.transfer,
      occurredAt: occurredAt,
      note: note,
      beneficiaryId: beneficiaryId,
      counterpartyName: counterpartyName,
      counterpartyIdentifier: counterpartyIdentifier,
      idempotencyKey: idempotencyKey,
      reference: reference,
      paymentIntentId: intentId,
      origin: TransactionOrigin.initiated,
      evidence: evidence,
      entries: [
        _NewEntry(accountId, -amountMinor, currency),
        _NewEntry(otherSide, amountMinor, currency),
        if (feeMinor > 0) ...[
          _NewEntry(accountId, -feeMinor, currency, isFee: true),
          _NewEntry(_fees, feeMinor, currency, isFee: true),
        ],
      ],
    );
  });

  /// Records money a provider's message says moved outside tunga. With both
  /// accounts it's a transfer, and with one it's money received or spent.
  String recordFromMessage({
    required int amountMinor,
    required String idempotencyKey,
    required String feeAccountId,
    String? fromAccountId,
    String? toAccountId,
    int feeMinor = 0,
    String? categoryId,
    DateTime? occurredAt,
    String? counterpartyName,
    String? counterpartyIdentifier,
    String? description,
    Money? originalAmount,
    bool isEstimate = false,
    bool needsReview = false,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    _requirePositive(amountMinor);
    final currency = _requireActiveAccount(fromAccountId ?? toAccountId!);
    final id = _post(
      type: fromAccountId == null
          ? TransactionType.income
          : toAccountId == null
          ? TransactionType.payment
          : TransactionType.transfer,
      occurredAt: occurredAt,
      counterpartyName: counterpartyName,
      counterpartyIdentifier: counterpartyIdentifier,
      description: description,
      idempotencyKey: idempotencyKey,
      reference: newUniqueReference(),
      origin: TransactionOrigin.imported,
      evidence: TransactionEvidence.confirmedByMessage,
      entries: [
        _NewEntry(
          fromAccountId ??
              _categoryAccount(
                null,
                LedgerAccountKind.income,
                _uncategorizedIncome,
              ),
          -amountMinor,
          currency,
        ),
        _NewEntry(
          toAccountId ??
              _categoryAccount(
                categoryId,
                LedgerAccountKind.expense,
                _uncategorizedExpense,
              ),
          amountMinor,
          currency,
        ),
        if (feeMinor > 0) ...[
          _NewEntry(feeAccountId, -feeMinor, currency, isFee: true),
          _NewEntry(_fees, feeMinor, currency, isFee: true),
        ],
      ],
    );
    if (originalAmount != null) {
      _recordConversion(
        id,
        _conversionFromText(
          originalAmount,
          Money(amountMinor, currency),
          isEstimate: isEstimate,
        ),
      );
    }
    if (needsReview) {
      _db.execute(
        'INSERT INTO message_reviews (transaction_id, flagged_at) VALUES (?, ?)',
        [id, _timestamp()],
      );
    }
    return id;
  });

  /// An estimate's rate is the published one, not what the bank used.
  Conversion _conversionFromText(
    Money original,
    Money settled, {
    required bool isEstimate,
  }) => Conversion(
    original: original,
    settled: settled,
    rate: ExchangeRate.fromAmounts(original, settled).readable,
    kind: isEstimate ? RateKind.reference : RateKind.actual,
  );

  static final RegExp _cardKey = RegExp(
    r'^message:card-\d{4}-.+-([A-Z]{3})-(\d+)$',
  );

  /// Gives card purchases recorded from texts before tunga kept it the amount
  /// in the currency they were paid in, which their key has. Says how many.
  int keepCardCurrencies() => _inTransaction(() {
    var kept = 0;
    for (final row in _db.select('''
      SELECT t.id, t.idempotency_key, t.created_at,
             e.currency, -SUM(e.amount_minor) AS settled
      FROM transactions t
      JOIN ledger_entries e ON e.transaction_id = t.id
      JOIN tracked_accounts a ON a.ledger_account_id = e.ledger_account_id
      WHERE t.origin = 'IMPORTED' AND t.type = 'PAYMENT'
        AND substr(t.idempotency_key, 1, 13) = 'message:card-'
        AND e.line = 'PRINCIPAL'
        AND NOT EXISTS (SELECT 1 FROM transaction_conversions c
                        WHERE c.transaction_id = t.id)
      GROUP BY t.id, e.currency
    ''')) {
      final match = _cardKey.firstMatch(row['idempotency_key'] as String);
      if (match == null) continue;
      final original = Money(int.parse(match.group(2)!), match.group(1)!);
      final settled = Money(row['settled'] as int, row['currency'] as String);
      if (original.currency == settled.currency ||
          original.minor <= 0 ||
          settled.minor <= 0 ||
          !isSupportedCurrency(original.currency)) {
        continue;
      }
      final published = rates.asOf(
        original.currency,
        settled.currency,
        DateTime.parse(row['created_at'] as String),
      );
      _recordConversion(
        row['id'] as String,
        _conversionFromText(
          original,
          settled,
          isEstimate: published?.rate.convert(original).minor == settled.minor,
        ),
      );
      kept++;
    }
    return kept;
  });

  /// Records a charge from a provider's message about money already recorded.
  String recordFeeFromMessage({
    required String accountId,
    required int feeMinor,
    required String idempotencyKey,
    DateTime? occurredAt,
    String? relatedTransactionId,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    _requirePositive(feeMinor);
    final currency = _requireActiveAccount(accountId);
    return _post(
      type: TransactionType.fee,
      occurredAt: occurredAt,
      idempotencyKey: idempotencyKey,
      relatedTransactionId: relatedTransactionId,
      reference: newUniqueReference(),
      origin: TransactionOrigin.imported,
      evidence: TransactionEvidence.confirmedByMessage,
      entries: [
        _NewEntry(accountId, -feeMinor, currency, isFee: true),
        _NewEntry(_fees, feeMinor, currency, isFee: true),
      ],
    );
  });

  /// Reconciles a posted payment's fee to the amount confirmed by a message.
  /// The original stays sealed; a signed, linked fee correction records the
  /// difference once. Archived accounts still receive this historical change.
  void reconcileInitiatedPaymentFee({
    required String intentId,
    required int feeMinor,
    required DateTime occurredAt,
  }) => _inTransaction(() {
    if (feeMinor < 0) {
      throw const LedgerException(
        LedgerErrorCode.invalidAmount,
        'A fee can\'t be negative.',
      );
    }
    final key = 'intent-fee:$intentId';
    if (_existing(key) != null) return;
    final intent = _db.select(
      'SELECT source_account_id FROM payment_intents WHERE id = ?',
      [intentId],
    ).single;
    final original =
        _db.select('SELECT id FROM transactions WHERE payment_intent_id = ?', [
              intentId,
            ]).single['id']
            as String;
    final accountId = intent['source_account_id'] as String;
    final fee = _entriesOf(original)
        .where((entry) => entry.isFee && entry.ledgerAccountId == accountId)
        .fold(0, (sum, entry) => sum - entry.amountMinor);
    final delta = feeMinor - fee;
    if (delta == 0) return;
    final currency = _trackedRow(accountId)['currency'] as String;
    _post(
      type: TransactionType.fee,
      occurredAt: occurredAt,
      description: 'Payment fee correction',
      relatedTransactionId: original,
      idempotencyKey: key,
      origin: TransactionOrigin.imported,
      evidence: TransactionEvidence.confirmedByMessage,
      entries: [
        _NewEntry(accountId, -delta, currency, isFee: true),
        _NewEntry(_fees, delta, currency, isFee: true),
      ],
    );
  });

  /// Reconciles a posted payment's amount to what a message says was paid,
  /// as for a tax, whose amount Rwanda Revenue decides. The original stays
  /// sealed; a linked payment of the difference, on the same side, records it
  /// once.
  void reconcileInitiatedPaymentAmount({
    required String intentId,
    required int amountMinor,
    required DateTime occurredAt,
  }) => _inTransaction(() {
    _requirePositive(amountMinor);
    final key = 'intent-amount:$intentId';
    if (_existing(key) != null) return;
    final accountId =
        _db.select(
              'SELECT source_account_id FROM payment_intents WHERE id = ?',
              [intentId],
            ).single['source_account_id']
            as String;
    final original =
        _db.select('SELECT id FROM transactions WHERE payment_intent_id = ?', [
              intentId,
            ]).single['id']
            as String;
    final principal = _entriesOf(original).where((entry) => !entry.isFee);
    final paid = principal
        .where((entry) => entry.ledgerAccountId == accountId)
        .fold(0, (sum, entry) => sum - entry.amountMinor);
    final otherSide = principal
        .firstWhere((entry) => entry.ledgerAccountId != accountId)
        .ledgerAccountId;
    final delta = amountMinor - paid;
    if (delta == 0) return;
    final currency = _trackedRow(accountId)['currency'] as String;
    _post(
      type: TransactionType.payment,
      occurredAt: occurredAt,
      description: 'Payment amount correction',
      relatedTransactionId: original,
      idempotencyKey: key,
      origin: TransactionOrigin.imported,
      evidence: TransactionEvidence.confirmedByMessage,
      entries: [
        _NewEntry(accountId, -delta, currency),
        _NewEntry(otherSide, delta, currency),
      ],
    );
  });

  /// When [accountId] was added.
  DateTime accountOpenedAt(String accountId) => DateTime.parse(
    _db.select('SELECT created_at FROM ledger_accounts WHERE id = ?', [
          accountId,
        ]).first['created_at']
        as String,
  );

  bool hasTransactionWithKey(String idempotencyKey) =>
      _existing(idempotencyKey) != null;

  /// The movement of [amountMinor] (negative for money out) on [accountId]
  /// within [within] of [around] that no provider message has answered for on
  /// this account yet, if there is one. Opening balances, adjustments, and
  /// anything reversed don't count. With [enteredByHandOrTransferOnly],
  /// something a provider's message recorded as money received or spent
  /// doesn't count either.
  String? recentMovement({
    required String accountId,
    required int amountMinor,
    required DateTime around,
    required Duration within,
    bool enteredByHandOrTransferOnly = false,
    String? source,
    String? unclaimedOnAccountId,
    String? unclaimedOnSource,
  }) {
    final rows = _db.select(
      '''
    SELECT t.id FROM ledger_entries e
    JOIN transactions t ON t.id = e.transaction_id
    WHERE e.ledger_account_id = ?
      AND e.amount_minor = ?
      AND e.line = 'PRINCIPAL'
      AND t.type IN (?, ?, ?, ?)
      AND t.occurred_at >= ?
      AND t.occurred_at <= ?
      AND NOT EXISTS (
        SELECT 1 FROM transactions r WHERE r.reverses_transaction_id = t.id
      )
      AND NOT EXISTS (
        SELECT 1 FROM message_claims c
        WHERE c.transaction_id = t.id AND c.account_id = ? AND c.source = ?
      )
      AND NOT EXISTS (
        SELECT 1 FROM message_claims c2
        WHERE c2.transaction_id = t.id AND c2.account_id = ? AND c2.source = ?
      )
      AND (? = 0 OR t.origin <> ? OR t.type = ?)
    ORDER BY abs(julianday(t.occurred_at) - julianday(?))
    LIMIT 1
    ''',
      [
        accountId,
        amountMinor,
        TransactionType.income.wire,
        TransactionType.expense.wire,
        TransactionType.payment.wire,
        TransactionType.transfer.wire,
        around.subtract(within).toUtc().toIso8601String(),
        around.add(within).toUtc().toIso8601String(),
        accountId,
        // With no kind, a message's claim doesn't matter.
        source ?? '',
        unclaimedOnAccountId ?? '',
        unclaimedOnSource ?? '',
        if (enteredByHandOrTransferOnly) 1 else 0,
        TransactionOrigin.imported.wire,
        TransactionType.transfer.wire,
        around.toUtc().toIso8601String(),
      ],
    );
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  /// The message under [messageKey], of kind [source], answers for
  /// [transactionId] on [accountId], so no other message of that kind can.
  void claimMovement({
    required String transactionId,
    required String accountId,
    required String messageKey,
    required String source,
  }) => _db.execute(
    'INSERT OR IGNORE INTO message_claims '
    '(transaction_id, account_id, message_key, source) VALUES (?, ?, ?, ?)',
    [transactionId, accountId, messageKey, source],
  );

  /// The transaction the message under [messageKey] answered for, if any.
  String? claimedTransaction(String messageKey) =>
      _db.select(
            'SELECT transaction_id FROM message_claims WHERE message_key = ? '
            'LIMIT 1',
            [messageKey],
          ).firstOrNull?['transaction_id']
          as String?;

  /// Makes [transactionId] the transfer it turned out to be, once a text
  /// about [accountId] shows the money it records as paid or received moved
  /// between two of the person's own accounts. [isOutgoing] and [amountMinor]
  /// are as that text tells it, for [accountId]; [occurredAt], when that text
  /// gives the time, replaces a time only the day was known for.
  ///
  /// Only a transaction recorded from a text, still waiting for review, not
  /// started in tunga and linked to nothing else changes: its category side
  /// moves to [accountId]. Amounts and fees stay. False when it can't.
  bool mergeIntoTransfer({
    required String transactionId,
    required String accountId,
    required bool isOutgoing,
    required int amountMinor,
    DateTime? occurredAt,
  }) => _inTransaction(() {
    final rows = _db.select(
      '''
      SELECT t.type, t.origin, t.payment_intent_id, t.occurred_at,
        EXISTS (SELECT 1 FROM message_reviews r
                WHERE r.transaction_id = t.id) AS unreviewed,
        EXISTS (SELECT 1 FROM transactions c
                WHERE c.reverses_transaction_id = t.id
                   OR c.related_transaction_id = t.id) AS corrected,
        EXISTS (SELECT 1 FROM loan_repayments WHERE transaction_id = t.id
                UNION ALL SELECT 1 FROM loan_lendings WHERE transaction_id = t.id
                UNION ALL SELECT 1 FROM loan_payouts WHERE transaction_id = t.id
                UNION ALL SELECT 1 FROM planned_settlements
                          WHERE transaction_id = t.id
                UNION ALL SELECT 1 FROM planned_auto_links
                          WHERE transaction_id = t.id
                UNION ALL SELECT 1 FROM transaction_conversions
                          WHERE transaction_id = t.id
                UNION ALL SELECT 1 FROM message_estimates
                          WHERE transaction_id = t.id) AS linked
      FROM transactions t WHERE t.id = ?
      ''',
      [transactionId],
    );
    if (rows.isEmpty) return false;
    final row = rows.single;
    // Money out of [accountId] went into the other account, so the other
    // text recorded it as received there, and the other way round.
    final expected = isOutgoing
        ? TransactionType.income.wire
        : TransactionType.payment.wire;
    if (row['type'] != expected ||
        row['origin'] != TransactionOrigin.imported.wire ||
        row['payment_intent_id'] != null ||
        row['unreviewed'] != 1 ||
        row['corrected'] == 1 ||
        row['linked'] == 1) {
      return false;
    }
    final principal = _db.select(
      '''
      SELECT e.id, e.ledger_account_id, e.amount_minor, e.currency, a.kind,
        EXISTS (SELECT 1 FROM tracked_accounts k
                WHERE k.ledger_account_id = e.ledger_account_id) AS tracked
      FROM ledger_entries e
      JOIN ledger_accounts a ON a.id = e.ledger_account_id
      WHERE e.transaction_id = ? AND e.line = 'PRINCIPAL'
      ''',
      [transactionId],
    );
    if (principal.length != 2) return false;
    final category = principal
        .where(
          (e) =>
              e['kind'] == LedgerAccountKind.income.wire ||
              e['kind'] == LedgerAccountKind.expense.wire,
        )
        .firstOrNull;
    final own = principal.where((e) => e['tracked'] == 1).firstOrNull;
    if (category == null ||
        own == null ||
        own['ledger_account_id'] == accountId ||
        (own['amount_minor'] as int).abs() != amountMinor ||
        _trackedRow(accountId)['currency'] != own['currency']) {
      return false;
    }
    final at = _timestamp();
    final when = occurredAt?.toUtc().toIso8601String();
    _db.execute(
      'UPDATE transactions SET type = ?, occurred_at = COALESCE(?, occurred_at), '
      'updated_at = ? WHERE id = ?',
      [TransactionType.transfer.wire, when, at, transactionId],
    );
    _db.execute(
      'UPDATE ledger_entries SET ledger_account_id = ? WHERE id = ?',
      [accountId, category['id']],
    );
    _audit(
      'transaction',
      transactionId,
      'type',
      row['type'] as String,
      TransactionType.transfer.wire,
      at,
    );
    _audit(
      'transaction',
      transactionId,
      'account',
      category['ledger_account_id'] as String,
      accountId,
      at,
    );
    if (when != null) {
      _audit(
        'transaction',
        transactionId,
        'occurredAt',
        row['occurred_at'] as String,
        when,
        at,
      );
    }
    return true;
  });

  /// Whether the message under [messageKey] already answered for a movement.
  bool hasClaim(String messageKey) => _db.select(
    'SELECT 1 FROM message_claims WHERE message_key = ? LIMIT 1',
    [messageKey],
  ).isNotEmpty;

  /// The fee already recorded on [accountId] for [transactionId], in it or
  /// in a fee recorded later for it.
  int feeRecordedOn(String transactionId, String accountId) =>
      -(_db
              .select(
                '''
      SELECT COALESCE(SUM(e.amount_minor), 0) AS fee FROM ledger_entries e
      JOIN transactions t ON t.id = e.transaction_id
      WHERE e.ledger_account_id = ? AND e.line = 'FEE'
        AND (t.id = ? OR (t.related_transaction_id = ? AND t.type = ?))
      ''',
                [
                  accountId,
                  transactionId,
                  transactionId,
                  TransactionType.fee.wire,
                ],
              )
              .first['fee']
          as int);

  /// Whether [amountMinor] (negative for money out) already moved on
  /// [accountId] within [within] of [around]. Opening balances, adjustments,
  /// and anything reversed don't count.
  ///
  /// With [enteredByHandOrTransferOnly], something a provider's message
  /// recorded as money received or spent doesn't count either.
  bool hasRecentMovement({
    required String accountId,
    required int amountMinor,
    required DateTime around,
    required Duration within,
    bool enteredByHandOrTransferOnly = false,
  }) => _db
      .select(
        '''
    SELECT 1 FROM ledger_entries e
    JOIN transactions t ON t.id = e.transaction_id
    WHERE e.ledger_account_id = ?
      AND e.amount_minor = ?
      AND e.line = 'PRINCIPAL'
      AND t.type IN (?, ?, ?, ?)
      AND t.occurred_at >= ?
      AND t.occurred_at <= ?
      AND NOT EXISTS (
        SELECT 1 FROM transactions r WHERE r.reverses_transaction_id = t.id
      )
      AND (? = 0 OR t.origin <> ? OR t.type = ?)
    LIMIT 1
    ''',
        [
          accountId,
          amountMinor,
          TransactionType.income.wire,
          TransactionType.expense.wire,
          TransactionType.payment.wire,
          TransactionType.transfer.wire,
          around.subtract(within).toUtc().toIso8601String(),
          around.add(within).toUtc().toIso8601String(),
          if (enteredByHandOrTransferOnly) 1 else 0,
          TransactionOrigin.imported.wire,
          TransactionType.transfer.wire,
        ],
      )
      .isNotEmpty;

  /// Changes what supports a posted transaction, keeping an audit trail. The
  /// money doesn't change.
  void updateEvidence(String transactionId, TransactionEvidence evidence) {
    _inTransaction(() {
      final row = _requireTransaction(transactionId);
      final at = _timestamp();
      final current = row['evidence'] as String;
      if (current == evidence.wire) return;
      _db.execute(
        'UPDATE transactions SET evidence = ?, updated_at = ? WHERE id = ?',
        [evidence.wire, at, transactionId],
      );
      _audit(
        'transaction',
        transactionId,
        'evidence',
        current,
        evidence.wire,
        at,
      );
    });
  }

  /// Names who a transaction was with, when it has no name yet.
  void nameCounterparty(String transactionId, String name) {
    _inTransaction(() {
      final row = _requireTransaction(transactionId);
      if (((row['counterparty_name'] as String?) ?? '').trim().isNotEmpty) {
        return;
      }
      final at = _timestamp();
      _db.execute(
        'UPDATE transactions SET counterparty_name = ?, updated_at = ? '
        'WHERE id = ?',
        [name, at, transactionId],
      );
      _audit('transaction', transactionId, 'counterparty_name', null, name, at);
    });
  }

  /// A reference that no transaction or payment has yet.
  String newUniqueReference() {
    while (true) {
      final reference = _newReference();
      final taken = _db.select(
        'SELECT 1 FROM transactions WHERE reference = ? '
        'UNION ALL SELECT 1 FROM payment_intents WHERE reference = ?',
        [reference, reference],
      );
      if (taken.isEmpty) return reference;
    }
  }

  /// Runs [action] in one database transaction, or as one part of any already
  /// running: either all of it is saved or none of it is.
  T atomically<T>(T Function() action) => _inTransaction(action);

  /// Moves where [accountId]'s history starts back to [from], with
  /// [balanceMinor], as a person reads it, as its balance then, so provider
  /// texts from [from] on can be recorded. The balance typed when the account
  /// was added stays, moved to [from], with an adjustment for the difference.
  void startHistoryAt({
    required String accountId,
    required DateTime from,
    required int balanceMinor,
  }) => _inTransaction(() {
    final currency = _requireActiveAccount(accountId);
    final kind = LedgerAccountKind.fromWire(
      _trackedRow(accountId)['kind'] as String,
    );
    final at = from.toUtc().toIso8601String();
    _db.execute('UPDATE ledger_accounts SET created_at = ? WHERE id = ?', [
      at,
      accountId,
    ]);
    final opening = _existing('opening:$accountId');
    var typed = 0;
    if (opening != null) {
      _db.execute('UPDATE transactions SET occurred_at = ? WHERE id = ?', [
        at,
        opening,
      ]);
      typed = _displayBalance(
        kind,
        _entriesOf(opening)
            .where((entry) => entry.ledgerAccountId == accountId)
            .fold(0, (sum, entry) => sum + entry.amountMinor),
      );
    }
    final delta = balanceMinor - typed;
    if (delta != 0) {
      final entry = _displayBalance(kind, delta);
      _post(
        type: TransactionType.adjustment,
        occurredAt: from,
        description: 'Balance worked out from texts',
        idempotencyKey: 'history-start:$accountId:$at',
        origin: TransactionOrigin.imported,
        evidence: TransactionEvidence.confirmedByMessage,
        entries: [
          _NewEntry(accountId, entry, currency),
          _NewEntry(_balanceAdjustments, -entry, currency),
        ],
      );
    }
    _db.execute(
      'INSERT OR REPLACE INTO sms_history_accounts '
      '(account_id, history_from, created_at) VALUES (?, ?, ?)',
      [accountId, at, _timestamp()],
    );
  });

  /// Changes [accountId]'s balance, as a person reads it, by [deltaMinor]: the
  /// provider's texts show money moved that none of them explains.
  String recordBalanceFromText({
    required String accountId,
    required int deltaMinor,
    required DateTime occurredAt,
    required String idempotencyKey,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    final currency = _requireActiveAccount(accountId);
    final entry = _displayBalance(
      LedgerAccountKind.fromWire(_trackedRow(accountId)['kind'] as String),
      deltaMinor,
    );
    return _post(
      type: TransactionType.adjustment,
      occurredAt: occurredAt,
      description: 'Not in your texts',
      idempotencyKey: idempotencyKey,
      origin: TransactionOrigin.imported,
      evidence: TransactionEvidence.confirmedByMessage,
      entries: [
        _NewEntry(accountId, entry, currency),
        _NewEntry(_balanceAdjustments, -entry, currency),
      ],
    );
  });

  /// Where [accountId]'s history was moved back to by [startHistoryAt], or
  /// null if it never was.
  DateTime? historyStart(String accountId) {
    final rows = _db.select(
      'SELECT history_from FROM sms_history_accounts WHERE account_id = ?',
      [accountId],
    );
    return rows.isEmpty
        ? null
        : DateTime.parse(rows.first['history_from'] as String);
  }

  /// [accountId]'s balance as its texts last gave it: the last that followed
  /// on from the one before, and the last given at all.
  ({int? trustedMinor, int? latestMinor})? textBalance(String accountId) {
    final rows = _db.select(
      'SELECT trusted_minor, latest_minor FROM text_balances '
      'WHERE account_id = ?',
      [accountId],
    );
    if (rows.isEmpty) return null;
    return (
      trustedMinor: rows.first['trusted_minor'] as int?,
      latestMinor: rows.first['latest_minor'] as int?,
    );
  }

  void saveTextBalance(
    String accountId, {
    required int? trustedMinor,
    required int? latestMinor,
  }) => _db.execute(
    'INSERT OR REPLACE INTO text_balances '
    '(account_id, trusted_minor, latest_minor) VALUES (?, ?, ?)',
    [accountId, trustedMinor, latestMinor],
  );

  /// Accounts found in texts that the person chose not to add.
  Set<String> skippedFoundAccounts() => {
    for (final row in _db.select(
      'SELECT account_key FROM skipped_found_accounts',
    ))
      row['account_key'] as String,
  };

  void skipFoundAccounts(Iterable<String> keys) {
    for (final key in keys) {
      _db.execute(
        'INSERT OR IGNORE INTO skipped_found_accounts (account_key) VALUES (?)',
        [key],
      );
    }
  }

  /// Each account texts were about that tunga didn't track when they came.
  List<AccountAlert> accountAlerts() => [
    for (final row in _db.select(
      'SELECT * FROM account_alerts ORDER BY first_seen, account_key',
    ))
      _accountAlert(row),
  ];

  AccountAlert? accountAlert(String key) {
    final rows = _db.select(
      'SELECT * FROM account_alerts WHERE account_key = ?',
      [key],
    );
    return rows.isEmpty ? null : _accountAlert(rows.first);
  }

  void saveAccountAlert(AccountAlert alert) => _db.execute(
    'INSERT OR REPLACE INTO account_alerts (account_key, currency, texts, '
    'follows, running_minor, balance_minor, as_of, first_seen) '
    'VALUES (?, ?, ?, ?, ?, ?, ?, ?)',
    [
      alert.key,
      alert.currency,
      alert.texts,
      alert.follows,
      alert.runningMinor,
      alert.balanceMinor,
      alert.asOf?.toUtc().toIso8601String(),
      alert.firstSeen.toUtc().toIso8601String(),
    ],
  );

  AccountAlert _accountAlert(Row row) => AccountAlert(
    key: row['account_key'] as String,
    currency: row['currency'] as String,
    texts: row['texts'] as int,
    follows: row['follows'] as int,
    runningMinor: row['running_minor'] as int?,
    balanceMinor: row['balance_minor'] as int?,
    asOf: switch (row['as_of']) {
      final String at => DateTime.parse(at),
      _ => null,
    },
    firstSeen: DateTime.parse(row['first_seen'] as String),
  );

  /// The transaction recorded under [idempotencyKey], if there is one.
  String? transactionIdForKey(String idempotencyKey) =>
      _existing(idempotencyKey);

  /// Keeps what an import of past texts did.
  void recordSmsImport(SmsImportSummary summary) => _db.execute(
    'INSERT INTO sms_imports (finished_at, texts, recorded, already, not_read) '
    'VALUES (?, ?, ?, ?, ?)',
    [
      summary.finishedAt.toUtc().toIso8601String(),
      summary.texts,
      summary.recorded,
      summary.already,
      summary.notRead,
    ],
  );

  /// The latest import of past texts, or null if none has run.
  SmsImportSummary? lastSmsImport() {
    final rows = _db.select(
      'SELECT * FROM sms_imports ORDER BY id DESC LIMIT 1',
    );
    if (rows.isEmpty) return null;
    final row = rows.first;
    return SmsImportSummary(
      finishedAt: DateTime.parse(row['finished_at'] as String),
      texts: row['texts'] as int,
      recorded: row['recorded'] as int,
      already: row['already'] as int,
      notRead: row['not_read'] as int,
    );
  }

  /// Moves money between two of the person's own accounts in different
  /// currencies, as a provider's message tells it. When the message gives only
  /// one side, [estimatedAccountId]'s amount was worked out from a published
  /// rate; [correctEstimate] puts it right when its own message arrives.
  String recordTransferFromMessage({
    required String fromAccountId,
    required String toAccountId,
    required int amountMinor,
    required int receivedMinor,
    required String idempotencyKey,
    String? estimatedAccountId,
    int feeMinor = 0,
    DateTime? occurredAt,
    String? description,
    bool needsReview = false,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    _requirePositive(amountMinor);
    _requirePositive(receivedMinor);
    final from = _requireActiveAccount(fromAccountId);
    final to = _requireActiveAccount(toAccountId);
    if (from == to) {
      throw const LedgerException(
        LedgerErrorCode.currencyMismatch,
        'This is for a transfer between two currencies.',
      );
    }
    final original = Money(amountMinor, from);
    final settled = Money(receivedMinor, to);
    final id = _post(
      type: TransactionType.transfer,
      occurredAt: occurredAt,
      description: description,
      idempotencyKey: idempotencyKey,
      reference: newUniqueReference(),
      origin: TransactionOrigin.imported,
      evidence: TransactionEvidence.confirmedByMessage,
      entries: [
        _NewEntry(fromAccountId, -amountMinor, from),
        _NewEntry(_currencyExchange, amountMinor, from),
        _NewEntry(_currencyExchange, -receivedMinor, to),
        _NewEntry(toAccountId, receivedMinor, to),
        if (feeMinor > 0) ...[
          _NewEntry(fromAccountId, -feeMinor, from, isFee: true),
          _NewEntry(_fees, feeMinor, from, isFee: true),
        ],
      ],
    );
    _recordConversion(
      id,
      Conversion(
        original: original,
        settled: settled,
        rate: ExchangeRate.fromAmounts(original, settled).readable,
        // An estimate's rate is the published one, not what the bank used.
        kind: estimatedAccountId == null ? RateKind.actual : RateKind.reference,
      ),
    );
    final at = _timestamp();
    if (estimatedAccountId != null) {
      _db.execute(
        'INSERT INTO message_estimates (transaction_id, account_id, created_at) '
        'VALUES (?, ?, ?)',
        [id, estimatedAccountId, at],
      );
    }
    if (needsReview) {
      _db.execute(
        'INSERT INTO message_reviews (transaction_id, flagged_at) VALUES (?, ?)',
        [id, at],
      );
    }
    return id;
  });

  /// The transfer still waiting for [accountId]'s real amount: the one with
  /// [idempotencyKey], or else one within [within] of [around] that took
  /// money out of the account when [isOutgoing], or put money in when not.
  String? openEstimate({
    required String accountId,
    required bool isOutgoing,
    required DateTime around,
    required Duration within,
    String? idempotencyKey,
  }) {
    final rows = _db.select(
      '''
      SELECT t.id FROM message_estimates me
      JOIN transactions t ON t.id = me.transaction_id
      JOIN ledger_entries e ON e.transaction_id = t.id
        AND e.ledger_account_id = me.account_id AND e.line = 'PRINCIPAL'
      WHERE me.account_id = ? AND me.resolved_at IS NULL
        AND (e.amount_minor < 0) = ?
        AND NOT EXISTS (
          SELECT 1 FROM transactions r WHERE r.reverses_transaction_id = t.id
        )
        AND (t.idempotency_key = ? OR (t.occurred_at >= ? AND t.occurred_at <= ?))
      ORDER BY t.idempotency_key = ? DESC, t.occurred_at DESC
      LIMIT 1
      ''',
      [
        accountId,
        isOutgoing ? 1 : 0,
        idempotencyKey,
        around.subtract(within).toUtc().toIso8601String(),
        around.add(within).toUtc().toIso8601String(),
        idempotencyKey,
      ],
    );
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  /// Puts right an estimated side of a transfer: [actualMinor] is what really
  /// left or reached [accountId]. The difference is a linked correction, so
  /// the original stays as it was recorded.
  void correctEstimate({
    required String transactionId,
    required String accountId,
    required int actualMinor,
    required String idempotencyKey,
    DateTime? occurredAt,
  }) => _inTransaction(() {
    _requirePositive(actualMinor);
    final entry = _entriesOf(transactionId)
        .firstWhere((e) => e.ledgerAccountId == accountId && !e.isFee);
    final signedActual = entry.amountMinor < 0 ? -actualMinor : actualMinor;
    final delta = signedActual - entry.amountMinor;
    final currency = _trackedRow(accountId)['currency'] as String;
    if (delta != 0) {
      _post(
        type: TransactionType.adjustment,
        occurredAt: occurredAt,
        description: 'Exchange rate correction',
        relatedTransactionId: transactionId,
        idempotencyKey: idempotencyKey,
        origin: TransactionOrigin.imported,
        evidence: TransactionEvidence.confirmedByMessage,
        entries: [
          _NewEntry(accountId, delta, currency),
          _NewEntry(_currencyExchange, -delta, currency),
        ],
      );
    }
    _db.execute(
      'UPDATE message_estimates SET resolved_at = ? WHERE transaction_id = ?',
      [_timestamp(), transactionId],
    );
  });

  /// Moves money between two of the user's own accounts.
  ///
  /// Between different currencies, [receivedMinor] is the amount that arrived.
  /// The ledger stays balanced per currency through an internal exchange
  /// account, and the conversion is kept with its rate: [manualRate] if one was
  /// typed, or else the rate the two amounts make. A [feeMinor], in the sending
  /// account's currency, is a fee, so it counts as spending and the transfer
  /// itself doesn't.
  String recordTransfer({
    required String fromAccountId,
    required String toAccountId,
    required int amountMinor,
    required String idempotencyKey,
    int? receivedMinor,
    int feeMinor = 0,
    String? manualRate,
    String? manualRateBase,
    DateTime? occurredAt,
    String? description,
    String? note,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    _requirePositive(amountMinor);
    if (feeMinor < 0) {
      throw const LedgerException(
        LedgerErrorCode.invalidAmount,
        'A fee can\'t be negative.',
      );
    }
    if (fromAccountId == toAccountId) {
      throw const LedgerException(
        LedgerErrorCode.sameAccount,
        'A transfer needs two different accounts.',
      );
    }
    final from = _requireActiveAccount(fromAccountId);
    final to = _requireActiveAccount(toAccountId);

    final List<_NewEntry> entries;
    Conversion? conversion;
    if (from == to) {
      if (receivedMinor != null && receivedMinor != amountMinor) {
        throw const LedgerException(
          LedgerErrorCode.currencyMismatch,
          'A transfer in one currency sends and receives the same amount.',
        );
      }
      entries = [
        _NewEntry(fromAccountId, -amountMinor, from),
        _NewEntry(toAccountId, amountMinor, to),
      ];
    } else {
      if (receivedMinor == null) {
        throw const LedgerException(
          LedgerErrorCode.currencyMismatch,
          'A transfer between currencies needs the amount received.',
        );
      }
      _requirePositive(receivedMinor);
      conversion = _conversion(
        original: Money(amountMinor, from),
        settled: Money(receivedMinor, to),
        manualRate: manualRate,
        manualRateBase: manualRateBase,
      );
      entries = [
        _NewEntry(fromAccountId, -amountMinor, from),
        _NewEntry(_currencyExchange, amountMinor, from),
        _NewEntry(_currencyExchange, -receivedMinor, to),
        _NewEntry(toAccountId, receivedMinor, to),
      ];
    }

    final id = _post(
      type: TransactionType.transfer,
      occurredAt: occurredAt,
      description: description,
      note: note,
      idempotencyKey: idempotencyKey,
      entries: [
        ...entries,
        if (feeMinor > 0) ...[
          _NewEntry(fromAccountId, -feeMinor, from, isFee: true),
          _NewEntry(_fees, feeMinor, from, isFee: true),
        ],
      ],
    );
    if (conversion != null) _recordConversion(id, conversion);
    return id;
  });

  /// The conversion between [original] and [settled], at [manualRate] if one
  /// was typed, checked before anything is posted. A typed rate is how many of
  /// the other currency one [manualRateBase] buys, the original currency
  /// unless said otherwise, and it's kept as typed.
  Conversion _conversion({
    required Money original,
    required Money settled,
    String? manualRate,
    String? manualRateBase,
  }) {
    _requirePositive(original.minor);
    if (original.currency == settled.currency) {
      throw const LedgerException(
        LedgerErrorCode.currencyMismatch,
        'A conversion is between two different currencies.',
      );
    }
    if (!isSupportedCurrency(original.currency)) {
      throw LedgerException(
        LedgerErrorCode.currencyMismatch,
        '${original.currency} isn\'t a supported currency.',
      );
    }
    if (manualRate == null) {
      return Conversion(
        original: original,
        settled: settled,
        rate: ExchangeRate.fromAmounts(original, settled).readable,
        kind: RateKind.actual,
      );
    }
    final base = manualRateBase ?? original.currency;
    if (base != original.currency && base != settled.currency) {
      throw const LedgerException(
        LedgerErrorCode.currencyMismatch,
        'A rate is between the two currencies converted.',
      );
    }
    final rate = ExchangeRate.tryParse(
      base,
      base == original.currency ? settled.currency : original.currency,
      manualRate,
    );
    if (rate == null) {
      throw const LedgerException(
        LedgerErrorCode.invalidAmount,
        'Enter the rate as a number above zero.',
      );
    }
    return Conversion(
      original: original,
      settled: settled,
      rate: rate,
      kind: RateKind.manual,
    );
  }

  void _recordConversion(String transactionId, Conversion conversion) {
    _db.execute(
      'INSERT INTO transaction_conversions (transaction_id, '
      'original_amount_minor, original_currency, settled_amount_minor, '
      'settled_currency, rate, rate_base, rate_kind, created_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
      [
        transactionId,
        conversion.original.minor,
        conversion.original.currency,
        conversion.settled.minor,
        conversion.settled.currency,
        conversion.rate.toDecimalString(),
        conversion.rate.base,
        conversion.kind.wire,
        _timestamp(),
      ],
    );
  }

  /// Changes a balance by [deltaMinor] without counting as income or spending.
  /// The change is to the balance as a person reads it, so a positive amount
  /// on a liability means more is owed.
  String recordAdjustment({
    required String accountId,
    required int deltaMinor,
    required String idempotencyKey,
    DateTime? occurredAt,
    String? note,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    if (deltaMinor == 0) {
      throw const LedgerException(
        LedgerErrorCode.invalidAmount,
        'An adjustment needs a non-zero amount.',
      );
    }
    final currency = _requireActiveAccount(accountId);
    final entry = _displayBalance(
      LedgerAccountKind.fromWire(_trackedRow(accountId)['kind'] as String),
      deltaMinor,
    );
    return _post(
      type: TransactionType.adjustment,
      occurredAt: occurredAt,
      note: note,
      idempotencyKey: idempotencyKey,
      entries: [
        _NewEntry(accountId, entry, currency),
        _NewEntry(_balanceAdjustments, -entry, currency),
      ],
    );
  });

  /// Records a fee learned after [relatedTransactionId] posted.
  String recordLateFee({
    required String relatedTransactionId,
    required String accountId,
    required int amountMinor,
    required String idempotencyKey,
    DateTime? occurredAt,
    String? note,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;
    _requirePositive(amountMinor);
    _requireTransaction(relatedTransactionId);
    final currency = _requireActiveAccount(accountId);
    return _post(
      type: TransactionType.fee,
      occurredAt: occurredAt,
      note: note,
      relatedTransactionId: relatedTransactionId,
      idempotencyKey: idempotencyKey,
      entries: [
        _NewEntry(accountId, -amountMinor, currency, isFee: true),
        _NewEntry(_fees, amountMinor, currency, isFee: true),
      ],
    );
  });

  /// Recorded from a message, still waiting for the person to say it's theirs,
  /// and not reversed.
  static const String _needsReview = '''
    (EXISTS (SELECT 1 FROM message_reviews mr WHERE mr.transaction_id = t.id)
     AND NOT EXISTS (SELECT 1 FROM transactions back
                     WHERE back.reverses_transaction_id = t.id))''';

  /// How many transactions recorded from messages wait for the person.
  int countNeedingReview() =>
      _db
              .select(
                'SELECT count(*) AS n FROM transactions t WHERE $_needsReview',
              )
              .first['n']
          as int;

  /// The person says all of [transactionIds], recorded from messages, are
  /// theirs.
  void confirmAllFromMessages(Iterable<String> transactionIds) =>
      _inTransaction(() {
        for (final id in transactionIds) {
          _db.execute('DELETE FROM message_reviews WHERE transaction_id = ?', [
            id,
          ]);
        }
      });

  /// The person says a transaction recorded from a message is theirs.
  void confirmFromMessage(String transactionId) => _inTransaction(() {
    _requireTransaction(transactionId);
    _db.execute('DELETE FROM message_reviews WHERE transaction_id = ?', [
      transactionId,
    ]);
  });

  /// The person says a transaction recorded from a message isn't theirs, so
  /// it's reversed. The original stays, with the reversal linked to it.
  String rejectFromMessage(String transactionId) => _inTransaction(() {
    final reversal = reverse(
      transactionId: transactionId,
      idempotencyKey: 'not-mine:$transactionId',
      note: 'Not mine',
    );
    _db.execute('DELETE FROM message_reviews WHERE transaction_id = ?', [
      transactionId,
    ]);
    return reversal;
  });

  /// Corrects a posted transaction with a new, linked one. The original stays.
  ///
  /// With no [amountMinor], whatever remains unreversed is reversed. Partial
  /// amounts work on transactions with two entries. This still works on an
  /// archived account, because correcting history isn't new activity.
  String reverse({
    required String transactionId,
    required String idempotencyKey,
    int? amountMinor,
    DateTime? occurredAt,
    String? note,
  }) => _postCorrection(
    type: TransactionType.reversal,
    transactionId: transactionId,
    idempotencyKey: idempotencyKey,
    amountMinor: amountMinor,
    occurredAt: occurredAt,
    note: note,
  );

  /// Records money returned for an expense or payment, linked to the original.
  String refund({
    required String transactionId,
    required String idempotencyKey,
    int? amountMinor,
    DateTime? occurredAt,
    String? note,
  }) => _postCorrection(
    type: TransactionType.refund,
    transactionId: transactionId,
    idempotencyKey: idempotencyKey,
    amountMinor: amountMinor,
    occurredAt: occurredAt,
    note: note,
  );

  String _postCorrection({
    required TransactionType type,
    required String transactionId,
    required String idempotencyKey,
    int? amountMinor,
    DateTime? occurredAt,
    String? note,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;

    final original = _requireTransaction(transactionId);
    final originalType = TransactionType.fromWire(original['type'] as String);
    if (originalType == TransactionType.reversal ||
        originalType == TransactionType.refund) {
      throw const LedgerException(
        LedgerErrorCode.cannotReverse,
        'A correction can\'t itself be reversed.',
      );
    }
    if (type == TransactionType.refund &&
        originalType != TransactionType.expense &&
        originalType != TransactionType.payment) {
      throw const LedgerException(
        LedgerErrorCode.cannotReverse,
        'Only an expense or payment can be refunded.',
      );
    }

    final entries = _entriesOf(transactionId);
    final reversed = _reversedSoFar(transactionId);
    final List<_NewEntry> corrections;
    final bool clearsTheRest;

    if (entries.length == 2) {
      final total = entries.first.amountMinor.abs();
      final remaining = total - reversed;
      final amount = amountMinor ?? remaining;
      if (amount <= 0 && amountMinor != null) {
        throw const LedgerException(
          LedgerErrorCode.invalidAmount,
          'An amount must be greater than zero.',
        );
      }
      if (remaining <= 0 || amount > remaining) {
        throw LedgerException(
          LedgerErrorCode.reversalExceedsOriginal,
          'Only $remaining of this transaction remains to reverse.',
        );
      }
      clearsTheRest = amount == remaining;
      corrections = [
        for (final entry in entries)
          _NewEntry(
            entry.ledgerAccountId,
            entry.amountMinor.isNegative ? amount : -amount,
            entry.currency,
            isFee: entry.isFee,
          ),
      ];
    } else {
      if (amountMinor != null) {
        throw const LedgerException(
          LedgerErrorCode.partialReversalNotSupported,
          'This transaction can only be reversed in full.',
        );
      }
      if (reversed > 0) {
        throw const LedgerException(
          LedgerErrorCode.reversalExceedsOriginal,
          'This transaction has already been reversed.',
        );
      }
      clearsTheRest = true;
      corrections = [
        for (final entry in entries)
          _NewEntry(
            entry.ledgerAccountId,
            -entry.amountMinor,
            entry.currency,
            isFee: entry.isFee,
          ),
      ];
    }

    final id = _post(
      type: type,
      occurredAt: occurredAt,
      note: note,
      reversesTransactionId: transactionId,
      idempotencyKey: idempotencyKey,
      entries: corrections,
    );
    final intentId = original['payment_intent_id'] as String?;
    // A full correction returns the fee actually charged, including the
    // difference learned after posting. Keep both original records intact.
    if (clearsTheRest && intentId != null) {
      final feeCorrection = _existing('intent-fee:$intentId');
      if (feeCorrection != null &&
          correctionOptions(feeCorrection).canReverse) {
        reverse(
          transactionId: feeCorrection,
          idempotencyKey: 'intent-fee-reversal:$intentId',
          occurredAt: occurredAt,
          note: note,
        );
      }
    }
    // Reversing a loan repayment in full puts its principal back on the loan,
    // and reversing a loan payout or money lent takes it off.
    if (clearsTheRest) {
      final principal =
          _db.select(
                'SELECT principal_transaction_id FROM loan_repayments '
                'WHERE transaction_id = ? '
                'UNION ALL SELECT principal_transaction_id FROM loan_payouts '
                'WHERE transaction_id = ? '
                '${_hasLentLoans ? 'UNION ALL SELECT principal_transaction_id '
                          'FROM loan_lendings WHERE transaction_id = ? ' : ''}',
                [
                  transactionId,
                  transactionId,
                  if (_hasLentLoans) transactionId,
                ],
              ).firstOrNull?['principal_transaction_id']
              as String?;
      if (principal != null && _reversedSoFar(principal) == 0) {
        reverse(
          transactionId: principal,
          idempotencyKey: 'loan-principal-reversal:$transactionId',
          occurredAt: occurredAt,
          note: note,
        );
      }
    }
    // A refund doesn't count: the payment did happen, and money came back.
    if (type == TransactionType.reversal && clearsTheRest && intentId != null) {
      onPaymentReversed?.call(intentId);
    }
    return id;
  });

  /// The positive amount already reversed, across all linked corrections.
  int _reversedSoFar(String transactionId) {
    final row = _db
        .select(
          '''
      SELECT COALESCE(SUM(e.amount_minor), 0) AS total
      FROM ledger_entries e
      JOIN transactions t ON t.id = e.transaction_id
      WHERE t.reverses_transaction_id = ? AND e.amount_minor > 0
      ''',
          [transactionId],
        )
        .first;
    return row['total'] as int;
  }

  // ----------------------------------------------------------------- Editing

  /// Moves a transaction to another category without changing any tracked
  /// balance. Linked corrections move too, so they keep offsetting the original.
  void changeCategory({
    required String transactionId,
    required String categoryId,
  }) {
    _inTransaction(() {
      final original = _requireTransaction(transactionId);
      final type = TransactionType.fromWire(original['type'] as String);
      final LedgerAccountKind kind;
      switch (type) {
        case TransactionType.income:
          kind = LedgerAccountKind.income;
        case TransactionType.expense:
        case TransactionType.payment:
          kind = LedgerAccountKind.expense;
        default:
          throw const LedgerException(
            LedgerErrorCode.cannotRecategorize,
            'This type of transaction has no category.',
          );
      }

      final target = _categoryAccount(categoryId, kind, '');
      final current =
          _db
                  .select(
                    '''
        SELECT e.ledger_account_id AS account_id
        FROM ledger_entries e
        JOIN ledger_accounts a ON a.id = e.ledger_account_id
        WHERE e.transaction_id = ? AND e.line = 'PRINCIPAL'
          AND a.kind IN ('INCOME', 'EXPENSE')
        ''',
                    [transactionId],
                  )
                  .first['account_id']
              as String;
      if (current == target) return;

      final at = _timestamp();
      _db.execute(
        '''
        UPDATE ledger_entries SET ledger_account_id = ?
        WHERE +ledger_account_id = ? AND line = 'PRINCIPAL'
          AND transaction_id IN (SELECT id FROM transactions
                                 WHERE id = ? OR reverses_transaction_id = ?)
        ''',
        [target, current, transactionId, transactionId],
      );
      _db.execute('UPDATE transactions SET updated_at = ? WHERE id = ?', [
        at,
        transactionId,
      ]);
      _audit('transaction', transactionId, 'category', current, target, at);
    });
  }

  /// Updates a transaction's description, note, or date, keeping an audit trail.
  /// Amounts can't change here; correct those with [reverse].
  void updateDetails({
    required String transactionId,
    String? description,
    String? note,
    DateTime? occurredAt,
  }) {
    _inTransaction(() {
      final row = _requireTransaction(transactionId);
      final at = _timestamp();
      final changes = <String, String?>{
        'description': ?description,
        'note': ?note,
        if (occurredAt != null)
          'occurred_at': occurredAt.toUtc().toIso8601String(),
      };
      changes.forEach((field, value) {
        final old = row[field] as String?;
        if (old == value) return;
        _db.execute(
          'UPDATE transactions SET $field = ?, updated_at = ? WHERE id = ?',
          [value, at, transactionId],
        );
        _audit('transaction', transactionId, field, old, value, at);
      });
    });
  }

  // ----------------------------------------------------------------- Reading

  PostedTransaction transaction(String transactionId) {
    final row = _requireTransaction(transactionId);
    return PostedTransaction(
      id: row['id'] as String,
      reference: row['reference'] as String,
      type: TransactionType.fromWire(row['type'] as String),
      occurredAt: DateTime.parse(row['occurred_at'] as String),
      origin: TransactionOrigin.fromWire(row['origin'] as String),
      evidence: TransactionEvidence.fromWire(row['evidence'] as String),
      entries: _entriesOf(transactionId),
      description: row['description'] as String?,
      note: row['note'] as String?,
      beneficiaryId: row['beneficiary_id'] as String?,
      counterpartyName: row['counterparty_name'] as String?,
      counterpartyIdentifier: row['counterparty_identifier'] as String?,
      paymentIntentId: row['payment_intent_id'] as String?,
      reversesTransactionId: row['reverses_transaction_id'] as String?,
      relatedTransactionId: row['related_transaction_id'] as String?,
    );
  }

  /// Describes anything that breaks the ledger's rules. Empty means it's sound.
  ///
  /// Triggers should make these impossible, so a problem here means the
  /// database was changed some other way.
  List<String> integrityProblems() {
    final problems = <String>[];
    final unbalanced = _db.select('''
      SELECT transaction_id, currency FROM ledger_entries
      GROUP BY transaction_id, currency HAVING SUM(amount_minor) <> 0
    ''');
    for (final row in unbalanced) {
      problems.add(
        'Transaction ${row['transaction_id']} does not balance in '
        '${row['currency']}.',
      );
    }
    final total = _db.select('''
      SELECT currency FROM ledger_entries
      GROUP BY currency HAVING SUM(amount_minor) <> 0
    ''');
    for (final row in total) {
      problems.add('The ledger does not balance in ${row['currency']}.');
    }
    final orphans = _db.select('''
      SELECT e.id FROM ledger_entries e
      LEFT JOIN transactions t ON t.id = e.transaction_id
      WHERE t.id IS NULL
    ''');
    for (final row in orphans) {
      problems.add('Entry ${row['id']} has no transaction.');
    }
    return problems;
  }

  // ----------------------------------------------------------------- Helpers

  /// Writes the entries first and the transaction last. Inserting the
  /// transaction seals it, and the database rejects it if it doesn't balance.
  String _post({
    required TransactionType type,
    required String idempotencyKey,
    required List<_NewEntry> entries,
    DateTime? occurredAt,
    String? description,
    String? note,
    String? beneficiaryId,
    String? counterpartyName,
    String? counterpartyIdentifier,
    String? reversesTransactionId,
    String? relatedTransactionId,
    String? reference,
    String? paymentIntentId,
    TransactionOrigin origin = TransactionOrigin.manual,
    TransactionEvidence evidence = TransactionEvidence.userRecorded,
  }) => _inTransaction(() {
    final existing = _existing(idempotencyKey);
    if (existing != null) return existing;

    final id = _newId();
    final at = _timestamp();
    for (final entry in entries) {
      _db.execute(
        'INSERT INTO ledger_entries (id, transaction_id, ledger_account_id, '
        'amount_minor, currency, line) VALUES (?, ?, ?, ?, ?, ?)',
        [
          _newId(),
          id,
          entry.accountId,
          entry.amountMinor,
          entry.currency,
          entry.isFee ? 'FEE' : 'PRINCIPAL',
        ],
      );
    }
    _db.execute(
      '''
          INSERT INTO transactions (id, reference, type, occurred_at,
            description, note, origin, evidence, beneficiary_id,
            counterparty_name, counterparty_identifier, payment_intent_id,
            reverses_transaction_id, related_transaction_id, idempotency_key,
            created_at, updated_at)
          VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
          ''',
      [
        id,
        reference ?? newUniqueReference(),
        type.wire,
        occurredAt?.toUtc().toIso8601String() ?? at,
        description,
        note,
        origin.wire,
        evidence.wire,
        beneficiaryId,
        counterpartyName,
        counterpartyIdentifier,
        paymentIntentId,
        reversesTransactionId,
        relatedTransactionId,
        idempotencyKey,
        at,
        at,
      ],
    );
    return id;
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

  String? _existing(String idempotencyKey) {
    final rows = _db.select(
      'SELECT id FROM transactions WHERE idempotency_key = ?',
      [idempotencyKey],
    );
    return rows.isEmpty ? null : rows.first['id'] as String;
  }

  void _requirePositive(int amountMinor) {
    if (amountMinor <= 0) {
      throw const LedgerException(
        LedgerErrorCode.invalidAmount,
        'An amount must be greater than zero.',
      );
    }
  }

  Row _trackedRow(String accountId) {
    final rows = _db.select(
      '''
      SELECT a.kind, a.currency, t.archived_at
      FROM tracked_accounts t
      JOIN ledger_accounts a ON a.id = t.ledger_account_id
      WHERE t.ledger_account_id = ?
      ''',
      [accountId],
    );
    if (rows.isEmpty) {
      throw LedgerException(
        LedgerErrorCode.accountNotFound,
        'No tracked account has the ID $accountId.',
      );
    }
    return rows.first;
  }

  /// Returns the account's currency, or throws if it can't take new activity.
  String _requireActiveAccount(String accountId) {
    final account = _trackedRow(accountId);
    if (account['archived_at'] != null) {
      throw const LedgerException(
        LedgerErrorCode.accountArchived,
        'An archived account can\'t take new transactions.',
      );
    }
    return account['currency'] as String;
  }

  String _categoryAccount(
    String? categoryId,
    LedgerAccountKind kind,
    String fallback, {
    bool allowArchived = false,
  }) {
    if (categoryId == null) return fallback;
    final rows = _db.select(
      '''
      SELECT a.id, a.kind, c.archived_at
      FROM categories c
      JOIN ledger_accounts a ON a.id = c.ledger_account_id
      WHERE c.id = ?
      ''',
      [categoryId],
    );
    if (rows.isEmpty) {
      throw LedgerException(
        LedgerErrorCode.categoryNotFound,
        'No category has the ID $categoryId.',
      );
    }
    final row = rows.first;
    if (row['archived_at'] != null && !allowArchived) {
      throw const LedgerException(
        LedgerErrorCode.categoryArchived,
        'An archived category can\'t be used.',
      );
    }
    if (row['kind'] != kind.wire) {
      throw const LedgerException(
        LedgerErrorCode.categoryKindMismatch,
        'This category is the wrong kind for this transaction.',
      );
    }
    return row['id'] as String;
  }

  Row _requireTransaction(String transactionId) {
    final rows = _db.select('SELECT * FROM transactions WHERE id = ?', [
      transactionId,
    ]);
    if (rows.isEmpty) {
      throw LedgerException(
        LedgerErrorCode.transactionNotFound,
        'No transaction has the ID $transactionId.',
      );
    }
    return rows.first;
  }

  List<LedgerEntry> _entriesOf(String transactionId) {
    final rows = _db.select(
      'SELECT id, ledger_account_id, amount_minor, currency, line '
      'FROM ledger_entries WHERE transaction_id = ? ORDER BY rowid',
      [transactionId],
    );
    return [
      for (final row in rows)
        LedgerEntry(
          id: row['id'] as String,
          ledgerAccountId: row['ledger_account_id'] as String,
          amountMinor: row['amount_minor'] as int,
          currency: row['currency'] as String,
          isFee: row['line'] == 'FEE',
        ),
    ];
  }

  void _audit(
    String entityType,
    String entityId,
    String field,
    String? oldValue,
    String? newValue,
    String at,
  ) {
    _db.execute(
      'INSERT INTO audit_log (id, entity_type, entity_id, field, old_value, '
      'new_value, changed_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [_newId(), entityType, entityId, field, oldValue, newValue, at],
    );
  }

  String _timestamp() => _now().toUtc().toIso8601String();

  DateTime? _parseTime(String? value) =>
      value == null ? null : DateTime.parse(value);
}
