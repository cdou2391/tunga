import '../../ledger/currency.dart';
import '../payment_rail.dart';
import 'airtel_messages.dart';
import 'im_bank_messages.dart';

/// MTN's message after money is sent to a MoMo number, such as:
///
/// `*165*S*500 RWF transferred to Test PERSON (250788123456) at
/// 2026-11-05 18:47:49 .Fee: 20RWF.Balance: 42230RWF.Dial ...`
final RegExp _sentToMomo = RegExp(
  r'^\s*\*165\*S\*\s*([\d,]+)\s*RWF transferred to .+? \((2507\d{8})\) at '
  r'(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\s*\.\s*'
  r'Fee:\s*([\d,]+)\s*RWF',
);

/// MTN's message after money is sent to a bank account, or to a person, such
/// as:
///
/// `TransactionId: 123 Your payment of 10000 RWF to TEST PERSON at BANK OF
/// KIGALI with token and ET Id:  SUCCESSFUL at
/// 2026-11-06T14:52:31.066+02:00.Fee:20 RWF. Balance 32210 RWF.`
///
/// To a person, there's no `at` and bank. One that didn't go says `FAILED`
/// instead, and lists fees that weren't taken. For a while in December 2026, eKash
/// added a second fee after the first: `Fee: 20 RWF, Additional Fee: 20 RWF
/// for SMS and USSD.` It's counted whenever a text lists one.
final RegExp _sentToBank = RegExp(
  r'^\s*TransactionId:\s*(\d+)\s+Your payment of\s+([\d,]+)\s*RWF to (.+?) '
  r'(?:at (.+?) )?with token.*?\b(SUCCESSFUL|FAILED) at '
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

/// MTN's message after paying a bill through MoMo's menu, such as:
///
/// `*162*TxId:123*S*Your payment of 29988 RWF to WASAC with token  and ET Id:
/// 123 was completed at 2026-09-06 17:53:55. Fee 300 RWF. Balance: 1709 RWF .`
///
/// Airtime is paid the same way; it's read first, as airtime.
final RegExp _paidBill = RegExp(
  r'^\s*\*162\*TxId:\s*(\d+)\*S\*\s*Your payment of\s+([\d,]+)\s*RWF to (.+?) '
  r'with token.*?was completed at (\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\s*\.\s*'
  r'Fee\s*([\d,]+)\s*RWF',
);

/// Rwanda Revenue, as MTN's text and banks name it.
final RegExp _rra = RegExp(r'\b(?:Rwanda Revenue|RRA)\b', caseSensitive: false);

/// Water and electricity, whoever bills for them.
final RegExp _utility = RegExp(
  r'\b(?:WASAC|EUCL|REG|Cash ?Power|electricity|water)\b',
  caseSensitive: false,
);

/// MTN's message after accepting a company's request to pay, such as:
///
/// `*164*S*Y'ello, A transaction of 10700 RWF by TEST COMPANY was completed at
/// 2026-11-06 20:02:17. Balance:2570 RWF. Fee  0 RWF. FT Id: 31750000000. ...`
///
/// tunga didn't start these, so no waiting payment can be one of them.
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

/// The bank's message about money it sent from an account by mobile banking,
/// to another account or bank, a MoMo wallet, a card, a bill, or a business
/// through BK Pay, such as:
///
/// `TRANSFER - MTN mobile money Credited account: 250788123456  Debited
/// account: 100000001234  Amount: RWF 30,000 Transaction Charge: RWF 200
/// Event #: FTCM00000TEST  Status: COMPLETED Date: 6/11/26, 4:26 PM ...`
///
/// `BK Pay Beneficiary: TEST SHOP Credited account: 11000000 Debited account:
/// 100000001234 Amount:RWF 3200 Transaction Charge:RWF 0 Event #:FTCM00000TEST
/// Status: COMPLETED Available Balance: RWF 400,616 Date: Thu Sep 03 14:00:36
/// CAT 2026 ...`
///
/// The amount can be in dollars, written either way round: `USD 300` or
/// `15.0USD`. A charge can be missing, or written as `RWF null`.
final RegExp _bankSent = RegExp(
  r'^\s*(TRANSFER(?!\s*-\s*EKASH)(?:\s*-\s*.+?)?|Bill payment\s*-\s*.+?|'
  r'BK Pay Beneficiary:\s*.+?)\s+'
  r'Credited (?:account|A/C):\s*(\S+)\s+Debited (?:account|A/C):\s*(\d+)\s+'
  r'Amount:\s*(?:(RWF|USD)\s*([\d,]+(?:\.\d+)?)|([\d,]+(?:\.\d+)?)\s*(RWF|USD))\s+'
  r'Transaction Charge:\s*(?:(?:RWF|USD)\s*)?([\d,]+(?:\.\d+)?|null)?\s*'
  r'Event #:\s*(\S+?)\s+Status:\s*COMPLETED\s+'
  r'(?:Available Balance:.*?\s+)?'
  r'Date:\s*(?:(\d{1,2})/(\d{1,2})/(\d{2}),\s*(\d{1,2}):(\d{2})\s*(AM|PM)|'
  r'[A-Za-z]{3}\s+([A-Za-z]{3})\s+(\d{1,2})\s+(\d{2}:\d{2}:\d{2})\s+CAT\s+(\d{4}))',
  caseSensitive: false,
);

/// The bank's alert notification about an account, such as:
///
/// `Bank of Kigali Alert Notification - Account Debited A/c No.: ********1234
/// Txn Des: Test Transfer Txn Amt: RWF20,000.00DR Txn Date: 24 MAY 2026 Tx
/// Ref:FTCM00000TEST A/c Balance: RWF8,038.00 ...`
///
/// It gives the day but not the time.
final RegExp _bankNotification = RegExp(
  r'^\s*(?:Bank of Kigali\s+)?Alert Notification\s*-\s*Account (Debited|Credited)\s+'
  r'A/c No\.?:\s*[*\d]*?(\d+)\s+Txn Des:\s*(.*?)\s*Txn Amt:\s*(RWF|USD)\s*'
  r'([\d,]+(?:\.\d+)?)\s*(?:DR|CR)?\s+Txn Date:\s*(\d{1,2})\s+([A-Za-z]{3})\s+(\d{4})\s+'
  r'(?:Txn?|Tx) Ref:\s*(\S+)',
  caseSensitive: false,
);

const List<String> _months = [
  'jan',
  'feb',
  'mar',
  'apr',
  'may',
  'jun',
  'jul',
  'aug',
  'sep',
  'oct',
  'nov',
  'dec',
];

/// The bank's alert about money leaving or reaching an account, such as:
///
/// `Dear TEST PERSON, your account ********1234 has been debited RWF10,000.
/// Ref: FT00000TEST on 10-11-2026 09:30:00. Txn Description: Test Payment.
/// Txn Charge: RWF0. Notification Charge: RWF0. Available Balance: RWF5,000.`
///
/// A dollar account's alerts are the same, in `USD300.00`.
final RegExp _bankAlert = RegExp(
  r'^\s*Dear\b.*?,\s*your account\s+[*\d]*?(\d+)\s+has been\s+(debited|credited)\s+'
  r'(RWF|USD)\s*([\d,]+(?:\.\d+)?)\s*\.\s*Ref:\s*(\S+?)\s+on\s+'
  r'(\d{2})-(\d{2})-(\d{4})\s+(\d{2}:\d{2}:\d{2})\s*\.',
  caseSensitive: false,
);
final RegExp _bankAlertDescription = RegExp(
  r'Txn Description:\s*(.+?)\s*\.\s*(?:Txn Charge|Notification Charge|Available Balance|$)',
  caseSensitive: false,
);
final RegExp _bankAlertCharge = RegExp(
  r'(?:Txn|Notification) Charge:\s*(?:RWF|USD)\s*([\d,]+(?:\.\d+)?)',
  caseSensitive: false,
);

/// M-Money's message about money received, such as:
///
/// `You have received 10000 RWF from TEST PERSON (*********915) at
/// 2026-11-06 15:19:27. Message from sender: Sender:TEST PERSON,
/// AcctId:100000000000,FSPId:040,FSP:Bank of Kigali. Balance:42210 RWF.
/// FT Id: 31750000000.`
final RegExp _received = RegExp(
  r'^\s*You have received\s+([\d,]+)\s*RWF from (.+?)(?: \([^)]*\))? '
  r'(?:on your mobile money account )?at '
  r'(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})',
);
final RegExp _receivedReference = RegExp(
  r'(?:FT Id|Financial Transaction Id):\s*(\d+)',
  caseSensitive: false,
);

/// M-Money's messages about a loan repayment, such as:
///
/// `7250 RWF has been used to pay your loan at 2026-11-01 20:50:51. Your new
/// balance: 32750 RWF. Financial Transaction Id: 31600000000.`
///
/// `Your repayment of 53500 RWF for loan id 123 to Test Loan has been
/// successfully completed 2026-09-25 12:32:13. ... Financial transaction id:
/// 31600000000. ...`
final RegExp _loanRepaid = RegExp(
  r'^\s*([\d,]+)\s*RWF has been used to pay your loan at '
  r'(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\b.*?Financial Transaction Id:\s*(\d+)',
  caseSensitive: false,
);
final RegExp _loanRepaidNamed = RegExp(
  r'^\s*(?:Your repayment|Repayment) of\s+([\d,]+)\s*RWF\s+'
  r'(?:for loan id \S+ to (.+?)|initiated by (.+?) for loan id \S+) '
  r'has been successfully completed (\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\b'
  r'.*?Financial transaction id:\s*(\d+)',
  caseSensitive: false,
);

/// M-Money's message after cash is taken out at an agent, such as:
///
/// `You have via agent: TEST AGENT (*********463), withdrawn 60000 RWF at
/// 2026-05-16 11:54:10 Balance: 78894 RWF. Fee: 1100 RWF. FT Id: 27900000000.`
final RegExp _agentWithdrawal = RegExp(
  r'^\s*You have via agent:\s*(.+?)\s*\([^)]*\),\s*withdrawn\s+([\d,]+)\s*RWF at '
  r'(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2})\b.*?Fee:\s*([\d,]+)\s*RWF.*?FT Id:\s*(\d+)',
);
// Some banks hide all but the last digits: `AcctId:XXXXXXXX001`.
final RegExp _receivedFromAccount = RegExp(r'AcctId:([X*]*\d+)');
final RegExp _receivedFromBank = RegExp(r'FSP:([^.,]+)');

/// An SMS notification can contain several complete provider messages. Split
/// at message starts before parsing, so each incoming transfer uses its own
/// FT ID rather than the first one in the notification.
Iterable<String> providerMessageParts(String notification) => notification
    .split(
      RegExp(
        r'(?=^\s*(?:You\s+have\s+(?:received|via agent)\b|\*16[245]\*|TransactionId:|TxId:|\d*TID\s|'
        r'TRANSFER\b|Bill payment\s*-|BK Pay Beneficiary:|'
        r'(?:Bank of Kigali\s+)?Alert Notification\b|Dear\b|'
        r'[\d,]+\s*RWF has been used to pay your loan\b|(?:Your repayment|Repayment) of\b))',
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
    this.isUtility = false,
    this.isCashWithdrawal = false,
    this.isDayOnly = false,
    this.isBill = false,
    this.source = 'mtn',
    this.currency = 'RWF',
    this.description,
    this.balanceMinor,
    this.balanceCurrency,
    this.isLoanRepayment = false,
    this.linkedReference,
    this.isMerchant = false,
    this.isTax = false,
  });

  /// Whether it paid Rwanda Revenue.
  final bool isTax;

  /// Whether it paid a merchant, whose code is [counterpartyNumber]. The code
  /// is never one of the person's own accounts.
  final bool isMerchant;

  /// The reference the other side's text gives the same money, when this
  /// text quotes it, as I&M's do for eKash: `Ref:EKASH 30000000001`.
  final String? linkedReference;

  /// Whether it repaid a loan, such as MoMo's.
  final bool isLoanRepayment;

  /// The account's balance after it, when the message says, in minor units of
  /// [balanceCurrency].
  final int? balanceMinor;
  final String? balanceCurrency;

  MoneyMovement _withBalance(int minor, String currency) => MoneyMovement(
    isOutgoing: isOutgoing,
    isFromBank: isFromBank,
    amount: amount,
    occurredAt: occurredAt,
    reference: reference,
    fee: fee,
    ownNumber: ownNumber,
    counterpartyName: counterpartyName,
    counterpartyNumber: counterpartyNumber,
    counterpartyBank: counterpartyBank,
    isAirtime: isAirtime,
    isUtility: isUtility,
    isCashWithdrawal: isCashWithdrawal,
    isDayOnly: isDayOnly,
    isBill: isBill,
    source: source,
    currency: this.currency,
    description: description,
    balanceMinor: minor,
    balanceCurrency: currency,
    isLoanRepayment: isLoanRepayment,
    linkedReference: linkedReference,
    isMerchant: isMerchant,
    isTax: isTax,
  );

  /// The same transfer seen from the account it reached: money in, with no
  /// charge, since the charge was the sender's.
  MoneyMovement get reachedHere => MoneyMovement(
    isOutgoing: false,
    isFromBank: isFromBank,
    amount: amount,
    occurredAt: occurredAt,
    reference: reference,
    ownNumber: counterpartyNumber,
    counterpartyName: counterpartyName,
    counterpartyNumber: ownNumber,
    source: source,
    currency: currency,
    description: description,
    balanceMinor: balanceMinor,
    balanceCurrency: balanceCurrency,
    linkedReference: linkedReference,
  );

  /// The kind of message it came from: one movement can be texted by two
  /// kinds, but not twice by the same kind.
  final String source;

  /// A bill the bank paid. Paid to a phone number, it went to the provider,
  /// such as for airtime, not into a wallet.
  final bool isBill;

  /// The message gives the day but not the time.
  final bool isDayOnly;

  /// Cash taken out, which goes to the person's cash if tunga tracks it.
  final bool isCashWithdrawal;

  /// The account's currency, as the message gives it.
  final String currency;

  /// Whether it paid for water or electricity.
  final bool isUtility;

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

/// The movement a message describes, or null if it doesn't describe one tunga
/// can read.
MoneyMovement? readMoneyMovement(String message) {
  final airtel = readAirtelMovement(message);
  if (airtel != null) return airtel;
  final imBank = readImBankMovement(message);
  if (imBank != null) return imBank;
  final card = _movementFromCard(message);
  if (card != null) return card;
  final movement = _readMovement(message);
  if (movement == null) return null;
  final balance = _balance.firstMatch(message.replaceAll(RegExp(r'\s+'), ' '));
  if (balance == null) return movement;
  final currency = (balance.group(1) ?? balance.group(4)!).toUpperCase();
  final minor = _minor(balance.group(2) ?? balance.group(3)!, currency);
  return minor == null ? movement : movement._withBalance(minor, currency);
}

/// The balance a message gives after the money moved, such as `Balance:
/// 42230RWF`, `Your new balance:778024 RWF`, `Available Balance: RWF5,000` or
/// `A/c Balance: RWF8,038.00`.
final RegExp _balance = RegExp(
  r'(?:new balance|A/c Balance|Available Balance|Balance)\s*:?\s*'
  r'(?:(RWF|USD)\s*([\d,]+(?:\.\d+)?)\b|([\d,]+(?:\.\d+)?)\s*(RWF|USD)\b)',
  caseSensitive: false,
);

MoneyMovement? _readMovement(String message) =>
    _movementFromReceived(message) ??
    _movementFromBank(message) ??
    _movementFromBankAlert(message) ??
    _movementFromBankSent(message) ??
    _movementFromBankNotification(message) ??
    _movementFromRequest(message) ??
    _movementFromMtn(message) ??
    _movementFromBill(message) ??
    _movementFromLoanRepaid(message) ??
    _movementFromAgentWithdrawal(message);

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
    source: 'bank transfer',
    counterpartyName: match.group(1),
    counterpartyNumber: isOutgoing ? credited : debited,
  );
}

