import '../beneficiaries/beneficiary_types.dart';

/// The two ways MTN MoMo sends money.
enum SendChannel {
  /// Reaches other MTN numbers.
  momo('Momo'),

  /// Reaches Airtel numbers and bank accounts.
  ekash('eKash');

  const SendChannel(this.label);

  final String label;

  /// What to say when this channel can't reach the chosen destination.
  String get mismatch => switch (this) {
    momo => 'Momo only sends to MTN numbers. Choose eKash.',
    ekash => 'eKash doesn\'t send to MTN numbers. Choose Momo.',
  };

  /// The channel that reaches a stored destination, or null if neither does or
  /// it isn't complete.
  static SendChannel? of(DestinationKind kind, String identifier) =>
      switch (kind) {
        DestinationKind.bankAccount => ekash,
        DestinationKind.merchantCode || DestinationKind.airtime => null,
        DestinationKind.phone => switch (providerForPhone(identifier)) {
          null => null,
          'MTN MoMo' => momo,
          _ => ekash,
        },
      };
}
