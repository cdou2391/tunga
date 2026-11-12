import 'package:flutter/widgets.dart';

import '../ledger/ledger.dart';
import '../ledger/ledger_types.dart';
import '../notifications/service_notice_book.dart';
import 'message_capture.dart';
import 'payment_orchestrator.dart';
import 'provider_messages.dart';
import 'rails/mtn_messages.dart';

/// How far back an import of past texts reads.
const Duration smsHistoryWindow = Duration(days: 183);

/// Records the last six months of provider texts.
///
/// Each account the texts are about, and whose history hasn't been moved back
/// before, starts from its oldest text that gives a balance: the balance just
/// before it becomes the account's balance then. Every text is then recorded,
/// oldest first, through the same rules as a text that just arrived. A text
/// whose balance follows on from the one before can't easily be faked, so it
/// isn't left asking the person whether it's theirs.
class SmsHistoryImport {
  SmsHistoryImport({
    required this.ledger,
    required this.payments,
    this.notices,
    DateTime Function()? now,
  }) : now = now ?? DateTime.now;

  final Ledger ledger;
  final PaymentOrchestrator payments;
  final ServiceNoticeBook? notices;
  final DateTime Function() now;

  /// Whether an import has run before.
  bool get hasRun => ledger.lastSmsImport() != null;

  Future<SmsImportSummary> run(
    List<SmsText> texts, {
    void Function(int done, int total)? onProgress,
  }) async {
    final ordered = [...texts]
      ..sort((a, b) => a.receivedAt.compareTo(b.receivedAt));
    final capture = MessageCapture(ledger);

    // Where each account starts, and its balance then.
    final balances = <String, int>{};
    final starts = <String, MoneyMovement>{};
    for (final text in ordered) {
      if (text.isNotice) continue;
      for (final part in providerMessageParts(text.body)) {
        final movement = readMoneyMovement(part);
        final account = _accountOf(capture, movement);
        if (account == null || movement!.balanceMinor == null) continue;
        starts.putIfAbsent(account.id, () => movement);
      }
    }
    for (final MapEntry(key: id, value: first) in starts.entries) {
      if (ledger.historyStart(id) != null) continue;
      final before = _before(first);
      ledger.startHistoryAt(
        accountId: id,
        from: first.occurredAt.subtract(const Duration(seconds: 1)),
        balanceMinor: before,
      );
      balances[id] = before;
    }

    var recorded = 0;
    var already = 0;
    var notRead = 0;
    await payments.holdingNews(() async {
      for (var i = 0; i < ordered.length; i++) {
        final text = ordered[i];
        if (text.isNotice) {
          try {
            notices?.record(
              ServiceNoticeMessage(
                sender: text.sender,
                body: text.body,
                receivedAt: text.receivedAt,
              ),
            );
          } on Exception {
            // A notice is only for reading.
          }
        } else {
          for (final part in providerMessageParts(text.body)) {
            final MessageResult result;
            try {
              result = payments.receiveMessage(part);
            } on Exception {
              notRead++;
              continue;
            }
            switch (result) {
              case MessageResult.recorded || MessageResult.applied:
                recorded++;
              case MessageResult.duplicate:
                already++;
              case MessageResult.needsPerson || MessageResult.notRecognized:
                notRead++;
            }
            _followChain(capture, readMoneyMovement(part), balances);
          }
        }
        if (i % 25 == 0) {
          onProgress?.call(i, ordered.length);
          // Lets the screen draw between batches.
          await Future<void>.delayed(Duration.zero);
        }
      }
    });
    final summary = SmsImportSummary(
      finishedAt: now(),
      texts: ordered.length,
      recorded: recorded,
      already: already,
      notRead: notRead,
    );
    ledger.recordSmsImport(summary);
    onProgress?.call(ordered.length, ordered.length);
    return summary;
  }

  /// The account a movement is about, when it's an asset in the movement's own
  /// currency, the only case where its balance can be followed.
  TrackedAccount? _accountOf(MessageCapture capture, MoneyMovement? movement) {
    if (movement == null) return null;
    final account = capture.accountFor(movement);
    if (account == null ||
        account.type.isLiability ||
        account.currency != movement.currency) {
      return null;
    }
    if (movement.balanceCurrency != null &&
        movement.balanceCurrency != account.currency) {
      return null;
    }
    return account;
  }

  /// The balance just before [movement], from the balance it says it left.
  int _before(MoneyMovement movement) => movement.isOutgoing
      ? movement.balanceMinor! + movement.amount + movement.fee
      : movement.balanceMinor! - movement.amount + movement.fee;

  /// When a text's balance is the one before it, moved by its amount and fee,
  /// it's taken as the provider's, so it isn't left asking for review.
  void _followChain(
    MessageCapture capture,
    MoneyMovement? movement,
    Map<String, int> balances,
  ) {
    final account = _accountOf(capture, movement);
    if (account == null) return;
    final previous = balances[account.id];
    final change = movement!.isOutgoing
        ? -movement.amount - movement.fee
        : movement.amount - movement.fee;
    final balance = movement.balanceMinor;
    if (balance == null) {
      // No balance to check, but the chain carries on through it.
      if (previous != null) balances[account.id] = previous + change;
      return;
    }
    if (previous != null && previous + change == balance) {
      final id = ledger.transactionIdForKey('message:${movement.reference}');
      if (id != null && ledger.activityItem(id).needsReview) {
        ledger.confirmFromMessage(id);
      }
    }
    balances[account.id] = balance;
  }
}

/// Runs an import of past texts and tells screens how it's going.
class SmsHistoryController extends ChangeNotifier {
  SmsInbox? _inbox;
  SmsHistoryImport? _importer;

  bool isRunning = false;
  int done = 0;
  int total = 0;
  SmsImportSummary? last;
  bool failed = false;

  /// Whether an import can run here.
  bool get isAvailable => _inbox != null && _importer != null;

  void attach({required SmsInbox inbox, required SmsHistoryImport importer}) {
    _inbox = inbox;
    _importer = importer;
    last = importer.ledger.lastSmsImport();
    // Attached while the app first builds, before any screen shows it, so
    // there's no one to tell yet.
  }

  Future<void> run() async {
    final inbox = _inbox;
    final importer = _importer;
    if (inbox == null || importer == null || isRunning) return;
    isRunning = true;
    done = 0;
    total = 0;
    failed = false;
    notifyListeners();
    try {
      final texts = await inbox.smsSince(
        importer.now().subtract(smsHistoryWindow),
      );
      total = texts.length;
      notifyListeners();
      last = await importer.run(
        texts,
        onProgress: (sofar, all) {
          done = sofar;
          total = all;
          notifyListeners();
        },
      );
    } on Exception {
      failed = true;
    } finally {
      isRunning = false;
      notifyListeners();
    }
  }

  /// Once, by itself, when SMS access is first allowed.
  Future<void> runIfNeverRun() async {
    final inbox = _inbox;
    final importer = _importer;
    if (inbox == null || importer == null || isRunning || importer.hasRun) {
      return;
    }
    try {
      if (!await inbox.hasSmsAccess()) return;
    } on Exception {
      return;
    }
    await run();
  }
}

/// Lets any screen find the import of past texts.
class SmsHistoryScope extends InheritedNotifier<SmsHistoryController> {
  const SmsHistoryScope({
    super.key,
    required SmsHistoryController super.notifier,
    required super.child,
  });

  static SmsHistoryController? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SmsHistoryScope>()?.notifier;
}
