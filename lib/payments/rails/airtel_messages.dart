import '../../beneficiaries/beneficiary_types.dart';
import '../payment_rail.dart';
import 'mtn_messages.dart';

/// Airtel Money's texts, sent as `AirtelMoney`, about money that came in or
/// went out, or airtime bought, or null for any other text.
///
/// Airtel gives no time, but its transaction ID starts with the date and the
/// minute, Kigali time: `CI261210.0759.A01380R` is 10 December 2026, 07:59.
///
/// Sending brings two texts with one ID. Only the second is read: the first,
/// `161TXN (MP…) Transaction of RWF 1000 to E Kash App…`, gives no fee or
/// who it went to.
MoneyMovement? readAirtelMovement(String message) {
  final text = message.replaceAll(RegExp(r'\s+'), ' ').trim();
  final received = _received.firstMatch(text);
  if (received != null) {
    return _movement(
      isOutgoing: false,
      reference: received.group(1)!,
      amount: received.group(2)!,
      name: received.group(3)!,
      number: received.group(4)!,
      network: received.group(5)!,
      balance: received.group(6)!,
    );
  }
  final sent = _sent.firstMatch(text);
  if (sent != null) {
    return _movement(
      isOutgoing: true,
      reference: sent.group(1)!,
      name: sent.group(2)!,
      number: sent.group(3)!,
      network: sent.group(4)!,
      amount: sent.group(5)!,
      fee: sent.group(6)!,
      balance: sent.group(7)!,
    );
  }
  final airtime = _airtime.firstMatch(text);
  if (airtime != null) {
    final amount = _francs(airtime.group(2)!);
    final balance = _francs(airtime.group(3)!);
    final occurredAt = _timeOf(airtime.group(1)!);
    if (amount == null || amount <= 0 || balance == null) return null;
    if (occurredAt == null) return null;
    // Like MTN's, without the number it was for, so it's never taken for a
    // transfer to one of the person's own accounts.
    return MoneyMovement(
      isOutgoing: true,
      isFromBank: false,
      amount: amount,
      occurredAt: occurredAt,
      reference: 'airtel-${airtime.group(1)!.toUpperCase()}',
      counterpartyName: 'Airtime',
      isAirtime: true,
      source: airtelSource,
      balanceMinor: balance,
      balanceCurrency: 'RWF',
    );
  }
  return null;
}

/// `*149*TID:RC261210.1437.Q05117*S* Airtime of Rwf 1000 succeeded to
/// 735123456 .Your New Balance Rwf 4980 *EN#`
final RegExp _airtime = RegExp(
  r'^\*149\*\s*TID:?\s*([A-Z]{2}\d{6}\.\d{4}\.[A-Z0-9]+)\*S\*\s*'
  r'Airtime of Rwf\s*([\d,]+) succeeded to \d{9,12}\s*\.\s*'
  r'Your New Balance Rwf\s*([\d,]+)',
  caseSensitive: false,
);

/// Airtel Money's text for money that came in from MoMo, as the facts of an
/// eKash payment to an Airtel number that reached it, or null for any other
/// text. It reached this phone, so it was the person's own Airtel number; the
/// number it came from is the MoMo wallet paid from.
RailMessage? readAirtelArrival(String message) {
  final movement = readAirtelMovement(message);
  if (movement == null ||
      movement.isOutgoing ||
      movement.counterpartyBank != 'MTN MoMo') {
    return null;
  }
  return RailMessage(
    state: ProviderState.completed,
    amountMinor: movement.amount,
    destinationBank: 'Airtel',
    sourceIdentifier: movement.counterpartyNumber,
    occurredAt: movement.occurredAt,
    providerReference: movement.reference,
    fromProvider: 'MTN MoMo',
  );
}

/// Airtel Money's text for money sent from it to a number, or for airtime
/// bought with it, as the facts of a payment from the Airtel Money wallet, or
/// null for any other text.
RailMessage? readAirtelSent(String message) {
  final movement = readAirtelMovement(message);
  if (movement == null || !movement.isOutgoing) return null;
  // To a bank there's no account number: the bank and the holder's name, as
  // MTN's eKash text gives them.
  final isToBank = !movement.isAirtime && movement.counterpartyNumber == null;
  return RailMessage(
    state: ProviderState.completed,
    amountMinor: movement.amount,
    isAirtime: movement.isAirtime,
    destinationBank: isToBank ? movement.counterpartyBank : null,
    destinationIdentifier: movement.counterpartyNumber,
    recipientName: movement.counterpartyName,
    feeMinor: movement.fee,
    occurredAt: movement.occurredAt,
    providerReference: movement.reference,
    fromProvider: 'Airtel Money',
  );
}

