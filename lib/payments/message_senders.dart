/// The exact SMS sender IDs supported by tunga's notification filters.
enum MessageSender {
  mMoney('M-Money', 'MTN MoMo transactions'),
  bk('BKeBANK', 'Bank of Kigali transactions'),
  bkBank('BK BANK', 'Bank of Kigali account alerts'),
  bkCard('BKCardalert', 'Bank of Kigali card alerts'),
  momo('MoMo', 'MoMo service notices'),
  airtel('AirtelMoney', 'Airtel Money transactions'),
  imBank('IMBank RW', 'I&M Bank transactions');

  const MessageSender(this.id, this.description);
  final String id;
  final String description;
}

/// The institutions people turn on in tunga. Each covers all of its sender
/// IDs, which Android still stores and filters one by one.
enum MessageInstitution {
  mtn('MTN MoMo', 'Payments, transfers, balances and service notices', {
    MessageSender.mMoney,
    MessageSender.momo,
  }),
  bk('Bank of Kigali', 'Account, transfer and card alerts', {
    MessageSender.bk,
    MessageSender.bkBank,
    MessageSender.bkCard,
  }),
  airtel('Airtel Money', 'Money received and sent', {MessageSender.airtel}),
  imBank('I&M Bank', 'Money in and out of your account', {
    MessageSender.imBank,
  });

  const MessageInstitution(this.label, this.description, this.senders);

  final String label;
  final String description;
  final Set<MessageSender> senders;

  /// Its sender IDs, as a person would read them: "M-Money and MoMo".
  String get senderNames {
    final ids = [for (final sender in senders) sender.id];
    return ids.length == 1
        ? ids.single
        : '${ids.sublist(0, ids.length - 1).join(', ')} and ${ids.last}';
  }

  /// On when tunga reads any of its senders.
  bool isOn(Map<MessageSender, bool> settings) =>
      senders.any((sender) => settings[sender] ?? false);
}

/// Stored and enforced by Android, including when Flutter is closed.
abstract interface class MessageSenderSettings {
  Future<Map<MessageSender, bool>> readSenderSettings();
  Future<void> setSenderEnabled(MessageSender sender, bool enabled);
}
