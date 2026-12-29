import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import '../payments/send_channel.dart' show typedDestinationKind;
import 'beneficiary_matching.dart';
import 'beneficiary_types.dart';

const String _select = '''
  SELECT b.id, b.display_name, b.party_type, b.nickname, b.note, b.archived_at,
         b.created_at,
         d.id AS destination_id, d.kind, d.provider, d.identifier
  FROM beneficiaries b
  JOIN beneficiary_destinations d ON d.id = (
    SELECT id FROM beneficiary_destinations
    WHERE beneficiary_id = b.id
    -- The first one still active, or for someone archived, the last they had.
    ORDER BY archived_at IS NOT NULL,
             CASE WHEN archived_at IS NULL THEN created_at END,
             CASE WHEN archived_at IS NULL THEN id END,
             created_at DESC, id DESC
    LIMIT 1
  )
''';

/// Saves the people and businesses the person pays.
///
/// Past transactions keep their own copy of the recipient's name and
/// destination. [linkTransactions] only links them to whoever they were with. A beneficiary is archived, never deleted.
/// They can have several destinations, and a changed or removed one is archived.
class BeneficiaryBook {
  BeneficiaryBook(
    this._db, {
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? const Uuid().v7;

  final Database _db;
  final DateTime Function() _now;
  final String Function() _newId;

  /// Active beneficiaries by name, narrowed by [search] if given.
  ///
  /// A search matches the name, the nickname, or any destination. A number
  /// matches however it starts, such as `0788` or `788`.
  List<Beneficiary> active({String search = ''}) {
    final term = search.trim();
    final parameters = <Object?>[];
    var filter = '';
    if (term.isNotEmpty) {
      String like(String text) =>
          '%${text.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_')}%';
      final digits = term.replaceAll(RegExp(r'[\s\-().+]'), '');
      final isNumber = RegExp(r'^\d+$').hasMatch(digits);
      filter = '''
        AND (b.display_name LIKE ? ESCAPE '\\'
             OR b.nickname LIKE ? ESCAPE '\\'
             OR EXISTS (SELECT 1 FROM beneficiary_destinations x
                        WHERE x.beneficiary_id = b.id
                          AND x.archived_at IS NULL
                          AND x.identifier LIKE ? ESCAPE '\\'))
      ''';
      parameters.addAll([
        like(term),
        like(term),
        like(isNumber ? digits.replaceFirst(RegExp('^0+'), '') : term),
      ]);
    }
    return _db
        .select(
          '$_select WHERE b.archived_at IS NULL $filter '
          'ORDER BY b.display_name COLLATE NOCASE, b.id',
          parameters,
        )
        .map(_fromRow)
        .toList();
  }

  /// The active beneficiary [phone] is saved for, to be paid there. The phone
  /// is in its stored form, such as `250788123456`.
  Beneficiary? withPhone(String phone) {
    for (final beneficiary in active(search: phone)) {
      for (final destination in beneficiary.destinations) {
        if (destination.kind == DestinationKind.phone &&
            destination.identifier == phone) {
          return beneficiary.withDestination(destination);
        }
      }
    }
    return null;
  }

  /// Whether an active beneficiary has [identifier], however it's written. A
  /// masked or short number can't be told, so it counts as saved.
  bool isSaved(String identifier) {
    final key = recipientNumberKey(identifier);
    if (key == null) return true;
    return active().any(
      (beneficiary) => beneficiary.destinations.any(
        (destination) => recipientNumberKey(destination.identifier) == key,
      ),
    );
  }

  /// Who money spent in [transactionId] went to, when it could be saved as a
  /// beneficiary: a number, merchant code or bank account that's in no active
  /// beneficiary yet. Null for anything else.
  ({DestinationKind kind, String identifier, String? name})? toSave(
    String transactionId,
  ) {
    final row = _db
        .select(
          '''
      SELECT t.counterparty_identifier, t.counterparty_name,
             p.destination_kind
      FROM transactions t
      LEFT JOIN payment_intents p ON p.id = t.payment_intent_id
      WHERE t.id = ? AND t.beneficiary_id IS NULL
        AND t.type IN ('PAYMENT', 'EXPENSE')
        AND t.reverses_transaction_id IS NULL
        AND t.counterparty_identifier IS NOT NULL
      ''',
          [transactionId],
        )
        .firstOrNull;
    if (row == null) return null;
    final paid = row['counterparty_identifier'] as String;
    final wire = row['destination_kind'] as String?;
    // Sent by tunga, it's known; read from a text, it's told by its digits.
    final kind = wire == null
        ? typedDestinationKind(paid)
        : DestinationKind.fromWire(wire);
    if (kind == null ||
        kind == DestinationKind.airtime ||
        kind == DestinationKind.tax ||
        isSaved(paid)) {
      return null;
    }
    final identifier = kind == DestinationKind.phone
        ? normalizeRwandaPhone(paid)
        : paid.replaceAll(RegExp(r'\s'), '');
    if (identifier == null) return null;
    final name = (row['counterparty_name'] as String?)?.trim();
    return (
      kind: kind,
      identifier: identifier,
      name: name == null || name.isEmpty ? null : name,
    );
  }