/// `151TID CI261210.0759.A01380R You have received RWF 1000 from NAME
/// 250788123456 in MTN Rwanda.Your NEW BALANCE is RWF 2000.`
final RegExp _received = RegExp(
  r'^\d*\s*TID\s+([A-Z]{2}\d{6}\.\d{4}\.[A-Z0-9]+)\s+You have received '
  r'RWF\s*([\d,]+) from (.+?) (\d{9,12}) in ([^.]+)\.\s*'
  r'Your NEW BALANCE is RWF\s*([\d,]+)',
  caseSensitive: false,
);

/// `*165* TID MP261210.0907.E02821*S* Money successfully sent to NAME
/// 0788123456 in MTN . Amt 1,000. CHARGES Rwf 20. NEW BAL is Rwf 980.. *EN#`
///
/// Through eKash to a bank, it names the bank where the network goes, and the
/// account holder's phone, with a `+`, where the number goes: `sent to NAME
/// +250788123456 in Bank of Kigali Plc .`
final RegExp _sent = RegExp(
  r'^\*165\*\s*TID\s+([A-Z]{2}\d{6}\.\d{4}\.[A-Z0-9]+)\*S\*\s*'
  r'Money successfully sent to (.+?) \+?(\d{9,12}) in ([^.]+?)\s*\.\s*'
  r'Amt\s*([\d,]+)\.\s*CHARGES Rwf\s*([\d,]+)\.\s*NEW BAL is Rwf\s*([\d,]+)',
  caseSensitive: false,
);

MoneyMovement? _movement({
  required bool isOutgoing,
  required String reference,
  required String amount,
  required String name,
  required String number,
  required String network,
  required String balance,
  String fee = '0',
}) {
  final francs = _francs(amount);
  final charges = _francs(fee);
  final after = _francs(balance);
  final occurredAt = _timeOf(reference);
  if (francs == null || francs <= 0 || charges == null || after == null) {
    return null;
  }
  if (occurredAt == null) return null;
  return MoneyMovement(
    isOutgoing: isOutgoing,
    isFromBank: false,
    amount: francs,
    fee: charges,
    occurredAt: occurredAt,
    reference: 'airtel-${reference.toUpperCase()}',
    counterpartyName: name.trim(),
    // A bank's text gives the holder's phone, which isn't where the money
    // went, so it's never taken for a wallet sent to.
    counterpartyNumber: _isWallet(network)
        ? normalizeRwandaPhone(number) ?? number
        : null,
    counterpartyBank: _isWallet(network)
        ? _walletOn(network)
        : _bankNamed(network),
    source: airtelSource,
    balanceMinor: after,
    balanceCurrency: 'RWF',
  );
}

/// What [MoneyMovement.source] is for Airtel Money's texts.
const String airtelSource = 'airtel';

/// The wallet provider on [network], as tunga names it: `MTN Rwanda` is MTN
/// MoMo.
String _walletOn(String network) {
  final plain = network.trim();
  return plain.toLowerCase().startsWith('mtn') ? 'MTN MoMo' : plain;
}

/// Whether [network] is a mobile network, rather than a bank eKash paid.
bool _isWallet(String network) {
  final plain = network.trim().toLowerCase();
  return plain.startsWith('mtn') || plain.startsWith('airtel');
}

/// The bank as tunga names it: `Bank of Kigali Plc` is Bank of Kigali.
String _bankNamed(String network) => network.trim().replaceFirst(
  RegExp(r'\s+(?:plc|ltd|limited)$', caseSensitive: false),
  '',
);

int? _francs(String text) => int.tryParse(text.replaceAll(',', ''));

/// The time in an ID like `CI261210.0759.A01380R`: yymmdd.HHMM, Kigali time.
DateTime? _timeOf(String reference) {
  final match = RegExp(
    r'^[A-Z]{2}(\d{2})(\d{2})(\d{2})\.(\d{2})(\d{2})\.',
    caseSensitive: false,
  ).firstMatch(reference);
  if (match == null) return null;
  final [year, month, day, hour, minute] = [
    for (var i = 1; i <= 5; i++) int.parse(match.group(i)!),
  ];
  if (month < 1 || month > 12 || day < 1 || day > 31) return null;
  if (hour > 23 || minute > 59) return null;
  final at = DateTime.utc(2000 + year, month, day, hour - 2, minute);
  // A day that doesn't exist, like 31 April, rolls over.
  final local = at.add(const Duration(hours: 2));
  return local.day == day ? at : null;
}
