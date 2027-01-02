import '../beneficiaries/beneficiary_matching.dart';
import '../fx/exchange_rate.dart';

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
  duplicateCategoryName,
  protectedCategory,
  invalidCategoryIcon,
  transactionNotFound,
  cannotReverse,
  reversalExceedsOriginal,
  partialReversalNotSupported,
  cannotRecategorize,
  accountAlreadyArchived,
  accountNotArchived,
  cannotBeFavorite,
  invalidCreditLimit,
  cannotChangeKind,
  alreadyLinked,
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
    this.countsInNetWorth = true,
    this.creditLimitMinor,
  });

  /// A credit card's limit, if saved.
  final int? creditLimitMinor;

  /// What a credit card can still spend: its limit less what's owed. Null
  /// without a limit.
  int? get availableCreditMinor {
    final limit = creditLimitMinor;
    return limit == null ? null : limit - balanceMinor;
  }

  /// Whether its balance is part of net worth and the total balance. An
  /// account holding someone else's money, say, can be left out.
  final bool countsInNetWorth;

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
    this.counterpartyName,
    this.counterpartyIdentifier,
    this.categoryName,
    this.otherAccountName,
  });

  final String transactionId;
  final TransactionType type;
  final DateTime occurredAt;

  /// The effect on what the person has: negative when money leaves an account
  /// or a debt grows, and positive when money arrives or a debt shrinks.
  final int amountMinor;
  final String? description;
  final String? note;
  final String? counterpartyName;
  final String? counterpartyIdentifier;
  final String? categoryName;

  /// The other account's name, for a transfer.
  final String? otherAccountName;
}

/// An income or expense category.
class LedgerCategory {
  const LedgerCategory({
    required this.id,
    required this.name,
    required this.kind,
    this.iconKey = 'category',
    this.archivedAt,
    this.isProtected = false,
  });

  final String id;
  final String name;
  final LedgerAccountKind kind;
  final String iconKey;
  final DateTime? archivedAt;
  final bool isProtected;
  bool get isArchived => archivedAt != null;
}

/// A posted transaction's effect on one tracked account.
class ActivityLine {
  const ActivityLine({
    required this.accountId,
    required this.accountName,
    required this.amountMinor,
    required this.currency,
    required this.isFee,
  });

  final String accountId;
  final String accountName;

  /// Negative when money leaves or a debt grows.
  final int amountMinor;
  final String currency;
  final bool isFee;
}

/// Who a transaction was with, when they aren't a saved beneficiary: their
/// number, or without one their name, keyed as beneficiaries are matched.
class Payee {
  const Payee({this.numberKey, this.nameKey});

  /// Who [item] was with, or null when its text named no one.
  ///
  /// A tax is with RRA whatever its Doc ID, so it goes by name.
  static Payee? of(ActivityItem item) {
    final number = item.isTax
        ? null
        : recipientNumberKey(item.counterpartyIdentifier);
    final name = recipientNameKey(item.counterpartyName);
    if (number == null && name == null) return null;
    return Payee(numberKey: number, nameKey: name);
  }

  final String? numberKey;
  final String? nameKey;
}

/// A posted transaction as the screens show it.
class ActivityItem {
  const ActivityItem({
    required this.id,
    required this.reference,
    required this.type,
    required this.occurredAt,
    required this.origin,
    required this.evidence,
    required this.lines,
    required this.reversedMinor,
    this.providerReference,
    this.description,
    this.note,
    this.counterpartyName,
    this.counterpartyIdentifier,
    this.categoryId,
    this.categoryName,
    this.categoryIconKey,
    this.reversesTransactionId,
    this.relatedTransactionId,
    this.conversion,
    this.needsReview = false,
    this.messageSender,
    this.isTax = false,
    this.beneficiaryId,
  });

  final String id;

  /// The saved beneficiary it was with, if it's linked to one.
  final String? beneficiaryId;

  /// A tax paid through tunga, whose [counterpartyIdentifier] is RRA's Doc ID.
  final bool isTax;

  /// The sender ID of the provider's message that recorded or confirmed it,
  /// such as M-Money or BKeBANK, when tunga knows.
  final String? messageSender;

