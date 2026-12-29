import '../categories/category_keys.dart';
import '../ledger/currency.dart';
import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import 'rails/airtel_messages.dart';
import 'rails/im_bank_messages.dart';
import 'rails/mtn_messages.dart';

/// Updates tracked accounts from providers' messages about money that moved
/// without a payment waiting in tunga.
///
/// Each message only speaks for its own account: M-Money's for the MoMo
/// wallet, AirtelMoney's for the Airtel Money one, and the bank's for the bank
/// account. One movement between the person's own
/// accounts brings two messages, in either order, so the first records the
/// transfer and the second finds it already there.
class MessageCapture {
  MessageCapture(this._ledger);

  final Ledger _ledger;

  static const String _walletProvider = 'MTN MoMo';
  static const String _airtelProvider = 'Airtel Money';
  static const String _bank = 'Bank of Kigali';
  static const int _minimumDigits = 4;

  /// Claims under this, then the other side's reference, mark what a text
  /// quoting that reference recorded.
  static const String _linkedKey = 'linked:';

  /// The most apart two messages about one movement can be, or a movement and
  /// the same one entered by hand.
  static const Duration _sameMovement = Duration(minutes: 10);

  /// The outcome, or null if this message isn't about a tracked account.
  CaptureResult? record(MoneyMovement movement) {
    final accounts = _ledger.accounts();
    final found = _oriented(accounts, movement);
    if (found == null) return null;
    final account = found.$1;
    movement = found.$2;
    if (movement.source == 'card alert') {
      return _recordCardPurchase(movement, account);
    }
    var other = _counterpart(accounts, movement, account);
    // The amount is in the account's currency, or, when the bank texts a
    // transfer out of a dollar account in francs, in the other account's.
    final statedHere = account.currency == movement.currency;
    if (!statedHere && other?.currency != movement.currency) return null;
    // The balance entered when the account was added already includes it.
    if (movement.occurredAt.isBefore(_ledger.accountOpenedAt(account.id))) {
      return null;
    }

    final key = 'message:${movement.reference}';
    // A transfer between currencies recorded with this side estimated: this
    // message has its real amount.
    if (statedHere) {
      final estimate = _ledger.openEstimate(
        accountId: account.id,
        isOutgoing: movement.isOutgoing,
        around: movement.occurredAt,
        within: _sameMovement,
        idempotencyKey: key,
      );
      if (estimate != null) {
        _ledger.correctEstimate(
          transactionId: estimate,
          accountId: account.id,
          actualMinor: movement.amount,
          // Under this message's own key where it's free, so it isn't read
          // again as something new.
          idempotencyKey: _ledger.hasTransactionWithKey(key)
              ? '$key:${account.id}'
              : key,
          occurredAt: movement.occurredAt,
        );
        return CaptureResult.recorded;
      }
    }
    if (_ledger.hasTransactionWithKey(key) || _ledger.hasClaim(key)) {
      return CaptureResult.duplicate;
    }

    if (other != null && other.currency != account.currency) {
      final recorded = _recordAcrossCurrencies(
        movement,
        account,
        other,
        key,
        statedHere: statedHere,
      );
      if (recorded != null) return recorded;
      // With no rate to work the other side out, only this side is recorded.
      if (!statedHere) return null;
      other = null;
    }

    final signed = movement.isOutgoing ? -movement.amount : movement.amount;
    // A bank alert gives only the day, so it can be any time that day.
    final window = movement.isDayOnly
        ? const Duration(hours: 12)
        : _sameMovement;
    String? recent(
      String id,
      int amount, {
      bool mineOnly = false,
      String? source,
      bool unclaimedHere = false,
      Duration? within,
    }) => _ledger.recentMovement(
      accountId: id,
      amountMinor: amount,
      around: movement.occurredAt,
      within: within ?? window,
      enteredByHandOrTransferOnly: mineOnly,
      source: source,
      unclaimedOnAccountId: unclaimedHere ? account.id : null,
      unclaimedOnSource: unclaimedHere ? movement.source : null,
    );

    // Two people can send the same amount, so only something the person
    // entered, or one half of a transfer, can be this same movement. A bank
    // texts its own account's movements, sometimes twice, so there anything
    // no other message has answered for can be.
    final match = recent(
      account.id,
      signed,
      mineOnly: other == null && !movement.isFromBank,
      source: movement.source,
    );
    if (match != null) {
      _ledger.claimMovement(
        transactionId: match,
        accountId: account.id,
        messageKey: key,
        source: movement.source,
      );
      final extraFee = movement.fee - _ledger.feeRecordedOn(match, account.id);
      if (extraFee <= 0) return CaptureResult.duplicate;
      _ledger.recordFeeFromMessage(
        accountId: account.id,
        feeMinor: extraFee,
        idempotencyKey: key,
        occurredAt: movement.occurredAt,
        relatedTransactionId: match,
      );
      return CaptureResult.recorded;
    }

    // The other side already has this movement, unless it's one an earlier
    // text like this one already answered for here. I&M's texts give only the
    // day, so what they recorded can be any time that day.
    final onOther = other == null
        ? null
        : recent(
            other.id,
            -signed,
            unclaimedHere: true,
            within: other.institution == imBankInstitution
                ? const Duration(hours: 12)
                : null,
          );

    // The other side's text, read first, may have recorded it as money paid
    // or received, not knowing it went between the person's own accounts:
    // found by the reference one text quotes from the other, or by this text
    // naming the other account. Then that becomes the transfer.
    final linked = movement.linkedReference;
    // MTN's texts are kept under `mtn-` and their ID; others quote the ID.
    final half =
        (linked == null
            ? null
            : _ledger.transactionIdForKey('message:$linked') ??
                  _ledger.transactionIdForKey('message:mtn-$linked')) ??
        _ledger.claimedTransaction(
          '$_linkedKey${movement.reference.replaceFirst(RegExp('^mtn-'), '')}',
        ) ??
        onOther;
    if (half != null &&
        _ledger.mergeIntoTransfer(
          transactionId: half,
          accountId: account.id,
          isOutgoing: movement.isOutgoing,
          amountMinor: movement.amount,
          occurredAt: movement.isDayOnly ? null : movement.occurredAt,
        )) {
      _ledger.claimMovement(
        transactionId: half,
        accountId: account.id,
        messageKey: key,
        source: movement.source,
      );
      if (movement.fee > 0) {
        _ledger.recordFeeFromMessage(
          accountId: account.id,
          feeMinor: movement.fee,
          idempotencyKey: key,
          occurredAt: movement.occurredAt,
          relatedTransactionId: half,
        );
      }
      return CaptureResult.recorded;
    }

    final makesTransfer = other != null && onOther == null;
    final recorded = _ledger.recordFromMessage(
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
      counterpartyName:
          movement.counterpartyName ??
          (movement.isMerchant
              ? _ledger.beneficiaries
                    .withMerchantCode(movement.counterpartyNumber!)
                    ?.displayName
              : null),
      counterpartyIdentifier: movement.counterpartyNumber,
      categoryId: movement.isAirtime
          ? _category(airtimeCategoryId)
          : movement.isUtility
          ? _utilityCategory(movement)
          : movement.isTax
          ? _taxesCategory()
          : null,
      description: movement.description,
      // A message can be faked, so the person says whether it's theirs.
      needsReview: true,
    );
    _ledger.claimMovement(
      transactionId: recorded,
      accountId: account.id,
      messageKey: key,
      source: movement.source,
    );
    // So the other side's text, when it comes, can find it by its reference.
    if (linked != null) {
      _ledger.claimMovement(
        transactionId: recorded,
        accountId: account.id,
        messageKey: '$_linkedKey$linked',
        source: 'linked',
      );
    }
    return CaptureResult.recorded;
  }

