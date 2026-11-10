import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../ledger/currency.dart';
import '../ledger/ledger_types.dart';

class TransactionCsv {
  const TransactionCsv(this.bytes, this.transactions, this.entries);
  final Uint8List bytes;
  final int transactions;
  final int entries;
}

typedef CsvEncoder = Future<TransactionCsv> Function(
  List<ActivityItem> items,
  Set<String> accountIds,
);

/// Formatting and UTF-8 encoding run away from the UI isolate.
Future<TransactionCsv> encodeTransactionCsv(
  List<ActivityItem> items,
  Set<String> accountIds,
) => compute(_encode, (items, accountIds));

TransactionCsv _encode((List<ActivityItem>, Set<String>) input) =>
    buildTransactionCsv(input.$1, input.$2);

/// One tracked-account posting per row. A fee never becomes part of principal,
/// and currencies are never combined. The ledger itself is not modified.
TransactionCsv buildTransactionCsv(
  List<ActivityItem> items,
  Set<String> accountIds,
) {
  final output = StringBuffer('\uFEFF'); // Excel also reads Unicode names.
  void row(List<String> values, {int? amountColumn}) {
    output.writeln(
      '${values.indexed.map((cell) => _cell(cell.$2, numeric: cell.$1 == amountColumn)).join(',')}\r',
    );
  }

  row(const [
    'Transaction ID',
    'Ranga reference',
    'Provider reference',
    'Date and time (UTC)',
    'Type',
    'Account ID',
    'Account',
    'Amount',
    'Currency',
    'Entry',
    'Category',
    'Description',
    'Note',
    'Recipient',
    'Destination',
    'Origin',
    'Evidence',
    'Reverses transaction ID',
    'Related transaction ID',
  ]);
  var transactions = 0;
  var entries = 0;
  for (final item in items) {
    final lines = item.lines.where(
      (line) => accountIds.contains(line.accountId),
    );
    if (lines.isEmpty) continue;
    transactions++;
    for (final line in lines) {
      row([
        item.id,
        item.reference,
        item.providerReference ?? '',
        item.occurredAt.toUtc().toIso8601String(),
        item.type.wire,
        line.accountId,
        line.accountName,
        _amount(line.amountMinor, line.currency),
        line.currency,
        line.isFee ? 'Fee' : 'Principal',
        line.isFee ? 'Fees' : item.categoryName ?? '',
        item.description ?? '',
        item.note ?? '',
        item.counterpartyName ?? '',
        item.counterpartyIdentifier ?? '',
        item.origin.wire,
        item.evidence.wire,
        item.reversesTransactionId ?? '',
        item.relatedTransactionId ?? '',
      ], amountColumn: 7);
      entries++;
    }
  }
  return TransactionCsv(
    Uint8List.fromList(utf8.encode(output.toString())),
    transactions,
    entries,
  );
}

String _amount(int minor, String currency) {
  final decimals = currencyFor(currency).decimals;
  final digits = minor.abs().toString().padLeft(decimals + 1, '0');
  final sign = minor < 0 ? '-' : '';
  if (decimals == 0) return '$sign$digits';
  return '$sign${digits.substring(0, digits.length - decimals)}.${digits.substring(digits.length - decimals)}';
}

String _cell(String value, {bool numeric = false}) {
  // Quoting alone doesn't stop spreadsheets evaluating user-entered formulas.
  // Signed amounts remain real numbers; only text fields are neutralized.
  if (!numeric &&
      (RegExp(r'^[\s\x00-\x1F\uFEFF]*[=+@-]').hasMatch(value) ||
          RegExp(r'^[\t\r\n]').hasMatch(value))) {
    value = "'$value";
  }
  return '"${value.replaceAll('"', '""')}"';
}