  /// Recorded from a provider's message that matched none of the person's
  /// payments, and not yet confirmed as theirs or reversed.
  final bool needsReview;

  /// Its conversion between currencies, when it had one: a transfer between
  /// currencies, or a purchase made in one currency and paid from another.
  final Conversion? conversion;

  /// The short reference a person sees.
  final String reference;

  /// The provider's own reference, once one has given it.
  final String? providerReference;
  final TransactionType type;
  final DateTime occurredAt;
  final TransactionOrigin origin;
  final TransactionEvidence evidence;
  final List<ActivityLine> lines;

  /// How much has been reversed or refunded so far.
  final int reversedMinor;
  final String? description;
  final String? note;
  final String? counterpartyName;
  final String? counterpartyIdentifier;
  final String? categoryId;
  final String? categoryName;
  final String? categoryIconKey;
  final String? reversesTransactionId;
  final String? relatedTransactionId;

  /// The total effect on one account.
  int amountOn(String accountId) => lines
      .where((line) => line.accountId == accountId)
      .fold(0, (total, line) => total + line.amountMinor);
}

/// What month figures need to know beyond each transaction. See
/// `Ledger.moneyLinks`.
class MoneyLinks {
  const MoneyLinks({
    this.loanTransfers = const {},
    this.loanRepayments = const {},
    this.loanPayouts = const {},
    this.lentTransfers = const {},
    this.lendings = const {},
    this.collections = const {},
    this.corrected = const {},
    this.reversed = const {},
  });

  /// Transfers that move money between a borrowed loan and an account.
  final Set<String> loanTransfers;

  /// Payments counted as repaying a borrowed loan.
  final Set<String> loanRepayments;

  /// Income counted as money a loan paid out.
  final Set<String> loanPayouts;

  /// Transfers from an account that lent money.
  final Set<String> lentTransfers;

  /// Payments counted as money lent.
  final Set<String> lendings;

  /// Income counted as a borrower repaying a lent loan.
  final Set<String> collections;

  /// For each refund or reversal, the transaction it corrects.
  final Map<String, ({String id, TransactionType type})> corrected;

  /// For each transaction reversed in full or in part, how much of it still
  /// stands: [kept] of [total], both the sum of its money in.
  final Map<String, ({int kept, int total})> reversed;
}

/// What corrections a posted transaction still allows.
class CorrectionOptions {
  const CorrectionOptions({
    required this.remainingMinor,
    required this.currency,
    required this.allowsPartial,
    required this.canRefund,
  });

  /// How much can still be reversed. Zero means nothing more can be.
  final int remainingMinor;
  final String currency;
  final bool allowsPartial;
  final bool canRefund;

  bool get canReverse => remainingMinor > 0;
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
    required this.reference,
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
  final String reference;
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

/// What an import of past provider texts did.
class SmsImportSummary {
  const SmsImportSummary({
    required this.finishedAt,
    required this.texts,
    required this.recorded,
    required this.already,
    required this.notRead,
  });

  final DateTime finishedAt;

  /// The texts looked at.
  final int texts;

  /// Newly recorded, or that settled a payment.
  final int recorded;

  /// Already in tunga.
  final int already;

  /// Not about an account tunga tracks, or not read.
  final int notRead;
}

/// The sender ID that writes each kind of provider message tunga reads.
String? senderIdFor(String? source) => switch (source) {
  'mtn' => 'M-Money',
  'bank alert' => 'BK BANK',
  'bank transfer' || 'bank notification' => 'BKeBANK',
  _ => null,
};

/// An account texts were about that tunga didn't track when they came.
class AccountAlert {
  const AccountAlert({
    required this.key,
    required this.currency,
    required this.texts,
    required this.follows,
    required this.firstSeen,
    this.runningMinor,
    this.balanceMinor,
    this.asOf,
  });

  /// Such as `momo` or `bk:6359`.
  final String key;
  final String currency;

  /// How many texts were about it, and how many of those had a balance that
  /// followed on from the one before.
  final int texts;
  final int follows;

  /// The balance as its texts have moved it since the last one given.
  final int? runningMinor;

