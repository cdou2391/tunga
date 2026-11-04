import 'package:flutter/material.dart';

import '../ledger/ledger_types.dart';

const List<String> mobileWalletProviders = ['MTN MoMo', 'Airtel Money'];

/// The wallet provider Ranga plans to support for payments first.
const String supportedPaymentProvider = 'MTN MoMo';

extension TrackedAccountTypeLabels on TrackedAccountType {
  String get label => switch (this) {
    TrackedAccountType.bank => 'Bank account',
    TrackedAccountType.mobileWallet => 'Mobile money wallet',
    TrackedAccountType.cash => 'Cash',
    TrackedAccountType.savings => 'Savings',
  };

  IconData get icon => switch (this) {
    TrackedAccountType.bank => Icons.account_balance_outlined,
    TrackedAccountType.mobileWallet => Icons.smartphone_outlined,
    TrackedAccountType.cash => Icons.payments_outlined,
    TrackedAccountType.savings => Icons.savings_outlined,
  };

  /// Whether the form must ask where this account is held.
  bool get requiresInstitution =>
      this == TrackedAccountType.bank ||
      this == TrackedAccountType.mobileWallet;

  bool get hasInstitution => this != TrackedAccountType.cash;

  bool get hasIdentifier =>
      this == TrackedAccountType.bank ||
      this == TrackedAccountType.mobileWallet ||
      this == TrackedAccountType.savings;
}

extension TransactionTypeLabels on TransactionType {
  String get label => switch (this) {
    TransactionType.income => 'Income',
    TransactionType.expense => 'Expense',
    TransactionType.payment => 'Payment',
    TransactionType.transfer => 'Transfer',
    TransactionType.openingBalance => 'Opening balance',
    TransactionType.adjustment => 'Balance adjustment',
    TransactionType.refund => 'Refund',
    TransactionType.reversal => 'Reversal',
    TransactionType.fee => 'Fee',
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

/// A date in the device's time zone, such as `4 Nov 2026`.
String formatDate(DateTime value) {
  final local = value.toLocal();
  return '${local.day} ${_months[local.month - 1]} ${local.year}';
}
