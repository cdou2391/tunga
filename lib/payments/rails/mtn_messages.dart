import '../payment_rail.dart';

/// MTN's message after money is sent to a MoMo number, such as:
///
/// `*165*S*500 RWF transferred to Test PERSON (250788123456) at
/// 2026-11-05 18:47:49 .Fee: 20RWF.Balance: 42230RWF.Dial ...`
final RegExp _sentToMomo = RegExp(
  r'^\s*\*165\*S\*\s*([\d,]+)\s*RWF transferred to .+? \((2507\d{8})\) at '
  r'(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\s*\.\s*'
  r'Fee:\s*([\d,]+)\s*RWF',
);

/// MTN's message after money is sent to a bank account, such as:
///
/// `TransactionId: 123 Your payment of 10000 RWF to TEST PERSON at BANK OF
/// KIGALI with token and ET Id:  SUCCESSFUL at
/// 2026-11-06T14:52:31.066+02:00.Fee:20 RWF. Balance 32210 RWF.`
final RegExp _sentToBank = RegExp(
  r'^\s*TransactionId:\s*(\d+)\s+Your payment of\s+([\d,]+)\s*RWF to (.+?) '
  r'at (.+?) with token.*?\bSUCCESSFUL at '
  r'(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(?:\.\d+)?[+-]\d{2}:\d{2})\s*\.\s*'
  r'Fee:\s*([\d,]+)\s*RWF',
);

/// MTN's message after paying a merchant, such as:
///
/// `TxId:123*S*Your payment of 4,800 RWF to TEST SHOP Limited 1234567 was
/// completed at 2026-11-06 16:37:47.  Balance: 27,390 RWF. Fee 0 RWF.*EN#.`
final RegExp _paidMerchant = RegExp(
  r'^\s*TxId:\s*(\d+)\*S\*\s*Your payment of\s+([\d,]+)\s*RWF to (.+?) (\d+) '
  r'was completed at (\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\s*\.\s*'
  r'Balance:\s*[\d,]+\s*RWF\s*\.\s*Fee\s*([\d,]+)\s*RWF',
);

/// MTN's message after buying airtime, such as:
///
/// `*162*TxId:123*S*Your payment of 1000 RWF to Airtime with token  and ET Id:
/// 123 was completed at 2026-11-06 21:38:52. Fee 0 RWF. Balance: 550 RWF . ...`
final RegExp _boughtAirtime = RegExp(
  r'^\s*\*162\*TxId:\s*(\d+)\*S\*\s*Your payment of\s+([\d,]+)\s*RWF to Airtime\b'
  r'.*?was completed at (\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\s*\.\s*'
  r'Fee\s*([\d,]+)\s*RWF',
);

/// MTN's message after accepting a company's request to pay, such as:
///
/// `*164*S*Y'ello, A transaction of 10700 RWF by TEST COMPANY was completed at
/// 2026-11-06 20:02:17. Balance:2570 RWF. Fee  0 RWF. FT Id: 31750000000. ...`
///
/// Ranga didn't start these, so no waiting payment can be one of them.
final RegExp _requestAccepted = RegExp(
  r'^\s*\*164\*S\*.*?A transaction of\s+([\d,]+)\s*RWF by (.+?) '
  r'was completed at (\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\s*\.\s*'
  r'Balance:\s*[\d,]+\s*RWF\s*\.\s*Fee\s*([\d,]+)\s*RWF\s*\.\s*'
  r'FT Id:\s*(\d+)',
);

/// The bank's message about money moving by eKash, such as:
///
/// `TRANSFER - EKASH Sender Test PERSON Beneficiary: TEST PERSON Credited
/// account: 000123456789012 Debited account: 250788123456 Amount: 10000.00
/// Event #: FT000000000Status: COMPLETED Date: 2026-11-06T14:52:31+02:00`
///
/// `TRANSFER - EKASH Beneficiary: TEST PERSON Credited account: 0788123456
/// Debited account: 100000000000 Amount:RWF 10000.00 Transaction Charge:RWF 20
/// Event #:FT000000000 Status: COMPLETED Date: 2026-11-06 15:19:25.764 ...`
final RegExp _bankTransfer = RegExp(
  r'^\s*TRANSFER\s*-\s*EKASH\b.*?Beneficiary:\s*(.+?)\s+'
  r'Credited account:\s*(\d+)\s+Debited account:\s*(\d+)\s+'
  r'Amount:\s*(?:RWF\s*)?([\d,]+)(?:\.0+)?\s+'
  r'(?:Transaction Charge:\s*RWF\s*([\d,]+)\s+)?'
  r'Event #:\s*(\S+?)\s*Status:\s*COMPLETED\s+Date:\s*'
  r'(\d{4}-\d{2}-\d{2})[T ](\d{2}:\d{2}:\d{2}(?:\.\d+)?)([+-]\d{2}:\d{2})?',
);