  /// The latest balance a text gave, and when.
  final int? balanceMinor;
  final DateTime? asOf;
  final DateTime firstSeen;
}

enum LoanStatus {
  active('ACTIVE'),
  closed('CLOSED');

  const LoanStatus(this.wire);

  final String wire;

  static LoanStatus fromWire(String wire) =>
      values.firstWhere((status) => status.wire == wire);
}

/// Which way a loan's money went.
enum LoanDirection {
  /// The person borrowed it and repays it.
  borrowed('BORROWED'),

  /// The person lent it, and the borrower repays them.
  lent('LENT');

  const LoanDirection(this.wire);

  final String wire;

  static LoanDirection fromWire(String wire) =>
      values.firstWhere((direction) => direction.wire == wire);
}

/// Money borrowed or lent and being repaid. Its balance is what's left of the
/// principal, from its own ledger account.
class Loan {
  const Loan({
    required this.id,
    required this.name,
    required this.lender,
    required this.currency,
    required this.ledgerAccountId,
    required this.status,
    required this.outstandingMinor,
    this.direction = LoanDirection.borrowed,
    this.beneficiaryId,
    this.originalMinor,
    this.startedOn,
    this.rate,
    this.maturityOn,
    this.installmentMinor,
    this.repaidFromProvider,
    this.note,
    this.interestFrom,
  });

  final String id;
  final String name;

  /// The other person: who lent it, or for a lent loan, who borrowed it.
  final String lender;
  final String currency;
  final String ledgerAccountId;
  final LoanStatus status;
  final LoanDirection direction;

  /// For a lent loan, the saved beneficiary who borrowed it, if any.
  final String? beneficiaryId;

  /// What's left of the principal.
  final int outstandingMinor;

  bool get isLent => direction == LoanDirection.lent;

  /// What was borrowed or lent, when known.
  final int? originalMinor;
  final DateTime? startedOn;

  /// The yearly rate as the lender gives it, such as `7.5`, only to show.
  final String? rate;
  final DateTime? maturityOn;
  final int? installmentMinor;

  /// Who texts its repayments, such as MTN MoMo.
  final String? repaidFromProvider;
  final String? note;

  /// When interest started counting for the first repayment tunga records:
  /// the day it was received, or the last repayment before it was added.
  final DateTime? interestFrom;
}

/// A payment counted towards a loan.
class LoanRepayment {
  const LoanRepayment({
    required this.transactionId,
    required this.loanId,
    required this.occurredAt,
    required this.paidMinor,
    this.principalMinor,
    this.balanceAfterMinor,
    this.isEstimated = false,
  });

  final String transactionId;
  final String loanId;
  final DateTime occurredAt;

  /// The whole payment, which counts as spending; for a lent loan, the
  /// whole amount received.
  final int paidMinor;

  /// How much of it lowered the loan; null until the person says.
  final int? principalMinor;
  final int? balanceAfterMinor;

  /// Whether tunga worked the split out from the rate, rather than the
  /// lender's figure.
  final bool isEstimated;

  bool get needsSplit => principalMinor == null;

  /// The rest: interest and any fees.
  int? get interestMinor =>
      principalMinor == null ? null : paidMinor - principalMinor!;
}

/// Money received by text that looks like a borrower repaying a lent loan:
/// from the loan's beneficiary, or a name like the borrower's.
class LoanCollectionOffer {
  const LoanCollectionOffer({
    required this.transactionId,
    required this.loanId,
    required this.loanName,
    required this.borrower,
    required this.amountMinor,
    required this.currency,
    required this.occurredAt,
  });

  final String transactionId;
  final String loanId;
  final String loanName;
  final String borrower;
  final int amountMinor;
  final String currency;
  final DateTime occurredAt;
}

/// Money received by text from a lender, such as a MoMo loan payout, that
/// isn't a loan in tunga yet.
class LoanPayout {
  const LoanPayout({
    required this.transactionId,
    required this.lender,
    required this.accountId,
    required this.amountMinor,
    required this.currency,
    required this.occurredAt,
  });

  final String transactionId;
  final String lender;

  /// The account it came into.
  final String accountId;
  final int amountMinor;
  final String currency;
  final DateTime occurredAt;
}
