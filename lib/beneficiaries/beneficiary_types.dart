enum PartyType {
  person('PERSON', 'Person'),
  business('BUSINESS', 'Business');

  const PartyType(this.wire, this.label);

  final String wire;
  final String label;

  static PartyType fromWire(String wire) =>
      values.firstWhere((type) => type.wire == wire);
}

/// How a beneficiary can be paid.
enum DestinationKind {
  phone('PHONE', 'Phone number'),
  bankAccount('BANK_ACCOUNT', 'Bank account'),
  merchantCode('MERCHANT_CODE', 'Merchant code'),

  /// Buying airtime. It's only for a payment, and never saved on a beneficiary.
  airtime('AIRTIME', 'Airtime'),

  /// Paying Rwanda Revenue a tax by its Doc ID. Only for a payment, and never
  /// saved on a beneficiary, as each declaration has its own.
  tax('TAX', 'Tax');

  const DestinationKind(this.wire, this.label);

  final String wire;
  final String label;

  static DestinationKind fromWire(String wire) =>
      values.firstWhere((kind) => kind.wire == wire);

  /// What a beneficiary can be paid by.
  static const List<DestinationKind> forBeneficiaries = [
    phone,
    bankAccount,
    merchantCode,
  ];
}

/// The destination of airtime bought for the person's own number.
const String airtimeForSelf = 'SELF';

/// A payment's stored destination, for reading.
String displayPaymentDestination(DestinationKind kind, String identifier) =>
    switch (kind) {
      DestinationKind.airtime when identifier == airtimeForSelf =>
        'Your number',
      DestinationKind.phone ||
      DestinationKind.airtime => formatDestination(identifier),
      DestinationKind.bankAccount ||
      DestinationKind.merchantCode ||
      DestinationKind.tax => identifier,
    };

enum BeneficiaryErrorCode {
  invalidName,
  invalidDestination,
  duplicateDestination,
  notFound,
  alreadyArchived,
  notArchived,
}

class BeneficiaryException implements Exception {
  const BeneficiaryException(this.code, this.message);

  final BeneficiaryErrorCode code;
  final String message;

  @override
  String toString() => 'BeneficiaryException(${code.name}): $message';
}

/// One place to pay someone.
class BeneficiaryDestination {
  const BeneficiaryDestination({
    required this.id,
    required this.kind,
    required this.provider,
    required this.identifier,
  });

  final String id;
  final DestinationKind kind;
  final String provider;

  /// In its stored form. See [displayDestination] for display.
  final String identifier;

  /// Only a phone number gets a phone's layout.
  String get displayDestination => kind == DestinationKind.phone
      ? formatDestination(identifier)
      : identifier;
}

/// Someone the person pays, with where to pay them: the chosen destination, and
/// any others they have. Without a choice, it's their main one.
class Beneficiary {
  const Beneficiary({
    required this.id,
    required this.displayName,
    required this.partyType,
    required this.kind,
    required this.provider,
    required this.identifier,
    required this.createdAt,
    this.nickname,
    this.note,
    this.isArchived = false,
    this.destinationId,
    this.destinations = const [],
  });

  final String id;
  final String displayName;
  final PartyType partyType;
  final DestinationKind kind;
  final String provider;

  /// The destination in its stored form. See [formatDestination] for display.
  final String identifier;
  final DateTime createdAt;
  final String? nickname;
  final String? note;
  final String? destinationId;

  /// Everywhere they can be paid now, the main one first.
  final List<BeneficiaryDestination> destinations;

  /// Their destinations, or for someone archived, the one they last had.
  List<BeneficiaryDestination> get allDestinations => destinations.isNotEmpty
      ? destinations
      : [
          BeneficiaryDestination(
            id: destinationId ?? '',
            kind: kind,
            provider: provider,
            identifier: identifier,
          ),
        ];

  /// This beneficiary, to be paid at [destination].
  Beneficiary withDestination(BeneficiaryDestination destination) =>
      Beneficiary(
        id: id,
        displayName: displayName,
        partyType: partyType,
        kind: destination.kind,
        provider: destination.provider,
        identifier: destination.identifier,
        createdAt: createdAt,
        nickname: nickname,
        note: note,
        isArchived: isArchived,
        destinationId: destination.id,
        destinations: destinations,
      );

  final bool isArchived;

  /// Up to two initials from the name, such as `AM` for `Annette Mukamana`.
  String get initials => initialsOf(displayName);

  /// The destination for reading. Only a phone number gets a phone's layout.
  String get displayDestination => kind == DestinationKind.phone
      ? formatDestination(identifier)
      : identifier;

  /// Where the money goes, such as `MTN MoMo · +250 788 123 456`.
  String get destinationLabel => '$provider · $displayDestination';

  /// [destinationLabel], and how many more destinations there are.
  String get summaryLabel => destinations.length > 1
      ? '$destinationLabel · +${destinations.length - 1} more'
      : destinationLabel;
}

/// Up to two initials from a name, such as `AM` for `Annette Mukamana`.
String initialsOf(String name) => name
    .trim()
    .split(RegExp(r'\s+'))
    .take(2)
    .map((word) => String.fromCharCode(word.runes.first).toUpperCase())
    .join();

/// A Rwandan mobile number as `2507XXXXXXXX`, or null if it isn't one.
///
/// Accepts the ways people write it, such as `0788 123 456` or
/// `+250 788-123-456`.
String? normalizeRwandaPhone(String input) {
  final digits = input.replaceAll(RegExp(r'[\s\-().+]'), '');
  final match = RegExp(r'^(?:00250|250|0)?(7[2389]\d{7})$').firstMatch(digits);
  return match == null ? null : '250${match.group(1)}';
}

/// The provider a stored Rwandan number's prefix belongs to, or null if it
/// isn't a stored Rwandan number.
String? providerForPhone(String normalizedPhone) {
  if (!RegExp(r'^2507\d{8}$').hasMatch(normalizedPhone)) return null;
  return switch (normalizedPhone[4]) {
    '8' || '9' => 'MTN MoMo',
    '2' || '3' => 'Airtel Money',
    _ => null,
  };
}

/// [input] in its stored form, or null if it isn't valid for [kind].
String? normalizeDestination(DestinationKind kind, String input) =>
    switch (kind) {
      DestinationKind.phone => normalizeRwandaPhone(input),
      DestinationKind.merchantCode || DestinationKind.tax =>
        RegExp(r'^\d+$').hasMatch(input.trim()) ? input.trim() : null,
      DestinationKind.bankAccount => _normalizeBankAccount(input),
      DestinationKind.airtime =>
        input == airtimeForSelf ? input : normalizeRwandaPhone(input),
    };

/// A bank account number as digits only. Banks use different lengths, so this
/// only rules out what can't be an account number.
String? _normalizeBankAccount(String input) {
  final digits = input.replaceAll(RegExp(r'[\s\-]'), '');
  return RegExp(r'^\d{5,20}$').hasMatch(digits) ? digits : null;
}

/// A stored destination for display. A stored Rwandan number reads as
/// `+250 788 123 456`, and anything else stays as it is.
String formatDestination(String identifier) {
  final phone = RegExp(r'^250(7[2389]\d)(\d{3})(\d{3})$')
      .firstMatch(identifier);
  return phone == null
      ? identifier
      : '+250 ${phone.group(1)} ${phone.group(2)} ${phone.group(3)}';
}