/// The bank's alert about money leaving or reaching an account, such as:
///
/// `Dear TEST PERSON, your account ********1234 has been debited RWF10,000.
/// Ref: FT00000TEST on 11-11-2026 15:08:11. Txn Description: Loan Repayment.
/// Txn Charge: RWF0. Notification Charge: RWF0. Available Balance: RWF5,000.`
final RegExp _bankAlert = RegExp(
  r'^\s*Dear\b.*?,\s*your account\s+[*\d]*?(\d+)\s+has been\s+(debited|credited)\s+'
  r'RWF\s*([\d,]+)(?:\.\d+)?\s*\.\s*Ref:\s*(\S+?)\s+on\s+'
  r'(\d{2})-(\d{2})-(\d{4})\s+(\d{2}:\d{2}:\d{2})\s*\.',
  caseSensitive: false,
);
final RegExp _bankAlertDescription = RegExp(
  r'Txn Description:\s*(.+?)\s*\.\s*(?:Txn Charge|Notification Charge|Available Balance|$)',
  caseSensitive: false,
);
final RegExp _bankAlertCharge = RegExp(
  r'(?:Txn|Notification) Charge:\s*RWF\s*([\d,]+)',
  caseSensitive: false,
);

/// M-Money's message about money received, such as:
///
/// `You have received 10000 RWF from TEST PERSON (*********915) at
/// 2026-11-06 15:19:27. Message from sender: Sender:TEST PERSON,
/// AcctId:100000000000,FSPId:040,FSP:Bank of Kigali. Balance:42210 RWF.
/// FT Id: 31750000000.`
final RegExp _received = RegExp(
  r'^\s*You have received\s+([\d,]+)\s*RWF from (.+?) \([^)]*\) at '
  r'(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})',
);
final RegExp _receivedReference = RegExp(r'FT Id:\s*(\d+)');
final RegExp _receivedFromAccount = RegExp(r'AcctId:(\d+)');
final RegExp _receivedFromBank = RegExp(r'FSP:([^.,]+)');

/// An SMS notification can contain several complete provider messages. Split
/// at message starts before parsing, so each incoming transfer uses its own
/// FT ID rather than the first one in the notification.
Iterable<String> providerMessageParts(String notification) => notification
    .split(
      RegExp(
        r'(?=^\s*(?:You\s+have\s+received\b|\*16[245]\*|TransactionId:|TxId:|TRANSFER\s*-\s*EKASH\b|Dear\b))',
        multiLine: true,
      ),
    )
    .map((part) => part.replaceAll(RegExp(r'\s+'), ' ').trim())
    .where((part) => part.isNotEmpty);

/// Money that a message says moved, as it affected the account the message is
/// about.
class MoneyMovement {
  const MoneyMovement({
    required this.isOutgoing,
    required this.isFromBank,
    required this.amount,
    required this.occurredAt,
    required this.reference,
    this.fee = 0,
    this.ownNumber,
    this.counterpartyName,
    this.counterpartyNumber,
    this.counterpartyBank,
    this.isAirtime = false,
    this.description,
  });

  /// What the provider says it was for, when it says.
  final String? description;

  /// Whether the money left the account the message is about.
  final bool isOutgoing;

  /// Whether a bank wrote it, about a bank account. Otherwise MTN wrote it,
  /// about the wallet.
  final bool isFromBank;
  final int amount;
  final int fee;
  final DateTime occurredAt;

  /// The provider's own reference, unique to this message.
  final String reference;

  /// The number of the account the message is about, when it says.
  final String? ownNumber;
  final String? counterpartyName;
  final String? counterpartyNumber;
  final String? counterpartyBank;

