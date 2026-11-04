/// The kinds of account the ledger can post to.
enum LedgerAccountKind {
  asset('ASSET'),
  liability('LIABILITY'),
  equity('EQUITY'),
  income('INCOME'),
  expense('EXPENSE');

  const LedgerAccountKind(this.wire);

  final String wire;

  static LedgerAccountKind fromWire(String wire) =>
      values.firstWhere((value) => value.wire == wire);
}

/// The types of account a user can track in the MVP.
enum TrackedAccountType {
  bank('BANK'),
  savings('SAVINGS'),
  cash('CASH'),
  mobileWallet('MOBILE_WALLET'),
  creditCard('CREDIT_CARD', kind: LedgerAccountKind.liability),
  prepaidCard('PREPAID_CARD'),
  investment('INVESTMENT'),
  other('OTHER');

  const TrackedAccountType(this.wire, {this.kind = LedgerAccountKind.asset});

  final String wire;

  /// Whether this type holds money or represents money owed.
  final LedgerAccountKind kind;

  bool get isLiability => kind == LedgerAccountKind.liability;

  static TrackedAccountType fromWire(String wire) =>
      values.firstWhere((value) => value.wire == wire);
}

/// What a posted transaction represents.
enum TransactionType {
  income('INCOME'),
  expense('EXPENSE'),
  payment('PAYMENT'),
  transfer('TRANSFER'),
  openingBalance('OPENING_BALANCE'),
  adjustment('ADJUSTMENT'),
  refund('REFUND'),
  reversal('REVERSAL'),
  fee('FEE');

  const TransactionType(this.wire);

  final String wire;

  static TransactionType fromWire(String wire) =>
      values.firstWhere((value) => value.wire == wire);
}

/// How a transaction entered the ledger.
enum TransactionOrigin {
  manual('MANUAL'),
  imported('IMPORTED'),
  initiated('INITIATED');

  const TransactionOrigin(this.wire);

  final String wire;

  static TransactionOrigin fromWire(String wire) =>
      values.firstWhere((value) => value.wire == wire);
}

/// What supports the claim that the money moved.
enum TransactionEvidence {
  userRecorded('USER_RECORDED'),
  userReported('USER_REPORTED'),
  confirmedByMessage('CONFIRMED_BY_MESSAGE'),
  providerConfirmed('PROVIDER_CONFIRMED');

  const TransactionEvidence(this.wire);

  final String wire;

  static TransactionEvidence fromWire(String wire) =>
      values.firstWhere((value) => value.wire == wire);
}

/// Why the ledger refused an operation.
enum LedgerErrorCode {
  invalidAmount,
  invalidName,
  accountNotFound,
  accountArchived,
  notATrackedAccount,
  currencyMismatch,
  sameAccount,
  categoryNotFound,
  categoryArchived,
  categoryKindMismatch,
  transactionNotFound,
  cannotReverse,
  reversalExceedsOriginal,
  partialReversalNotSupported,
  cannotRecategorize,
  accountAlreadyArchived,
  accountNotArchived,
  cannotBeFavorite,
}

class LedgerException implements Exception {
  const LedgerException(this.code, this.message);

  final LedgerErrorCode code;
  final String message;

  @override
  String toString() => 'LedgerException(${code.name}): $message';
}

/// A tracked account and its balance.
class TrackedAccount {
  const TrackedAccount({
    required this.id,
    required this.name,
    required this.kind,
    required this.type,
    required this.currency,
    required this.balanceMinor,
    this.institution,
    this.maskedIdentifier,
    this.archivedAt,
    this.fundingProvider,
    this.isFavorite = false,
  });

  /// Whether this is the account the person chose to feature.
  final bool isFavorite;

  /// The payment provider this account could pay through, if any. A tracked
  /// account isn't automatically able to make payments.
  final String? fundingProvider;

  final String id;
  final String name;
  final LedgerAccountKind kind;
  final TrackedAccountType type;
  final String currency;

  /// The balance as a person reads it: what an asset holds, or what a
  /// liability owes.
  final int balanceMinor;
  final String? institution;
  final String? maskedIdentifier;
  final DateTime? archivedAt;

  bool get isArchived => archivedAt != null;
}

/// One transaction as it affected one account.
class AccountActivity {
  const AccountActivity({
    required this.transactionId,
    required this.type,
    required this.occurredAt,
    required this.amountMinor,
    this.description,
    this.note,
  });

  final String transactionId;
  final TransactionType type;
  final DateTime occurredAt;

  /// The effect on what the person has: negative when money leaves an account
  /// or a debt grows, and positive when money arrives or a debt shrinks.
  final int amountMinor;
  final String? description;
  final String? note;
}

/// One side of a posted transaction.
class LedgerEntry {
  const LedgerEntry({
    required this.id,
    required this.ledgerAccountId,
    required this.amountMinor,
    required this.currency,
    required this.isFee,
  });

  final String id;
  final String ledgerAccountId;

  /// Positive is a debit and negative is a credit.
  final int amountMinor;
  final String currency;
  final bool isFee;
}

/// A posted transaction with its entries.
class PostedTransaction {
  const PostedTransaction({
    required this.id,
    required this.type,
    required this.occurredAt,
    required this.origin,
    required this.evidence,
    required this.entries,
    this.description,
    this.note,
    this.beneficiaryId,
    this.counterpartyName,
    this.counterpartyIdentifier,
    this.paymentIntentId,
    this.reversesTransactionId,
    this.relatedTransactionId,
  });

  final String id;
  final TransactionType type;
  final DateTime occurredAt;
  final TransactionOrigin origin;
  final TransactionEvidence evidence;
  final List<LedgerEntry> entries;
  final String? description;
  final String? note;
  final String? beneficiaryId;
  final String? counterpartyName;
  final String? counterpartyIdentifier;
  final String? paymentIntentId;
  final String? reversesTransactionId;
  final String? relatedTransactionId;
}