  /// How far a card's fallen balance can be from the published rate's amount
  /// and still be taken as this purchase: room for the bank's markup and fees,
  /// but not for another charge that sent no text.
  static const double _dropTolerance = 0.15;

  /// A purchase with a card. Paid in another currency, the card's own amount is
  /// how far its available balance fell since its last text, which includes
  /// the bank's own rate and fees. That holds only while nothing else touched
  /// the card in between, so it's checked against the latest published rate
  /// and used only within [_dropTolerance] of it; otherwise the amount is
  /// worked out from that rate. With no rate to check against, the fall is
  /// kept as an estimate. Null if neither can say.
  CaptureResult? _recordCardPurchase(
    MoneyMovement movement,
    TrackedAccount card,
  ) {
    if (movement.occurredAt.isBefore(_ledger.accountOpenedAt(card.id))) {
      return null;
    }
    final key = 'message:${movement.reference}';
    if (_ledger.hasTransactionWithKey(key) || _ledger.hasClaim(key)) {
      return CaptureResult.duplicate;
    }
    final available = movement.balanceCurrency == card.currency
        ? movement.balanceMinor
        : null;
    final before = _ledger.textBalance(card.id)?.latestMinor;
    if (available != null) {
      _ledger.saveTextBalance(
        card.id,
        trustedMinor: null,
        latestMinor: available,
      );
    }
    final paidHere = movement.currency == card.currency;
    final int amount;
    var isEstimate = false;
    if (paidHere) {
      amount = movement.amount;
    } else {
      final atRate = _ledger.rates
          .latest(movement.currency, card.currency)
          ?.rate
          .convert(Money(movement.amount, movement.currency))
          .minor;
      final fell = before != null && available != null && before > available
          ? before - available
          : null;
      if (fell != null &&
          (atRate == null ||
              (fell - atRate).abs() <= atRate * _dropTolerance)) {
        amount = fell;
        isEstimate = atRate == null;
      } else if (atRate != null && atRate > 0) {
        amount = atRate;
        isEstimate = true;
      } else {
        return null;
      }
    }
    final recorded = _ledger.recordFromMessage(
      fromAccountId: card.id,
      amountMinor: amount,
      feeAccountId: card.id,
      idempotencyKey: key,
      occurredAt: movement.occurredAt,
      counterpartyName: movement.counterpartyName,
      description: paidHere
          ? null
          : formatMoney(movement.amount, movement.currency),
      originalAmount: paidHere
          ? null
          : Money(movement.amount, movement.currency),
      isEstimate: isEstimate,
      // A message can be faked, so the person says whether it's theirs.
      needsReview: true,
    );
    _ledger.claimMovement(
      transactionId: recorded,
      accountId: card.id,
      messageKey: key,
      source: movement.source,
    );
    return CaptureResult.recorded;
  }