  /// Whether it's about buying airtime.
  final bool isAirtime;
}

/// The movement a message describes, or null if it doesn't describe one Ranga
/// can read.
MoneyMovement? readMoneyMovement(String message) =>
    _movementFromReceived(message) ??
    _movementFromBank(message) ??
    _movementFromBankAlert(message) ??
    _movementFromRequest(message) ??
    _movementFromMtn(message);

MoneyMovement? _movementFromRequest(String message) {
  final match = _requestAccepted.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(1)!);
  final fee = _wholeFrancs(match.group(5)!);
  final occurredAt = DateTime.tryParse(
    '${match.group(3)}T${match.group(4)}+02:00',
  );
  if (amount == null || fee == null || occurredAt == null) return null;
  return MoneyMovement(
    isOutgoing: true,
    isFromBank: false,
    amount: amount,
    fee: fee,
    occurredAt: occurredAt,
    reference: match.group(6)!,
    counterpartyName: match.group(2),
  );
}

MoneyMovement? _movementFromReceived(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _received.firstMatch(message);
  final amount = match == null ? null : _wholeFrancs(match.group(1)!);
  final reference = _receivedReference.firstMatch(message)?.group(1);
  if (match == null || amount == null || reference == null) return null;
  final occurredAt = DateTime.tryParse(
    '${match.group(3)}T${match.group(4)}+02:00',
  );
  if (occurredAt == null) return null;
  return MoneyMovement(
    isOutgoing: false,
    isFromBank: false,
    amount: amount,
    occurredAt: occurredAt,
    reference: reference,
    counterpartyName: match.group(2),
    counterpartyNumber: _receivedFromAccount.firstMatch(message)?.group(1),
    counterpartyBank: _receivedFromBank.firstMatch(message)?.group(1)?.trim(),
  );
}

MoneyMovement? _movementFromBank(String message) {
  final match = _bankTransfer.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(4)!);
  final fee = match.group(5) == null ? 0 : _wholeFrancs(match.group(5)!);
  final occurredAt = _bankTime(match);
  if (amount == null || fee == null || occurredAt == null) return null;
  final credited = match.group(2)!;
  final debited = match.group(3)!;
  // A phone number being debited means the money came in from a wallet.
  final isOutgoing = !_isPhoneNumber(debited);
  return MoneyMovement(
    isOutgoing: isOutgoing,
    isFromBank: true,
    amount: amount,
    fee: fee,
    occurredAt: occurredAt,
    reference: match.group(6)!,
    ownNumber: isOutgoing ? debited : credited,
    counterpartyName: match.group(1),
    counterpartyNumber: isOutgoing ? credited : debited,
  );
}

MoneyMovement? _movementFromBankAlert(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _bankAlert.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(3)!);
  // The bank writes day, month, year, in Rwandan time.
  final occurredAt = DateTime.tryParse(
    '${match.group(7)}-${match.group(6)}-${match.group(5)}T'
    '${match.group(8)}+02:00',
  );
  if (amount == null || occurredAt == null) return null;
  var fee = 0;
  for (final charge in _bankAlertCharge.allMatches(message)) {
    fee += _wholeFrancs(charge.group(1)!) ?? 0;
  }
  final description = _bankAlertDescription
      .firstMatch(message)
      ?.group(1)
      ?.trim();
  return MoneyMovement(
    isOutgoing: match.group(2)!.toLowerCase() == 'debited',
    isFromBank: true,
    amount: amount,
    fee: fee,
    occurredAt: occurredAt,
    // The same reference as the bank's eKash message, so the two are one.
    reference: match.group(4)!,
    ownNumber: match.group(1),
    description: description == null || description.isEmpty
        ? null
        : description,
  );
}

MoneyMovement? _movementFromMtn(String message) {
  final facts =
      _readSentToMomo(message) ??
      _readSentToBank(message) ??
      _readPaidMerchant(message) ??
      _readBoughtAirtime(message);
  if (facts == null) return null;
  return MoneyMovement(
    isOutgoing: true,
    isFromBank: false,
    amount: facts.amountMinor,
    fee: facts.feeMinor ?? 0,
    occurredAt: facts.occurredAt,
    reference: facts.providerReference!,
    counterpartyName: _sentToMomoName(message) ?? facts.recipientName,
    counterpartyNumber: facts.destinationIdentifier,
    isAirtime: facts.isAirtime,
  );
}

