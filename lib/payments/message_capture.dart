import '../categories/category_keys.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import 'rails/mtn_messages.dart';

/// Updates tracked accounts from providers' messages about money that moved
/// without a payment waiting in Ranga.
///
/// Each message only speaks for its own account: M-Money's for the wallet, and
/// the bank's for the bank account. One movement between the person's own
/// accounts brings two messages, in either order, so the first records the
/// transfer and the second finds it already there.
class MessageCapture {
  MessageCapture(this._ledger);

  final Ledger _ledger;

  static const String _walletProvider = 'MTN MoMo';
  static const String _bank = 'Bank of Kigali';
  static const int _minimumDigits = 4;

  /// The most apart two messages about one movement can be, or a movement and
  /// the same one entered by hand.
  static const Duration _sameMovement = Duration(minutes: 10);

  /// The outcome, or null if this message isn't about a tracked account.
  CaptureResult? record(MoneyMovement movement) {
    final accounts = _ledger.accounts();
    final account = _ownAccount(accounts, movement);
    if (account == null || account.currency != movement.currency) return null;
    // The balance entered when the account was added already includes it.
    if (movement.occurredAt.isBefore(_ledger.accountOpenedAt(account.id))) {
      return null;
    }

    final key = 'message:${movement.reference}';
    if (_ledger.hasTransactionWithKey(key)) return CaptureResult.duplicate;

    final other = _counterpart(accounts, movement, account);
    final signed = movement.isOutgoing ? -movement.amount : movement.amount;
    bool done(String id, int amount, {bool mineOnly = false}) =>
        _ledger.hasRecentMovement(
          accountId: id,
          amountMinor: amount,
          around: movement.occurredAt,
          within: _sameMovement,
          enteredByHandOrTransferOnly: mineOnly,
        );

    final alreadyThere = other == null
        // Two people can send the same amount, so only something the person
        // entered, or one half of a transfer, can be this same movement.
        ? done(account.id, signed, mineOnly: true)
        : done(account.id, signed);
    if (alreadyThere) {
      if (movement.fee == 0) return CaptureResult.duplicate;
      _ledger.recordFeeFromMessage(
        accountId: account.id,
        feeMinor: movement.fee,
        idempotencyKey: key,
        occurredAt: movement.occurredAt,
      );
      return CaptureResult.recorded;
    }

    final makesTransfer = other != null && !done(other.id, -signed);
    _ledger.recordFromMessage(
      fromAccountId: movement.isOutgoing
          ? account.id
          : (makesTransfer ? other.id : null),
      toAccountId: !movement.isOutgoing
          ? account.id
          : (makesTransfer ? other.id : null),
      amountMinor: movement.amount,
      feeAccountId: account.id,
      feeMinor: movement.fee,
      idempotencyKey: key,
      occurredAt: movement.occurredAt,
      counterpartyName: movement.counterpartyName,
      counterpartyIdentifier: movement.counterpartyNumber,
      categoryId: movement.isAirtime
          ? _category(airtimeCategoryId)
          : movement.isUtility
          ? _category(utilitiesCategoryId)
          : null,
      description: movement.description,
      // A message can be faked, so the person says whether it's theirs.
      needsReview: true,
    );
    return CaptureResult.recorded;
  }

  /// The category, if the person still has it.
  String? _category(String id) => _ledger
      .categories(LedgerAccountKind.expense)
      .where((category) => category.id == id)
      .firstOrNull
      ?.id;

  TrackedAccount? _ownAccount(
    List<TrackedAccount> accounts,
    MoneyMovement movement,
  ) => movement.isFromBank
      ? _byNumber(accounts, movement.ownNumber, _bank)
      : _single(accounts.where((a) => a.fundingProvider == _walletProvider));

  TrackedAccount? _counterpart(
    List<TrackedAccount> accounts,
    MoneyMovement movement,
    TrackedAccount own,
  ) {
    if (movement.isCashWithdrawal) {
      return _single(
        accounts.where(
          (a) =>
              a.type == TrackedAccountType.cash && a.currency == own.currency,
        ),
      );
    }
    final number = movement.counterpartyNumber;
    if (number == null) return null;
    final account = movement.isFromBank
        ? _byNumber(
            accounts,
            number,
            _isPhoneNumber(number) ? _walletProvider : _bank,
          )
        : _byNumber(accounts, number, movement.counterpartyBank);
    // Money only moves between two accounts of the same currency here.
    return account?.id == own.id || account?.currency != own.currency
        ? null
        : account;
  }

  /// The one account at [institution] whose saved number is how [number] ends.
  TrackedAccount? _byNumber(
    List<TrackedAccount> accounts,
    String? number,
    String? institution,
  ) {
    if (number == null || institution == null) return null;
    return _single(
      accounts.where((account) {
        final saved = (account.maskedIdentifier ?? '').replaceAll(
          RegExp(r'\D'),
          '',
        );
        return account.institution != null &&
            _plain(account.institution!) == _plain(institution) &&
            saved.length >= _minimumDigits &&
            number.endsWith(saved);
      }),
    );
  }

  /// A Rwandan mobile number, the kind a wallet has.
  bool _isPhoneNumber(String digits) =>
      RegExp(r'^(?:250|0)?7\d{8}$').hasMatch(digits);

  TrackedAccount? _single(Iterable<TrackedAccount> accounts) =>
      accounts.length == 1 ? accounts.single : null;

  String _plain(String text) =>
      text.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
}

/// What capturing a message did.
enum CaptureResult { recorded, duplicate }
