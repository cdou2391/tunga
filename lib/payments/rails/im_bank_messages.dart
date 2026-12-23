import 'mtn_messages.dart';

/// Where a movement read from I&M Bank's texts came from.
const String imBankSource = 'im bank';

/// The institution I&M Bank accounts are saved under.
const String imBankInstitution = 'I&M Bank';

/// What I&M charges for each text it sends about a transaction. The balance
/// in the text already has it taken off.
const int _textCharge = 50;

/// eKash's charge on money sent out. The text doesn't give it, but the
/// balance drops by it.
const int _ekashCharge = 20;

/// I&M Bank's texts, sent as `IMBank RW`, about money in or out of an account,
/// or null for any other text, such as:
///
/// `TEST PERSON ac 1234*****01 CR by 1,000RWF on 17-12-26 at KIGALI HQ,
/// Ref:EKASH 30000000001 FROM TEST PERSON Bal=15,000RWF`
///
/// They give only the day, so the movement is placed at noon, Kigali time, and
/// no reference of their own, so a text is known by its day, amount and the
/// balance it left.
MoneyMovement? readImBankMovement(String message) {
  final text = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final match = _movement.firstMatch(text);
  if (match == null) return null;
  final amount = _francs(match.group(4)!);
  final balance = _francs(match.group(9)!);
  final occurredAt = DateTime.tryParse(
    '20${match.group(7)}-${match.group(6)}-${match.group(5)}T12:00:00+02:00',
  );
  if (amount == null || amount <= 0 || balance == null || occurredAt == null) {
    return null;
  }
  final isOutgoing = match.group(3)!.toUpperCase() == 'DR';
  final reference = match.group(8)!.trim();
  final merchantCode = isOutgoing
      ? _merchant.firstMatch(reference)?.group(1)
      : null;
  final other = _other.firstMatch(reference);
  final day = '${match.group(7)}${match.group(6)}${match.group(5)}';
  return MoneyMovement(
    isOutgoing: isOutgoing,
    isFromBank: true,
    amount: amount,
    fee:
        _textCharge +
        (isOutgoing && reference.toUpperCase().contains('EKASH')
            ? _ekashCharge
            : 0),
    occurredAt: occurredAt,
    reference: 'imbank-$day-${match.group(3)!.toUpperCase()}-$amount-$balance',
    ownNumber: match.group(2),
    // The name after FROM on money out is the account holder's own.
    counterpartyName:
        merchantCode == null &&
            other != null &&
            (other.group(1)!.toUpperCase() == 'TO') == isOutgoing
        ? other.group(2)
        : null,
    counterpartyNumber: merchantCode,
    isMerchant: merchantCode != null,
    description: reference.isEmpty ? null : reference,
    isDayOnly: true,
    source: imBankSource,
    linkedReference: _ekashReference.firstMatch(reference)?.group(1),
    balanceMinor: balance,
    balanceCurrency: 'RWF',
  );
}

final RegExp _movement = RegExp(
  r'^(.+?) ac ([\d*]+) (CR|DR) by ([\d,]+(?:\.\d+)?) ?RWF on '
  r'(\d{2})-(\d{2})-(\d{2})\b.*?Ref: ?(.*?) ?Bal= ?(-?[\d,]+(?:\.\d+)?) ?RWF',
  caseSensitive: false,
);

/// Who it came from or went to, from the reference: `… FROM TEST PERSON` or
/// `MB EKASH TO TEST PERSON MOMO`.
final RegExp _other = RegExp(
  r'\b(FROM|TO) (.+?)(?: MOMO)?$',
  caseSensitive: false,
);

/// A merchant paid straight from the account: the merchant code follows I&M's
/// eKash ID, as in `EKASH IMBOB20261201TRW000001/12345678 FROM TEST`.
final RegExp _merchant = RegExp(
  r'\bEKASH \S+?/(\d{4,})\b',
  caseSensitive: false,
);

/// The sending side's own reference: MoMo's transaction ID or BK's event
/// number, as in `EKASH 30000000001` or `EKASH FTCM0000TEST01`.
final RegExp _ekashReference = RegExp(
  r'\bEKASH ([0-9]{6,}|FT[0-9A-Z]{6,})\b',
  caseSensitive: false,
);

/// Whole francs, from `1,000` or `1,000.00`.
int? _francs(String text) {
  return double.tryParse(text.replaceAll(',', ''))?.round();
}
