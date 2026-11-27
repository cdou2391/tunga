import 'package:sqlite3/sqlite3.dart';

/// Links transactions to the beneficiary they were with, from the number or
/// name the provider's text gave.
///
/// A number decides it: a phone number, bank account or merchant code saved on
/// exactly one beneficiary. MTN masks the number of whoever sent money, so
/// money received is matched by name instead: a name MTN gave alongside one of
/// the beneficiary's numbers before, or else their saved name or nickname, when
/// only one beneficiary has it. A transaction already linked to someone, or a
/// transfer between the person's own accounts, is never touched.
class BeneficiaryMatcher {
  BeneficiaryMatcher(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Database _db;
  final DateTime Function() _now;

  static const String _linkable = "('INCOME', 'EXPENSE', 'PAYMENT', 'REFUND')";

  /// Links every transaction not yet linked that belongs to [beneficiaryId],
  /// and says how many.
  int linkPast(String beneficiaryId) {
    final people = _people();
    var linked = 0;
    for (final row in _db.select('''
      SELECT id, type, counterparty_name, counterparty_identifier
      FROM transactions
      WHERE beneficiary_id IS NULL AND type IN $_linkable
        AND (counterparty_name IS NOT NULL
             OR counterparty_identifier IS NOT NULL)
    ''')) {
      if (_match(people, row) == beneficiaryId) {
        _set(row['id'] as String, beneficiaryId);
        linked++;
      }
    }
    return linked;
  }

  /// Links [transactionId] to its beneficiary, if it isn't linked and one
  /// matches. Returns who it was linked to.
  String? link(String transactionId) {
    final rows = _db.select(
      '''
      SELECT id, type, counterparty_name, counterparty_identifier
      FROM transactions
      WHERE id = ? AND beneficiary_id IS NULL AND type IN $_linkable
      ''',
      [transactionId],
    );
    if (rows.isEmpty) return null;
    final anyone = _db.select(
      'SELECT 1 FROM beneficiaries WHERE archived_at IS NULL LIMIT 1',
    );
    if (anyone.isEmpty) return null;
    final match = _match(_people(), rows.first);
    if (match != null) _set(transactionId, match);
    return match;
  }

  void _set(String transactionId, String beneficiaryId) => _db.execute(
    'UPDATE transactions SET beneficiary_id = ?, updated_at = ? WHERE id = ?',
    [beneficiaryId, _now().toUtc().toIso8601String(), transactionId],
  );

  String? _match(_People people, Row row) {
    final number = recipientNumberKey(
      row['counterparty_identifier'] as String?,
    );
    if (number != null) {
      final byNumber = people.byNumber[number];
      if (byNumber != null) {
        return byNumber.length == 1 ? byNumber.single : null;
      }
      // A number of someone else's, unless money came in, where the number
      // is often the sender's bank account rather than one saved.
      if (row['type'] != 'INCOME') return null;
    }
    final name = recipientNameKey(row['counterparty_name'] as String?);
    if (name == null) return null;
    final byName = people.byName[name];
    return byName != null && byName.length == 1 ? byName.single : null;
  }

  /// Each active beneficiary's numbers and names, and the names MTN gave next
  /// to those numbers.
  _People _people() {
    final byNumber = <String, Set<String>>{};
    final byName = <String, Set<String>>{};
    for (final row in _db.select('''
      SELECT b.id, b.display_name, b.nickname, d.identifier
      FROM beneficiaries b
      LEFT JOIN beneficiary_destinations d
        ON d.beneficiary_id = b.id AND d.archived_at IS NULL
      WHERE b.archived_at IS NULL
    ''')) {
      final id = row['id'] as String;
      for (final name in [row['display_name'], row['nickname']]) {
        final key = recipientNameKey(name as String?);
        if (key != null) (byName[key] ??= {}).add(id);
      }
      final number = recipientNumberKey(row['identifier'] as String?);
      if (number != null) (byNumber[number] ??= {}).add(id);
    }
    // The name a provider wrote next to a beneficiary's number is theirs too.
    for (final row in _db.select('''
      SELECT DISTINCT counterparty_name, counterparty_identifier
      FROM transactions
      WHERE counterparty_name IS NOT NULL AND counterparty_identifier IS NOT NULL
    ''')) {
      final owners =
          byNumber[recipientNumberKey(
            row['counterparty_identifier'] as String?,
          )];
      final name = recipientNameKey(row['counterparty_name'] as String?);
      if (owners == null || owners.length != 1 || name == null) continue;
      (byName[name] ??= {}).add(owners.single);
    }
    return _People(byNumber, byName);
  }
}

class _People {
  const _People(this.byNumber, this.byName);

  final Map<String, Set<String>> byNumber;
  final Map<String, Set<String>> byName;
}

/// A number however it's written: a Rwandan mobile number by its last nine
/// digits, so 0788…, 250788… and 788… are the same; anything else, such as an
/// account number or merchant code, by its digits without leading zeros.
/// Masked or short numbers can't be matched.
String? recipientNumberKey(String? identifier) {
  if (identifier == null || identifier.contains('*')) return null;
  final digits = identifier.replaceAll(RegExp(r'\D'), '');
  final phone = RegExp(r'^(?:250|0)?(7\d{8})$').firstMatch(digits);
  if (phone != null) return 'phone:${phone.group(1)}';
  final number = digits.replaceFirst(RegExp('^0+'), '');
  return number.length < 4 ? null : 'number:$number';
}

/// A name ignoring case, spacing and punctuation.
String? recipientNameKey(String? name) {
  if (name == null) return null;
  final words = name
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9 ]'), ' ')
      .split(' ')
      .where((word) => word.isNotEmpty)
      .toList();
  return words.isEmpty ? null : words.join(' ');
}
