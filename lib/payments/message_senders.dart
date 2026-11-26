/// The exact SMS sender IDs supported by tunga's notification filters.
enum MessageSender {
  mMoney('M-Money', 'MTN MoMo transactions'),
  bk('BKeBANK', 'Bank of Kigali transactions'),
  bkBank('BK BANK', 'Bank of Kigali account alerts'),
  bkCard('BKCardalert', 'Bank of Kigali card alerts'),
  momo('MoMo', 'MoMo service notices');

  const MessageSender(this.id, this.description);
  final String id;
  final String description;
}

/// Stored and enforced by Android, including when Flutter is closed.
abstract interface class MessageSenderSettings {
  Future<Map<MessageSender, bool>> readSenderSettings();
  Future<void> setSenderEnabled(MessageSender sender, bool enabled);
}