String? _sentToMomoName(String message) =>
    RegExp(r'transferred to (.+?) \(').firstMatch(message)?.group(1);

bool _isPhoneNumber(String digits) =>
    RegExp(r'^(?:250|0)?7\d{8}$').hasMatch(digits);

DateTime? _bankTime(RegExpMatch match) => DateTime.tryParse(
  '${match.group(7)}T${match.group(8)}${match.group(9) ?? '+02:00'}',
);

RailMessage? _readReachedOwnBank(String message) {
  final match = _bankTransfer.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(4)!);
  final occurredAt = _bankTime(match);
  if (amount == null || occurredAt == null) return null;
  return RailMessage(
    state: ProviderState.completed,
    amountMinor: amount,
    destinationIdentifier: match.group(2),
    occurredAt: occurredAt,
    providerReference: 'bank-${match.group(6)}',
  );
}

/// The facts in one of these messages, or null if it isn't one Ranga can read.
RailMessage? readMtnMessage(String message) =>
    _readSentToMomo(message) ??
    _readSentToBank(message) ??
    _readPaidMerchant(message) ??
    _readBoughtAirtime(message) ??
    _readReachedOwnBank(message);

RailMessage? _readBoughtAirtime(String message) {
  final match = _boughtAirtime.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(2)!);
  final fee = _wholeFrancs(match.group(5)!);
  final occurredAt = DateTime.tryParse(
    '${match.group(3)}T${match.group(4)}+02:00',
  );
  if (amount == null || fee == null || occurredAt == null) return null;
  return RailMessage(
    state: ProviderState.completed,
    amountMinor: amount,
    isAirtime: true,
    recipientName: 'Airtime',
    occurredAt: occurredAt,
    feeMinor: fee,
    providerReference: 'mtn-${match.group(1)}',
  );
}

RailMessage? _readPaidMerchant(String message) {
  final match = _paidMerchant.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(2)!);
  final fee = _wholeFrancs(match.group(7)!);
  final occurredAt = DateTime.tryParse(
    '${match.group(5)}T${match.group(6)}+02:00',
  );
  if (amount == null || fee == null || occurredAt == null) return null;
  return RailMessage(
    state: ProviderState.completed,
    amountMinor: amount,
    recipientName: match.group(3),
    destinationIdentifier: match.group(4),
    occurredAt: occurredAt,
    feeMinor: fee,
    providerReference: 'mtn-${match.group(1)}',
  );
}

RailMessage? _readSentToBank(String message) {
  final match = _sentToBank.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(2)!);
  final fee = _wholeFrancs(match.group(6)!);
  final occurredAt = DateTime.tryParse(match.group(5)!);
  if (amount == null || fee == null || occurredAt == null) return null;
  return RailMessage(
    state: ProviderState.completed,
    amountMinor: amount,
    recipientName: match.group(3),
    destinationBank: match.group(4),
    occurredAt: occurredAt,
    feeMinor: fee,
    providerReference: 'mtn-${match.group(1)}',
  );
}

RailMessage? _readSentToMomo(String message) {
  final match = _sentToMomo.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(1)!);
  final fee = _wholeFrancs(match.group(5)!);
  // MTN writes Rwandan time, whatever time zone the phone is set to.
  final occurredAt = DateTime.tryParse(
    '${match.group(3)}T${match.group(4)}+02:00',
  );
  if (amount == null || fee == null || occurredAt == null) return null;
  final destination = match.group(2)!;
  return RailMessage(
    state: ProviderState.completed,
    amountMinor: amount,
    destinationIdentifier: destination,
    occurredAt: occurredAt,
    feeMinor: fee,
    // MTN's message has no reference of its own, but only one payment can have
    // the same amount, destination, and second. So rereading a message that's
    // still showing can't count it twice.
    providerReference:
        'mtn-${match.group(3)}-${match.group(4)}-$destination-$amount',
  );
}

int? _wholeFrancs(String digits) => int.tryParse(digits.replaceAll(',', ''));