MoneyMovement? _movementFromBankAlert(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _bankAlert.firstMatch(message);
  if (match == null) return null;
  final currency = match.group(3)!.toUpperCase();
  final amount = _minor(match.group(4)!, currency);
  // The bank writes day, month, year, in Rwandan time.
  final occurredAt = DateTime.tryParse(
    '${match.group(8)}-${match.group(7)}-${match.group(6)}T'
    '${match.group(9)}+02:00',
  );
  if (amount == null || occurredAt == null) return null;
  var fee = 0;
  for (final charge in _bankAlertCharge.allMatches(message)) {
    fee += _minor(charge.group(1)!, currency) ?? 0;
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
    currency: currency,
    occurredAt: occurredAt,
    source: 'bank alert',
    // The same reference as the bank's eKash message, so the two are one.
    reference: match.group(5)!,
    ownNumber: match.group(1),
    description: description == null || description.isEmpty
        ? null
        : description,
  );
}

MoneyMovement? _movementFromBankSent(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _bankSent.firstMatch(message);
  if (match == null) return null;
  final currency = (match.group(4) ?? match.group(7)!).toUpperCase();
  final amount = _minor(match.group(5) ?? match.group(6)!, currency);
  final charge = match.group(8);
  final fee = charge == null || charge.toLowerCase() == 'null'
      ? 0
      : _minor(charge, currency);
  final DateTime? occurredAt;
  if (match.group(10) != null) {
    // Month/day/year, with a 12-hour clock, in Rwandan time.
    var hour = int.parse(match.group(13)!) % 12;
    if (match.group(15)!.toUpperCase() == 'PM') hour += 12;
    occurredAt = DateTime.tryParse(
      '20${match.group(12)}-${match.group(10)!.padLeft(2, '0')}-'
      '${match.group(11)!.padLeft(2, '0')}T${'$hour'.padLeft(2, '0')}:'
      '${match.group(14)}:00+02:00',
    );
  } else {
    // Such as "Thu Sep 03 14:00:36 CAT 2026": Central Africa Time.
    final month = _months.indexOf(match.group(16)!.toLowerCase()) + 1;
    occurredAt = month == 0
        ? null
        : DateTime.tryParse(
            '${match.group(19)}-${'$month'.padLeft(2, '0')}-'
            '${match.group(17)!.padLeft(2, '0')}T${match.group(18)}+02:00',
          );
  }
  if (amount == null || fee == null || occurredAt == null) return null;
  final kind = match.group(1)!.trim();
  final billPaid = RegExp(
    r'^Bill payment\s*-\s*(.+)$',
    caseSensitive: false,
  ).firstMatch(kind)?.group(1)?.trim();
  final business = RegExp(
    r'^BK Pay Beneficiary:\s*(.+)$',
    caseSensitive: false,
  ).firstMatch(kind)?.group(1)?.trim();
  return MoneyMovement(
    isOutgoing: true,
    isFromBank: true,
    amount: amount,
    fee: fee,
    currency: currency,
    occurredAt: occurredAt,
    reference: match.group(9)!,
    ownNumber: match.group(3),
    counterpartyNumber: match.group(2),
    counterpartyName: business,
    source: 'bank transfer',
    description: billPaid,
    isBill: billPaid != null,
    isUtility: billPaid != null && _utility.hasMatch(billPaid),
    isTax: billPaid != null && _rra.hasMatch(billPaid),
  );
}