  /// A transfer between [account] and [other], in different currencies. The
  /// message gives one side's amount; the other is worked out from the latest
  /// published rate, until its own message gives the real amount. Null if
  /// there's no rate to work it out with.
  CaptureResult? _recordAcrossCurrencies(
    MoneyMovement movement,
    TrackedAccount account,
    TrackedAccount other,
    String key, {
    required bool statedHere,
  }) {
    final known = statedHere ? account : other;
    final unknown = statedHere ? other : account;
    final cached = _ledger.rates.latest(known.currency, unknown.currency);
    if (cached == null) return null;
    final estimate = cached.rate
        .convert(Money(movement.amount, known.currency))
        .minor;
    if (estimate <= 0) return null;
    final from = movement.isOutgoing ? account : other;
    final to = movement.isOutgoing ? other : account;
    // A fee is in the sending account's currency, so only then is it part of
    // the transfer; otherwise it's recorded on its own.
    final feeInTransfer = from.id == known.id ? movement.fee : 0;
    final recorded = _ledger.recordTransferFromMessage(
      fromAccountId: from.id,
      toAccountId: to.id,
      amountMinor: from.id == known.id ? movement.amount : estimate,
      receivedMinor: to.id == known.id ? movement.amount : estimate,
      estimatedAccountId: unknown.id,
      feeMinor: feeInTransfer,
      idempotencyKey: key,
      occurredAt: movement.occurredAt,
      description: movement.description,
      needsReview: true,
    );
    _ledger.claimMovement(
      transactionId: recorded,
      accountId: known.id,
      messageKey: key,
      source: movement.source,
    );
    if (movement.fee > 0 && feeInTransfer == 0) {
      _ledger.recordFeeFromMessage(
        accountId: known.id,
        feeMinor: movement.fee,
        idempotencyKey: '$key:fee',
        occurredAt: movement.occurredAt,
      );
    }
    return CaptureResult.recorded;
  }

  /// The tracked account [movement] is about, if there's exactly one.
  TrackedAccount? accountFor(MoneyMovement movement) =>
      _oriented(_ledger.accounts(), movement)?.$1;

  /// [movement] as the tracked account it's about saw it, so money in reads
  /// as money in.
  MoneyMovement? asTracked(MoneyMovement? movement) => movement == null
      ? null
      : _oriented(_ledger.accounts(), movement)?.$2 ?? movement;

  /// The tracked account [movement] is about, and the movement as that
  /// account saw it. The bank only knows a phone number being debited is money
  /// coming in; an account at another bank being debited is too, when the
  /// credited one is the person's account at this bank.
  (TrackedAccount, MoneyMovement)? _oriented(
    List<TrackedAccount> accounts,
    MoneyMovement movement,
  ) {
    final account = _ownAccount(accounts, movement);
    if (account != null) return (account, movement);
    if (movement.source != 'bank transfer' || !movement.isOutgoing) return null;
    final reached = movement.reachedHere;
    final here = _ownAccount(accounts, reached);
    return here == null ? null : (here, reached);
  }

