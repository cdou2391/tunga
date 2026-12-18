import 'package:flutter/material.dart';

import '../ledger/ledger_types.dart';

export '../ledger/wallet_funding.dart' show supportedPaymentProvider;

const List<String> mobileWalletProviders = ['MTN MoMo', 'Airtel Money'];

/// Rwanda's main banks. Bank of Kigali and BPR are the two largest, and the rest
/// are in no particular order, because no ranking of them was found.
const List<String> bankProviders = [
  'Bank of Kigali',
  'BPR Bank',
  'I&M Bank',
  'Equity Bank',
  'Ecobank',
  'Access Bank',
  'GT Bank',
  'NCBA Bank',
  'Bank of Africa',
  'Zigama CSS',
];

/// The choice for a bank that isn't listed, which is then typed instead.
const String otherProvider = 'Other';

extension TrackedAccountTypeLabels on TrackedAccountType {
  String get label => switch (this) {
    TrackedAccountType.bank => 'Current bank account',
    TrackedAccountType.savings => 'Savings bank account',
    TrackedAccountType.cash => 'Cash',
    TrackedAccountType.mobileWallet => 'Mobile money wallet',
    TrackedAccountType.creditCard => 'Credit card',
    TrackedAccountType.prepaidCard => 'Prepaid card',
    TrackedAccountType.investment => 'Investment',
    TrackedAccountType.other => 'Other',
  };

  /// A word or two for a badge, such as `Savings`.
  String get shortLabel => switch (this) {
    TrackedAccountType.bank => 'Current',
    TrackedAccountType.savings => 'Savings',
    TrackedAccountType.cash => 'Cash',
    TrackedAccountType.mobileWallet => 'Mobile money',
    TrackedAccountType.creditCard => 'Credit card',
    TrackedAccountType.prepaidCard => 'Prepaid card',
    TrackedAccountType.investment => 'Investment',
    TrackedAccountType.other => 'Other',
  };

  IconData get icon => switch (this) {
    TrackedAccountType.bank => Icons.account_balance_outlined,
    TrackedAccountType.savings => Icons.savings_outlined,
    TrackedAccountType.cash => Icons.payments_outlined,
    TrackedAccountType.mobileWallet => Icons.smartphone_outlined,
    TrackedAccountType.creditCard => Icons.credit_card_outlined,
    TrackedAccountType.prepaidCard => Icons.card_giftcard_outlined,
    TrackedAccountType.investment => Icons.trending_up,
    TrackedAccountType.other => Icons.category_outlined,
  };

  /// Whether the form asks where this account is held.
  bool get hasInstitution => this != TrackedAccountType.cash;

  /// Whether the form insists on knowing where this account is held.
  bool get requiresInstitution =>
      hasInstitution &&
      this != TrackedAccountType.investment &&
      this != TrackedAccountType.other;

  /// Who can hold this account, or null if that's just typed.
  List<String>? get providerChoices => switch (this) {
    TrackedAccountType.mobileWallet => mobileWalletProviders,
    TrackedAccountType.bank ||
    TrackedAccountType.savings ||
    TrackedAccountType.creditCard ||
    TrackedAccountType.prepaidCard => const [...bankProviders, otherProvider],
    _ => null,
  };

  bool get hasIdentifier =>
      this != TrackedAccountType.cash && this != TrackedAccountType.other;
}

extension TransactionTypeLabels on TransactionType {
  String get label => switch (this) {
    TransactionType.income => 'Income',
    // Older transactions were recorded as expenses. They're payments now.
    TransactionType.expense => 'Payment',
    TransactionType.payment => 'Payment',
    TransactionType.transfer => 'Transfer',
    TransactionType.openingBalance => 'Opening balance',
    TransactionType.adjustment => 'Balance adjustment',
    TransactionType.refund => 'Refund',
    TransactionType.reversal => 'Reversal',
    TransactionType.fee => 'Fee',
  };

  IconData get icon => switch (this) {
    TransactionType.income => Icons.file_download_outlined,
    TransactionType.expense => Icons.send_outlined,
    TransactionType.payment => Icons.send_outlined,
    TransactionType.transfer => Icons.swap_horiz,
    TransactionType.openingBalance => Icons.flag_outlined,
    TransactionType.adjustment => Icons.tune,
    TransactionType.refund => Icons.undo,
    TransactionType.reversal => Icons.undo,
    TransactionType.fee => Icons.receipt_long_outlined,
  };
}

/// The account's subtitle, such as `MTN MoMo •• 1234`.
String accountSubtitle(TrackedAccount account) {
  final where = account.institution ?? account.type.label;
  final identifier = account.maskedIdentifier;
  return identifier == null ? where : '$where •• $identifier';
}

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// A date and time in the device's time zone, such as `4 Nov 2026, 14:27`.
String formatDateTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '${formatDate(local)}, $hour:$minute';
}

/// A date in the device's time zone, such as `4 Nov 2026`.
String formatDate(DateTime value) {
  final local = value.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}