MoneyMovement? _movementFromBankNotification(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _bankNotification.firstMatch(message);
  if (match == null) return null;
  final currency = match.group(4)!.toUpperCase();
  final amount = _minor(match.group(5)!, currency);
  final month = _months.indexOf(match.group(7)!.toLowerCase()) + 1;
  // Only the day is given, so it's placed at noon, Rwandan time.
  final occurredAt = month == 0
      ? null
      : DateTime.tryParse(
          '${match.group(8)}-${'$month'.padLeft(2, '0')}-'
          '${match.group(6)!.padLeft(2, '0')}T12:00:00+02:00',
        );
  if (amount == null || occurredAt == null) return null;
  final description = match.group(3)!.trim();
  return MoneyMovement(
    isOutgoing: match.group(1)!.toLowerCase() == 'debited',
    isFromBank: true,
    amount: amount,
    currency: currency,
    occurredAt: occurredAt,
    reference: match.group(9)!,
    ownNumber: match.group(2),
    description: description.isEmpty ? null : description,
    isDayOnly: true,
    source: 'bank notification',
  );
}

MoneyMovement? _movementFromLoanRepaid(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final used = _loanRepaid.firstMatch(message);
  final named = used == null ? _loanRepaidNamed.firstMatch(message) : null;
  final match = used ?? named;
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(1)!);
  final occurredAt = used != null
      ? DateTime.tryParse('${used.group(2)}T${used.group(3)}+02:00')
      : DateTime.tryParse('${named!.group(4)}T${named.group(5)}+02:00');
  final reference = used?.group(4) ?? named?.group(6);
  if (amount == null || occurredAt == null || reference == null) return null;
  return MoneyMovement(
    isOutgoing: true,
    isFromBank: false,
    amount: amount,
    occurredAt: occurredAt,
    // One repayment can bring two texts with the same reference.
    reference: reference,
    counterpartyName: named == null
        ? null
        : (named.group(2) ?? named.group(3))?.trim(),
    description: 'Loan repayment',
    isLoanRepayment: true,
  );
}