  /// The active beneficiary merchant [code] is saved for.
  Beneficiary? withMerchantCode(String code) {
    for (final beneficiary in active(search: code)) {
      for (final destination in beneficiary.destinations) {
        if (destination.kind == DestinationKind.merchantCode &&
            destination.identifier == code) {
          return beneficiary.withDestination(destination);
        }
      }
    }
    return null;
  }

  /// Links transactions not yet linked that were with [id], going by the
  /// numbers and names providers' texts gave, and says how many.
  int linkTransactions(String id) =>
      BeneficiaryMatcher(_db, now: _now).linkPast(id);

  List<Beneficiary> archived() => _db
      .select(
        '$_select WHERE b.archived_at IS NOT NULL '
        'ORDER BY b.display_name COLLATE NOCASE, b.id',
      )
      .map(_fromRow)
      .toList();

  /// The active beneficiaries paid most recently.
  List<Beneficiary> recent({int limit = 5}) => _db
      .select(
        '''
        $_select
        JOIN (SELECT beneficiary_id, MAX(occurred_at) AS last_paid
              FROM transactions
              WHERE beneficiary_id IS NOT NULL
              GROUP BY beneficiary_id) p ON p.beneficiary_id = b.id
        WHERE b.archived_at IS NULL
        ORDER BY p.last_paid DESC, b.id
        LIMIT ?
        ''',
        [limit],
      )
      .map(_fromRow)
      .toList();

  /// The active beneficiaries sent money most often in the last [days] days,
  /// the one paid most recently first when it's a tie. Payments reversed
  /// since don't count.
  List<Beneficiary> mostPaid({int limit = 5, int days = 30}) => _db
      .select(
        '''
        $_select
        JOIN (SELECT beneficiary_id, COUNT(*) AS times,
                     MAX(occurred_at) AS last_paid
              FROM transactions t
              WHERE beneficiary_id IS NOT NULL
                AND type IN ('EXPENSE', 'PAYMENT')
                AND occurred_at >= ?
                AND NOT EXISTS (SELECT 1 FROM transactions r
                                WHERE r.reverses_transaction_id = t.id)
              GROUP BY beneficiary_id) p ON p.beneficiary_id = b.id
        WHERE b.archived_at IS NULL
        ORDER BY p.times DESC, p.last_paid DESC, b.id
        LIMIT ?
        ''',
        [
          _now().toUtc().subtract(Duration(days: days)).toIso8601String(),
          limit,
        ],
      )
      .map(_fromRow)
      .toList();

  /// Phone numbers and merchant codes paid at least [times] times in the
  /// last [days] days that aren't saved for anyone, even someone archived,
  /// most paid first. Each comes with the name the latest payment gave.
  /// Payments reversed since, airtime, and masked numbers don't count.
  List<({DestinationKind kind, String identifier, String? name, int times})>
  unsavedOftenPaid({int times = 3, int days = 90}) {
    final saved = {
      for (final row in _db.select(
        'SELECT kind, identifier FROM beneficiary_destinations '
        "WHERE kind IN ('PHONE', 'MERCHANT_CODE')",
      ))
        if (row['kind'] == 'PHONE')
          normalizeRwandaPhone(row['identifier'] as String)
        else
          'merchant:${row['identifier']}',
    };
    final counts = <String, int>{};
    final names = <String, String?>{};
    for (final row in _db.select(
      '''
      SELECT counterparty_identifier, counterparty_name,
             (SELECT i.destination_kind FROM payment_intents i
              WHERE i.id = t.payment_intent_id) AS paid_as
      FROM transactions t
      WHERE beneficiary_id IS NULL
        AND type IN ('EXPENSE', 'PAYMENT')
        AND counterparty_identifier IS NOT NULL
        AND occurred_at >= ?
        AND NOT EXISTS (SELECT 1 FROM transactions r
                        WHERE r.reverses_transaction_id = t.id)
        AND NOT EXISTS (SELECT 1 FROM payment_intents i
                        WHERE i.id = t.payment_intent_id
                          AND i.destination_kind = 'AIRTIME')
      ORDER BY occurred_at, id
      ''',
      [_now().toUtc().subtract(Duration(days: days)).toIso8601String()],
    )) {
      final identifier = row['counterparty_identifier'] as String;
      final paidAs = row['paid_as'] as String?;
      final phone = paidAs == null || paidAs == 'PHONE'
          ? normalizeRwandaPhone(identifier)
          : null;
      // A merchant code: paid as one, or a short number that isn't a phone.
      // Bank account numbers are longer.
      final code =
          phone == null &&
              (paidAs == 'MERCHANT_CODE' ||
                  (paidAs == null && RegExp(r'^\d{4,8}$').hasMatch(identifier)))
          ? 'merchant:$identifier'
          : null;
      final key = phone ?? code;
      if (key == null || saved.contains(key)) continue;
      counts[key] = (counts[key] ?? 0) + 1;
      final name = (row['counterparty_name'] as String?)?.trim();
      if (name != null && name.isNotEmpty) names[key] = name;
    }
    const merchant = 'merchant:';
    final often = [
      for (final MapEntry(key: key, value: count) in counts.entries)
        if (count >= times)
          key.startsWith(merchant)
              ? (
                  kind: DestinationKind.merchantCode,
                  identifier: key.substring(merchant.length),
                  name: names[key],
                  times: count,
                )
              : (
                  kind: DestinationKind.phone,
                  identifier: key,
                  name: names[key],
                  times: count,
                ),
    ]..sort((a, b) => b.times.compareTo(a.times));
    return often;
  }

