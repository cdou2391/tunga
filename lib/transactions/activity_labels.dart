import 'package:flutter/material.dart' show IconData, Widget;

import '../accounts/account_labels.dart';
import '../brands/brand_icon.dart';
import '../brands/brand_resolver.dart';
import '../beneficiaries/beneficiary_types.dart';
import '../categories/category_icons.dart';
import '../ledger/currency.dart';
import '../ledger/ledger_types.dart';

String? _clean(String? value) {
  final text = value?.trim();
  return text == null || text.isEmpty ? null : text;
}

/// Categories identify ordinary income and payments; other movements retain
/// their type's icon so transfers and corrections remain recognizable.
IconData itemIcon(ActivityItem item) => switch (item.type) {
  TransactionType.income ||
  TransactionType.expense ||
  TransactionType.payment => categoryIcon(
    item.categoryId,
    iconKey: item.categoryIconKey,
  ),
  _ => item.type.icon,
};

/// The mark of the brand a payment went to, shown in place of [itemIcon]; null
/// to show the icon. Only who was paid counts: never the bank or wallet the
/// money went through, nor a description. It changes nothing but the look.
Widget? itemLeading(ActivityItem item, {double size = 40}) {
  if (item.type != TransactionType.expense &&
      item.type != TransactionType.payment) {
    return null;
  }
  final brand = BrandResolver.forCounterparty(item.counterpartyName);
  return brand != null && brand.hasMark
      ? BrandIcon(brand: brand, size: size)
      : null;
}

/// The line a person recognizes a transaction by.
String activityTitle({
  required TransactionType type,
  String? description,
  String? counterpartyName,
  String? counterpartyIdentifier,
  String? categoryName,
  String? transferTitle,
}) =>
    _clean(counterpartyName) ??
    (_clean(counterpartyIdentifier) == null
        ? null
        : formatDestination(counterpartyIdentifier!)) ??
    _clean(description) ??
    (type == TransactionType.transfer ? transferTitle : null) ??
    ((type == TransactionType.income ||
            type == TransactionType.expense ||
            type == TransactionType.payment)
        ? _clean(categoryName)
        : null) ??
    type.label;

String itemTitle(ActivityItem item) {
  final from = item.lines.where((line) => line.amountMinor < 0).firstOrNull;
  final to = item.lines.where((line) => line.amountMinor > 0).firstOrNull;
  return activityTitle(
    type: item.type,
    description: item.description,
    counterpartyName: item.counterpartyName,
    counterpartyIdentifier: item.counterpartyIdentifier,
    categoryName: item.categoryName,
    transferTitle: from != null && to != null
        ? '${from.accountName} to ${to.accountName}'
        : null,
  );
}

/// An amount with an explicit sign, such as `- RWF 3,000`.
String signedMoney(int minor, String currency) =>
    '${minor > 0 ? '+' : '−'}${formatMoney(minor.abs(), currency)}';

/// Whether money left one tracked account and arrived in another, as in a
/// transfer or its reversal.
/// Whether the money itself leaves one account for another. A charge taken
/// from the account money arrived in doesn't make it a move.
bool _movesBetweenAccounts(ActivityItem item) =>
    item.lines.any((line) => !line.isFee && line.amountMinor < 0) &&
    item.lines.any((line) => !line.isFee && line.amountMinor > 0);

/// The amount to show for [item], on one account or across all of them.
///
/// Money moving between the person's own accounts has no effect across all of
/// them, so without an account it shows how much moved, with no sign.
/// What a line in a list of transactions is called, with its category when it
/// also has a recipient.
String itemListTitle(ActivityItem item) {
  final title = itemTitle(item);
  final category = item.categoryName;
  final hasRecipient =
      item.counterpartyName != null || item.counterpartyIdentifier != null;
  return hasRecipient && category != null && category != 'Uncategorized'
      ? '$category – $title'
      : title;
}

String itemAmount(ActivityItem item, {String? accountId}) {
  if (item.lines.isEmpty) return '';
  final currency = item.lines.first.currency;
  if (accountId != null) {
    final line = item.lines.firstWhere(
      (line) => line.accountId == accountId,
      orElse: () => item.lines.first,
    );
    return signedMoney(item.amountOn(accountId), line.currency);
  }
  if (_movesBetweenAccounts(item)) {
    final out = item.lines.firstWhere(
      (line) => !line.isFee && line.amountMinor < 0,
      orElse: () => item.lines.first,
    );
    return formatMoney(out.amountMinor.abs(), out.currency);
  }
  final total = item.lines.fold(0, (sum, line) => sum + line.amountMinor);
  return signedMoney(total, currency);
}

/// The fee in [item], on [accountId] if given, without what it was paid on.
String itemFeeAmount(ActivityItem item, {String? accountId}) {
  final fees = item.lines.where(
    (line) => line.isFee && (accountId == null || line.accountId == accountId),
  );
  if (fees.isEmpty) return '';
  return signedMoney(
    fees.fold(0, (sum, line) => sum + line.amountMinor),
    fees.first.currency,
  );
}

/// Whether [item] should read as money arriving.
bool itemIsPositive(ActivityItem item, {String? accountId}) {
  if (accountId != null) return item.amountOn(accountId) > 0;
  if (_movesBetweenAccounts(item)) return false;
  return item.lines.fold(0, (sum, line) => sum + line.amountMinor) > 0;
}

/// What supports [item], naming the sender ID when a provider's message did,
/// such as `Confirmed by M-Money`.
String evidenceLabel(ActivityItem item) =>
    item.evidence == TransactionEvidence.confirmedByMessage &&
        item.messageSender != null
    ? 'Confirmed by ${item.messageSender}'
    : item.evidence.label;

extension TransactionEvidenceLabels on TransactionEvidence {
  String get label => switch (this) {
    TransactionEvidence.userRecorded => 'Recorded by you',
    TransactionEvidence.userReported => 'Reported by you',
    TransactionEvidence.confirmedByMessage => 'Confirmed by message',
    TransactionEvidence.providerConfirmed => 'Confirmed by provider',
  };
}

/// [subtitle], with what a transaction was in another currency when it had a
/// conversion: what a purchase cost in the currency it was made in, or what a
/// transfer between currencies arrived as.
String withConversion(String subtitle, ActivityItem item) {
  final conversion = item.conversion;
  if (conversion == null) return subtitle;
  final other = item.type == TransactionType.transfer
      ? '→ ${conversion.settled.format()}'
      : conversion.original.format();
  return '$subtitle · $other';
}