MoneyMovement? _movementFromAgentWithdrawal(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _agentWithdrawal.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(2)!);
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
    counterpartyName: match.group(1)!.trim(),
    description: 'Cash withdrawal',
    isCashWithdrawal: true,
  );
}

/// Whole units in minor units of [currency], such as `300.00` USD as 30000.
/// A fraction of zeros is fine for francs, which have no cents.
int? _minor(String amount, String currency) {
  final decimals = switch (currency) {
    'RWF' => 0,
    'USD' => 2,
    _ when supportedCurrencies.any((known) => known.code == currency) =>
      currencyFor(currency).decimals,
    _ => null,
  };
  final match = RegExp(r'^([\d,]+)(?:\.(\d+))?$').firstMatch(amount.trim());
  if (decimals == null || match == null) return null;
  final fraction = (match.group(2) ?? '').replaceFirst(RegExp(r'0+$'), '');
  if (fraction.length > decimals) return null;
  return int.tryParse(
    match.group(1)!.replaceAll(',', '') + fraction.padRight(decimals, '0'),
  );
}

MoneyMovement? _movementFromBill(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _paidBill.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(2)!);
  final fee = _wholeFrancs(match.group(6)!);
  final occurredAt = DateTime.tryParse(
    '${match.group(4)}T${match.group(5)}+02:00',
  );
  if (amount == null || fee == null || occurredAt == null) return null;
  final payee = match.group(3)!.trim();
  return MoneyMovement(
    isOutgoing: true,
    isFromBank: false,
    amount: amount,
    fee: fee,
    occurredAt: occurredAt,
    reference: 'mtn-${match.group(1)}',
    counterpartyName: payee,
    isUtility: _utility.hasMatch(payee),
    isTax: _rra.hasMatch(payee),
  );
}