  Beneficiary byId(String id) {
    final rows = _db.select('$_select WHERE b.id = ?', [id]);
    if (rows.isEmpty) {
      throw const BeneficiaryException(
        BeneficiaryErrorCode.notFound,
        'This beneficiary no longer exists.',
      );
    }
    return _fromRow(rows.first);
  }

  /// Saved beneficiaries that may be this same one: the same name, or an
  /// archived beneficiary with the same destination. An active beneficiary with
  /// the same destination can't be saved twice, so saving reports that instead.
  List<Beneficiary> likelyDuplicates({
    required String name,
    required DestinationKind kind,
    required String identifier,
    String? exceptId,
  }) {
    String key(String text) =>
        text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    final destination = normalizeDestination(kind, identifier);
    return [
      for (final other in [...active(), ...archived()])
        if (other.id != exceptId &&
            (key(other.displayName) == key(name) ||
                (other.isArchived && other.identifier == destination)))
          other,
    ];
  }

  /// Saves a new beneficiary. Throws [BeneficiaryException] if the name or
  /// destination isn't valid, or the destination is already saved.
  String add({
    required String name,
    required PartyType partyType,
    required DestinationKind kind,
    required String provider,
    required String identifier,
    String? nickname,
    String? note,
  }) {
    final cleanName = _requireName(name);
    final destination = _requireDestination(kind, identifier);
    return _inTransaction(() {
      _requireFree(kind, provider, destination);
      final id = _newId();
      final at = _timestamp();
      _db.execute(
        'INSERT INTO beneficiaries (id, display_name, party_type, nickname, '
        'note, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
        [id, cleanName, partyType.wire, _clean(nickname), _clean(note), at, at],
      );
      _insertDestination(id, kind, provider, destination, at);
      return id;
    });
  }

  /// Changes a beneficiary for future payments, keeping an audit trail. The
  /// destination given replaces their main one.
  void update({
    required String id,
    required String name,
    required PartyType partyType,
    required DestinationKind kind,
    required String provider,
    required String identifier,
    String? nickname,
    String? note,
  }) {
    final cleanName = _requireName(name);
    final destination = _requireDestination(kind, identifier);
    _inTransaction(() {
      final current = byId(id);
      final cleanNickname = _clean(nickname);
      final cleanNote = _clean(note);
      final at = _timestamp();
      void audit(String field, String? before, String? after) {
        if (before != after) _audit(id, field, before, after, at);
      }

      audit('display_name', current.displayName, cleanName);
      audit('party_type', current.partyType.wire, partyType.wire);
      audit('nickname', current.nickname, cleanNickname);
      audit('note', current.note, cleanNote);
      _db.execute(
        'UPDATE beneficiaries SET display_name = ?, party_type = ?, '
        'nickname = ?, note = ?, updated_at = ? WHERE id = ?',
        [cleanName, partyType.wire, cleanNickname, cleanNote, at, id],
      );

      final isSameDestination =
          current.kind == kind &&
          current.provider == provider &&
          current.identifier == destination;
      if (!isSameDestination) {
        _requireFree(kind, provider, destination, exceptId: id);
        _db.execute(
          'UPDATE beneficiary_destinations SET archived_at = ?, updated_at = ? '
          'WHERE id = ?',
          [at, at, current.destinationId],
        );
        _insertDestination(id, kind, provider, destination, at);
        audit(
          'destination',
          '${current.provider}:${current.identifier}',
          '$provider:$destination',
        );
      }
    });
  }

