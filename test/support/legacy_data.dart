import 'package:tunga/ledger/ledger_types.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

/// Writes data the way older versions did, directly, because today's ledger
/// expects columns that an old database doesn't have yet.
String legacyAccount(
  Database db, {
  required String name,
  required TrackedAccountType type,
  required int openingBalanceMinor,
  String? institution,
  String? maskedIdentifier,
  String? fundingProvider,
}) {
  final id = const Uuid().v7();
  const at = '2026-01-01T00:00:00.000Z';
  db.execute(
    'INSERT INTO ledger_accounts (id, kind, name, currency, created_at) '
    "VALUES (?, ?, ?, 'RWF', ?)",
    [id, type.kind.wire, name, at],
  );
  db.execute(
    'INSERT INTO tracked_accounts (ledger_account_id, account_type, '
    'institution, masked_identifier, updated_at) VALUES (?, ?, ?, ?, ?)',
    [id, type.wire, institution, maskedIdentifier, at],
  );
  if (fundingProvider != null) {
    db.execute(
      'INSERT INTO funding_sources (ledger_account_id, provider, updated_at) '
      'VALUES (?, ?, ?)',
      [id, fundingProvider, at],
    );
  }
  legacyTransaction(
    db,
    type: 'OPENING_BALANCE',
    from: 'system:opening_balances',
    to: id,
    amountMinor: openingBalanceMinor,
  );
  return id;
}

/// A balanced transaction moving [amountMinor] from [from] to [to].
void legacyTransaction(
  Database db, {
  required String type,
  required String from,
  required String to,
  required int amountMinor,
}) {
  final id = const Uuid().v7();
  db.execute('BEGIN');
  for (final (account, amount) in [(from, -amountMinor), (to, amountMinor)]) {
    db.execute(
      'INSERT INTO ledger_entries (id, transaction_id, ledger_account_id, '
      "amount_minor, currency) VALUES (?, ?, ?, ?, 'RWF')",
      [const Uuid().v7(), id, account, amount],
    );
  }
  db.execute(
    'INSERT INTO transactions (id, type, occurred_at, origin, evidence, '
    "idempotency_key, created_at, updated_at) VALUES (?, ?, '2026-01-01T00:00:00.000Z', 'MANUAL', "
    "'USER_RECORDED', ?, '2026-01-01T00:00:00.000Z', '2026-01-01T00:00:00.000Z')",
    [id, type, id],
  );
  db.execute('COMMIT');
}