MoneyMovement? _movementFromMtn(String message) {
  final facts =
      _readSentToMomo(message) ??
      _readSentToBank(message) ??
      _readPaidMerchant(message) ??
      _readBoughtAirtime(message);
  // No money moved for one that failed.
  if (facts == null || facts.state != ProviderState.completed) return null;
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

/// The facts in one of these messages, or null if it isn't one tunga can read.
RailMessage? readMtnMessage(String message) =>
    _readSentToMomo(message) ??
    _readSentToBank(message) ??
    _readPaidMerchant(message) ??
    _readBoughtAirtime(message) ??
    _readPaidTax(message) ??
    _readReachedOwnBank(message);

/// MTN's text after paying Rwanda Revenue by a Doc ID, which it doesn't give.
RailMessage? _readPaidTax(String message) {
  message = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _paidBill.firstMatch(message);
  if (match == null || !_rra.hasMatch(match.group(3)!)) return null;
  final amount = _wholeFrancs(match.group(2)!);
  final fee = _wholeFrancs(match.group(6)!);
  final occurredAt = DateTime.tryParse(
    '${match.group(4)}T${match.group(5)}+02:00',
  );
  if (amount == null || fee == null || occurredAt == null) return null;
  return RailMessage(
    state: ProviderState.completed,
    amountMinor: amount,
    isTax: true,
    recipientName: match.group(3)!.trim(),
    occurredAt: occurredAt,
    feeMinor: fee,
    providerReference: 'mtn-${match.group(1)}',
  );
}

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

/// The SMS and USSD fee eKash adds after its own fee.
final RegExp _additionalFee = RegExp(
  r'Additional Fee:\s*([\d,]+)\s*RWF',
  caseSensitive: false,
);

RailMessage? _readSentToBank(String message) {
  final match = _sentToBank.firstMatch(message);
  if (match == null) return null;
  final amount = _wholeFrancs(match.group(2)!);
  final isFailed = match.group(5) == 'FAILED';
  final extra = _additionalFee.firstMatch(message);
  final extraFee = extra == null ? 0 : _wholeFrancs(extra.group(1)!);
  final baseFee = _wholeFrancs(match.group(7)!);
  final fee = baseFee == null || extraFee == null ? null : baseFee + extraFee;
  final occurredAt = DateTime.tryParse(match.group(6)!);
  if (amount == null || fee == null || occurredAt == null) return null;
  return RailMessage(
    state: isFailed ? ProviderState.failed : ProviderState.completed,
    amountMinor: amount,
    recipientName: match.group(3),
    destinationBank: match.group(4),
    occurredAt: occurredAt,
    // A payment that failed was charged nothing, whatever the text lists.
    feeMinor: isFailed ? null : fee,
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

/// BK's text when a card is used, such as:
///
/// `TEST,EUR49 Purchase approved with **1234 at Dublin on 12:02 01.11.26.Avail
/// Bal RWF136 757.Queries?Call +250788000000.`
///
/// It starts with the cardholder's name, which isn't kept. The amount is in
/// the currency paid, and the available balance in the card's own; amounts
/// can have spaces between thousands. Besides `Purchase`, BK names other ways
/// of paying, such as `Mail/phone Order` for online and phone payments.
final RegExp _cardPurchase = RegExp(
  r'^\s*[^,]*,\s*([A-Z]{3})\s*([\d ,]+(?:\.\d+)?) '
  r'(?:Purchase|[A-Za-z][A-Za-z/ -]{0,30}?) approved with '
  r'\*+(\d{4}) at (.+?) on (\d{2}):(\d{2}) (\d{2})\.(\d{2})\.(\d{2})\s*\.\s*'
  r'Avail Bal\s*([A-Z]{3})\s*([\d ,]+(?:\.\d+)?)',
);

/// Card texts that put money back on the card rather than spend it.
final RegExp _cardMoneyBack = RegExp(
  r'refund|reversal|credit|return|deposit',
  caseSensitive: false,
);

MoneyMovement? _movementFromCard(String message) {
  final match = _cardPurchase.firstMatch(message);
  if (match == null) return null;
  final kind = message.substring(0, match.end).split(' approved with ').first;
  if (_cardMoneyBack.hasMatch(kind.substring(kind.indexOf(',') + 1))) {
    return null;
  }
  String digits(String text) => text.replaceAll(' ', '');
  final currency = match.group(1)!;
  final amount = _minor(digits(match.group(2)!), currency);
  final balanceCurrency = match.group(10)!;
  final balance = _minor(digits(match.group(11)!), balanceCurrency);
  // BK writes Rwandan time, wherever the card was used.
  final occurredAt = DateTime.tryParse(
    '20${match.group(9)}-${match.group(8)}-${match.group(7)}'
    'T${match.group(5)}:${match.group(6)}:00+02:00',
  );
  if (amount == null || amount <= 0 || occurredAt == null) return null;
  final card = match.group(3)!;
  final movement = MoneyMovement(
    isOutgoing: true,
    isFromBank: true,
    amount: amount,
    currency: currency,
    occurredAt: occurredAt,
    // The text has no reference of its own, but one card can't pay the same
    // amount twice in the same minute.
    reference:
        'card-$card-${occurredAt.toUtc().toIso8601String()}-$currency-$amount',
    ownNumber: card,
    counterpartyName: match.group(4)!.trim(),
    source: 'card alert',
  );
  return balance == null
      ? movement
      : movement._withBalance(balance, balanceCurrency);
}