  /// Adds somewhere else to pay this beneficiary.
  void addDestination({
    required String beneficiaryId,
    required DestinationKind kind,
    required String provider,
    required String identifier,
  }) {
    final destination = _requireDestination(kind, identifier);
    _inTransaction(() {
      _requireFree(kind, provider, destination, ownerId: beneficiaryId);
      final at = _timestamp();
      _insertDestination(beneficiaryId, kind, provider, destination, at);
      _audit(beneficiaryId, 'destination', null, '$provider:$destination', at);
    });
  }

  /// Replaces one destination, leaving the others as they are.
  void updateDestination({
    required String destinationId,
    required DestinationKind kind,
    required String provider,
    required String identifier,
  }) {
    final destination = _requireDestination(kind, identifier);
    _inTransaction(() {
      final current = _destination(destinationId);
      final beneficiaryId = current['beneficiary_id'] as String;
      final isSame =
          current['kind'] == kind.wire &&
          current['provider'] == provider &&
          current['identifier'] == destination;
      if (isSame) return;
      _requireFree(
        kind,
        provider,
        destination,
        exceptDestinationId: destinationId,
        ownerId: beneficiaryId,
      );
      final at = _timestamp();
      _db.execute(
        'UPDATE beneficiary_destinations SET archived_at = ?, updated_at = ? '
        'WHERE id = ?',
        [at, at, destinationId],
      );
      _insertDestination(beneficiaryId, kind, provider, destination, at);
      _audit(
        beneficiaryId,
        'destination',
        '${current['provider']}:${current['identifier']}',
        '$provider:$destination',
        at,
      );
    });
  }

  /// Removes one destination. A beneficiary always keeps at least one.
  void removeDestination(String destinationId) {
    _inTransaction(() {
      final current = _destination(destinationId);
      final beneficiaryId = current['beneficiary_id'] as String;
      if (_activeDestinations(beneficiaryId).length < 2) {
        throw const BeneficiaryException(
          BeneficiaryErrorCode.invalidDestination,
          'A beneficiary needs somewhere to be paid.',
        );
      }
      final at = _timestamp();
      _db.execute(
        'UPDATE beneficiary_destinations SET archived_at = ?, updated_at = ? '
        'WHERE id = ?',
        [at, at, destinationId],
      );
      _audit(
        beneficiaryId,
        'destination',
        '${current['provider']}:${current['identifier']}',
        null,
        at,
      );
    });
  }

  Row _destination(String id) {
    final rows = _db.select(
      'SELECT * FROM beneficiary_destinations WHERE id = ?',
      [id],
    );
    if (rows.isEmpty) {
      throw const BeneficiaryException(
        BeneficiaryErrorCode.notFound,
        'This beneficiary no longer exists.',
      );
    }
    return rows.first;
  }

  List<BeneficiaryDestination> _activeDestinations(String beneficiaryId) => _db
      .select(
        'SELECT id, kind, provider, identifier FROM beneficiary_destinations '
        'WHERE beneficiary_id = ? AND archived_at IS NULL '
        'ORDER BY created_at, id',
        [beneficiaryId],
      )
      .map(
        (row) => BeneficiaryDestination(
          id: row['id'] as String,
          kind: DestinationKind.fromWire(row['kind'] as String),
          provider: row['provider'] as String,
          identifier: row['identifier'] as String,
        ),
      )
      .toList();

  /// Removes a beneficiary from active lists. Past payments are unaffected.
  void archive(String id) {
    _inTransaction(() {
      if (byId(id).isArchived) {
        throw const BeneficiaryException(
          BeneficiaryErrorCode.alreadyArchived,
          'This beneficiary is already archived.',
        );
      }
      final at = _timestamp();
      _db.execute(
        'UPDATE beneficiaries SET archived_at = ?, updated_at = ? WHERE id = ?',
        [at, at, id],
      );
      _db.execute(
        'UPDATE beneficiary_destinations SET archived_at = ?, updated_at = ? '
        'WHERE beneficiary_id = ? AND archived_at IS NULL',
        [at, at, id],
      );
      _audit(id, 'archived_at', null, at, at);
    });
  }