  /// The category, if the person still has it.
  /// Electricity or Water when the bill says which and that category is
  /// still there, else Other utilities.
  String? _utilityCategory(MoneyMovement movement) {
    final id = utilityCategoryId(
      '${movement.description ?? ''} ${movement.counterpartyName ?? ''}',
    );
    return _category(id) ?? _category(utilitiesCategoryId);
  }

  String? _taxesCategory() => _ledger
      .categories(LedgerAccountKind.expense)
      .where((category) => isTaxesCategory(category.id, category.name))
      .firstOrNull
      ?.id;

  String? _category(String id) => _ledger
      .categories(LedgerAccountKind.expense)
      .where((category) => category.id == id)
      .firstOrNull
      ?.id;

  TrackedAccount? _ownAccount(
    List<TrackedAccount> accounts,
    MoneyMovement movement,
  ) => movement.source == imBankSource
      ? _single(
          accounts.where(
            (a) =>
                a.institution == imBankInstitution &&
                _hasAccountNumber.contains(a.type) &&
                _fitsMask(a, movement.ownNumber),
          ),
        )
      : movement.isFromBank
      ? _byNumber(accounts, movement.ownNumber, _bank)
      : movement.source == airtelSource
      // tunga can't pay from Airtel Money yet, so its wallet has no funding
      // provider: it's known by its institution.
      ? _single(
          accounts.where(
            (a) =>
                a.type == TrackedAccountType.mobileWallet &&
                a.institution == _airtelProvider,
          ),
        )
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
    if (number == null || movement.isMerchant) return null;
    if (movement.isBill && _isPhoneNumber(number)) return null;
    // The bank's texts don't say where the other side is: eKash reaches any
    // bank or wallet, so it's whichever account of the person's ends that way.
    final account = movement.isFromBank
        ? _byNumber(
                accounts,
                number,
                _isPhoneNumber(number) ? _walletProvider : _bank,
              ) ??
              _single(
                accounts.where(
                  (a) =>
                      (_isPhoneNumber(number)
                          ? a.type == TrackedAccountType.mobileWallet
                          : _hasAccountNumber.contains(a.type)) &&
                      _endsWithSaved(number, a),
                ),
              )
        : _byNumber(accounts, number, movement.counterpartyBank);
    return account?.id == own.id ? null : account;
  }

  /// The one account at [institution] whose saved number is how [number] ends.
  TrackedAccount? _byNumber(
    List<TrackedAccount> accounts,
    String? number,
    String? institution,
  ) {
    if (number == null || institution == null) return null;
    return _single(
      accounts.where(
        (account) =>
            account.institution != null &&
            _plain(account.institution!) == _plain(institution) &&
            (number.contains(RegExp(r'\D'))
                ? _showsSaved(number, account)
                : _endsWithSaved(number, account)),
      ),
    );
  }

  /// Whether the digits saved for [account] fit [masked], such as
  /// `1234*****01`, which shows only its last few. With none saved, any does.
  bool _fitsMask(TrackedAccount account, String? masked) {
    final saved = (account.maskedIdentifier ?? '').replaceAll(
      RegExp(r'\D'),
      '',
    );
    final shown = RegExp(r'(\d+)$').firstMatch(masked ?? '')?.group(1) ?? '';
    return saved.isEmpty ||
        shown.isEmpty ||
        saved.endsWith(shown) ||
        shown.endsWith(saved);
  }

  /// Whether [masked], such as `XXXXXXXX001`, shows enough of its last digits
  /// to be [account], going by the digits saved for it.
  bool _showsSaved(String masked, TrackedAccount account) {
    final saved = (account.maskedIdentifier ?? '').replaceAll(
      RegExp(r'\D'),
      '',
    );
    final shown = RegExp(r'(\d+)$').firstMatch(masked)?.group(1) ?? '';
    return shown.length >= _shownDigits &&
        saved.length >= _shownDigits &&
        (saved.endsWith(shown) || shown.endsWith(saved));
  }

  /// The fewest last digits a masked number must show to be matched.
  static const int _shownDigits = 3;

  /// Whether [number] ends with the digits saved for [account].
  bool _endsWithSaved(String number, TrackedAccount account) {
    final saved = (account.maskedIdentifier ?? '').replaceAll(
      RegExp(r'\D'),
      '',
    );
    return saved.length >= _minimumDigits && number.endsWith(saved);
  }

  /// Accounts a bank transfer can reach by account number. A card's last four
  /// digits could match any account number, so cards aren't among them.
  static const Set<TrackedAccountType> _hasAccountNumber = {
    TrackedAccountType.bank,
    TrackedAccountType.savings,
    TrackedAccountType.investment,
    TrackedAccountType.other,
  };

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
