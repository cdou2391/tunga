import 'package:sqlite3/sqlite3.dart';

import '../beneficiaries/beneficiary_matching.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import 'category_keys.dart';
import 'merchant_categories.dart';

/// Categories from habit: when the last few transactions with someone all
/// have the same category, an uncategorised one with them takes it too.
///
/// Only Uncategorized transactions are changed; a category the person, a
/// text or a planned payment gave is never touched. Someone is a saved
/// beneficiary, or else the number or merchant code a text gave, or else,
/// when the number is masked, the name. Transactions still waiting for the
/// person to say they're theirs don't count, so one wrong guess can't repeat.
///
/// With no habit to go by, spending at a merchant whose name says what it
/// sells, such as a supermarket, takes that category; see
/// [categoryForMerchant].
class CategoryHabits {
  CategoryHabits(this._db, this._ledger);

  final Database _db;
  final Ledger _ledger;

  /// How many of the latest categorised transactions with someone must agree.
  static const int agreeing = 3;

  /// Categories tunga sets itself for loans and fees, never learned.
  static const Set<String> _neverLearned = {
    loanRepaymentCategoryId,
    loanReceivedCategoryId,
    loanLentCategoryId,
    loanCollectedCategoryId,
    'category:fees',
  };

  /// The category the latest transactions with beneficiary [beneficiaryId]
  /// agree on, money in or out; null if they don't.
  String? forBeneficiary(String beneficiaryId, {bool isIncome = false}) =>
      _habit(
        _rows('AND t.beneficiary_id = ?', [
          beneficiaryId,
        ]).where((row) => row.isIncome == isIncome),
      );

  /// Gives each Uncategorized transaction with someone the category their
  /// habit says, and says how many changed.
  int fillUncategorized() {
    final waiting = _db.select('''
      SELECT 1 FROM transactions t
      JOIN ledger_entries e ON e.transaction_id = t.id AND e.line = 'PRINCIPAL'
      JOIN categories c ON c.ledger_account_id = e.ledger_account_id
      WHERE c.id IN ('${uncategorizedCategoryId(false)}',
                     '${uncategorizedCategoryId(true)}')
        AND $_eligible
      LIMIT 1
    ''');
    if (waiting.isEmpty) return 0;
    final all = _rows('', const []);
    final groups = <String, List<_Row>>{};
    for (final row in all) {
      final key = row.key;
      if (key != null) (groups['${row.isIncome}|$key'] ??= []).add(row);
    }
    // One save for all of them, however many there are.
    return _ledger.atomically(() => _fill(groups.values, all));
  }

  int _fill(Iterable<List<_Row>> groups, List<_Row> all) {
    final filled = <String>{};
    for (final rows in groups) {
      if (!rows.any((row) => row.isUncategorized)) continue;
      final habit = _habit(rows);
      if (habit == null) continue;
      for (final row in rows) {
        if (row.isUncategorized && _change(row, habit)) filled.add(row.id);
      }
    }
    // Then, with no habit, the merchant's name, for money spent only.
    final active = {
      for (final category in _ledger.categories(LedgerAccountKind.expense))
        category.id,
    };
    for (final row in all) {
      if (!row.isUncategorized || row.isIncome || filled.contains(row.id)) {
        continue;
      }
      final category = categoryForMerchant(row.name);
      if (category != null &&
          active.contains(category) &&
          _change(row, category)) {
        filled.add(row.id);
      }
    }
    return filled.length;
  }

  bool _change(_Row row, String categoryId) {
    try {
      _ledger.changeCategory(transactionId: row.id, categoryId: categoryId);
      return true;
    } on LedgerException {
      return false; // It stays Uncategorized.
    }
  }

  /// The category [rows], latest first, agree on.
  String? _habit(Iterable<_Row> rows) {
    final latest = rows
        .where(
          (row) =>
              !row.isUncategorized &&
              !row.isWaiting &&
              !_neverLearned.contains(row.categoryId),
        )
        .take(agreeing)
        .toList();
    if (latest.length < agreeing) return null;
    final category = latest.first;
    if (category.isArchived) return null;
    return latest.every((row) => row.categoryId == category.categoryId)
        ? category.categoryId
        : null;
  }

  /// Money in or out with someone, neither a correction nor corrected.
  static const String _eligible = '''
    t.type IN ('INCOME', 'EXPENSE', 'PAYMENT')
    AND t.reverses_transaction_id IS NULL
    AND NOT EXISTS (SELECT 1 FROM transactions back
                    WHERE back.reverses_transaction_id = t.id)
    AND (t.beneficiary_id IS NOT NULL OR t.counterparty_name IS NOT NULL
         OR t.counterparty_identifier IS NOT NULL)''';

  List<_Row> _rows(String where, List<Object?> parameters) => [
    for (final row in _db.select('''
      SELECT t.id, t.type, t.beneficiary_id, t.counterparty_name,
             t.counterparty_identifier, c.id AS category_id,
             c.archived_at IS NOT NULL AS archived,
             EXISTS (SELECT 1 FROM message_reviews r
                     WHERE r.transaction_id = t.id) AS waiting
      FROM transactions t
      JOIN ledger_entries e ON e.transaction_id = t.id AND e.line = 'PRINCIPAL'
      JOIN categories c ON c.ledger_account_id = e.ledger_account_id
      WHERE $_eligible $where
      ORDER BY t.occurred_at DESC, t.created_at DESC
    ''', parameters))
      _Row(
        id: row['id'] as String,
        isIncome: row['type'] == 'INCOME',
        beneficiaryId: row['beneficiary_id'] as String?,
        name: row['counterparty_name'] as String?,
        identifier: row['counterparty_identifier'] as String?,
        categoryId: row['category_id'] as String,
        isArchived: row['archived'] == 1,
        isWaiting: row['waiting'] == 1,
      ),
  ];
}

class _Row {
  const _Row({
    required this.id,
    required this.isIncome,
    required this.beneficiaryId,
    required this.name,
    required this.identifier,
    required this.categoryId,
    required this.isArchived,
    required this.isWaiting,
  });

  final String id;
  final bool isIncome;
  final String? beneficiaryId;
  final String? name;
  final String? identifier;
  final String categoryId;
  final bool isArchived;
  final bool isWaiting;

  bool get isUncategorized => categoryId == uncategorizedCategoryId(isIncome);

  /// Who it was with: a saved beneficiary, else a number, else a name when
  /// there's no number to go by.
  String? get key {
    if (beneficiaryId case final id?) return 'beneficiary:$id';
    if (recipientNumberKey(identifier) case final number?) return number;
    final hasNumber = identifier != null && identifier!.trim().isNotEmpty;
    if (hasNumber && !identifier!.contains('*')) return null;
    if (recipientNameKey(name) case final name?) return 'name:$name';
    return null;
  }
}