  /// Returns an archived beneficiary to active lists, with the destinations it
  /// had when it was archived.
  void restore(String id) {
    _inTransaction(() {
      final current = byId(id);
      if (!current.isArchived) {
        throw const BeneficiaryException(
          BeneficiaryErrorCode.notArchived,
          'This beneficiary isn\'t archived.',
        );
      }
      // Archiving stamps them all with the same time as the beneficiary.
      final destinations = _db.select(
        '''
        SELECT d.id, d.kind, d.provider, d.identifier
        FROM beneficiary_destinations d
        JOIN beneficiaries b ON b.id = d.beneficiary_id
        WHERE d.beneficiary_id = ? AND d.archived_at = b.archived_at
        ''',
        [id],
      );
      for (final row in destinations) {
        _requireFree(
          DestinationKind.fromWire(row['kind'] as String),
          row['provider'] as String,
          row['identifier'] as String,
          exceptId: id,
        );
      }
      final at = _timestamp();
      _db.execute(
        'UPDATE beneficiaries SET archived_at = NULL, updated_at = ? '
        'WHERE id = ?',
        [at, id],
      );
      for (final row in destinations) {
        _db.execute(
          'UPDATE beneficiary_destinations SET archived_at = NULL, '
          'updated_at = ? WHERE id = ?',
          [at, row['id']],
        );
      }
      _audit(id, 'archived_at', 'set', null, at);
    });
  }

  void _insertDestination(
    String beneficiaryId,
    DestinationKind kind,
    String provider,
    String identifier,
    String at,
  ) {
    _db.execute(
      'INSERT INTO beneficiary_destinations (id, beneficiary_id, kind, '
      'provider, identifier, created_at, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [_newId(), beneficiaryId, kind.wire, provider, identifier, at, at],
    );
  }

  /// A number belongs to one person, whichever provider it was saved under. An
  /// account number is different: two banks can each have the same one.
  void _requireFree(
    DestinationKind kind,
    String provider,
    String identifier, {
    String? exceptId,
    String? exceptDestinationId,
    String? ownerId,
  }) {
    final rows = _db.select(
      '''
      SELECT b.id, b.display_name FROM beneficiary_destinations d
      JOIN beneficiaries b ON b.id = d.beneficiary_id
      WHERE d.archived_at IS NULL AND d.kind = ? AND d.identifier = ?
        AND d.beneficiary_id IS NOT ?
        AND d.id IS NOT ?
        AND (d.kind <> ? OR d.provider = ?)
      ''',
      [
        kind.wire,
        identifier,
        exceptId,
        exceptDestinationId,
        DestinationKind.bankAccount.wire,
        provider,
      ],
    );
    if (rows.isNotEmpty) {
      final name = rows.first['display_name'];
      final what = kind.label.toLowerCase();
      throw BeneficiaryException(
        BeneficiaryErrorCode.duplicateDestination,
        rows.first['id'] == ownerId
            ? '$name already has this $what.'
            : 'This $what is already saved for $name.',
      );
    }
  }

  String _requireName(String name) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw const BeneficiaryException(
        BeneficiaryErrorCode.invalidName,
        'Enter a name for this beneficiary.',
      );
    }
    return clean;
  }

  String _requireDestination(DestinationKind kind, String identifier) {
    // A Doc ID is for one declaration, so it's never saved.
    final destination = kind == DestinationKind.tax
        ? null
        : normalizeDestination(kind, identifier);
    if (destination == null) {
      throw BeneficiaryException(
        BeneficiaryErrorCode.invalidDestination,
        'Enter a valid ${kind.label.toLowerCase()}.',
      );
    }
    return destination;
  }

  String? _clean(String? value) {
    final text = value?.trim();
    return text == null || text.isEmpty ? null : text;
  }

  Beneficiary _fromRow(Row row) => Beneficiary(
    id: row['id'] as String,
    displayName: row['display_name'] as String,
    partyType: PartyType.fromWire(row['party_type'] as String),
    kind: DestinationKind.fromWire(row['kind'] as String),
    provider: row['provider'] as String,
    identifier: row['identifier'] as String,
    createdAt: DateTime.parse(row['created_at'] as String),
    nickname: row['nickname'] as String?,
    note: row['note'] as String?,
    isArchived: row['archived_at'] != null,
    destinationId: row['destination_id'] as String,
    destinations: _activeDestinations(row['id'] as String),
  );

  void _audit(
    String id,
    String field,
    String? oldValue,
    String? newValue,
    String at,
  ) {
    _db.execute(
      'INSERT INTO audit_log (id, entity_type, entity_id, field, old_value, '
      'new_value, changed_at) VALUES (?, ?, ?, ?, ?, ?, ?)',
      [_newId(), 'beneficiary', id, field, oldValue, newValue, at],
    );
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
