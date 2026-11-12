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
    final capture = MessageCapture(ledger);
    final notes = texts.where((text) => text.isNotice).toList();
    // Each part of each transaction text, in the order the money moved: when
    // the text says, as texts can arrive out of order; otherwise when it came.
    final parts = <_Part>[
      for (final text in texts)
        if (!text.isNotice)
          for (final body in providerMessageParts(text.body))
            _Part.read(body, text.receivedAt),
    ];
    final order = {for (final (i, part) in parts.indexed) part: i};
    parts.sort((x, y) {
      final byTime = x.at.compareTo(y.at);
      return byTime != 0 ? byTime : order[x]!.compareTo(order[y]!);
    });

    // Where each account starts, and its balance then.
    final balances = <String, int>{};
    final latest = <String, int>{};
    final starts = <String, MoneyMovement>{};
    for (final part in parts) {
      final movement = part.movement;
      final account = _accountOf(capture, movement);
      if (account == null || movement!.balanceMinor == null) continue;
      if (movement.isDayOnly) continue;
      starts.putIfAbsent(account.id, () => movement);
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

    for (final note in notes) {
      try {
        notices?.record(
          ServiceNoticeMessage(
            sender: note.sender,
            body: note.body,
            receivedAt: note.receivedAt,
          ),
        );
      } on Exception {
        // A notice is only for reading.
      }
    }

    var recorded = 0;
    var already = 0;
    var notRead = 0;
    final gaps = <String, _Gap>{};
    await payments.holdingNews(() async {
      for (var i = 0; i < parts.length; i++) {
        final part = parts[i];
        final MessageResult result;
        try {
          result = payments.receiveMessage(part.body);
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
        _followChain(capture, part.movement, balances, latest);
        _followBalance(capture, part.movement, gaps);
        if (i % 25 == 0) {
          onProgress?.call(i, parts.length);
          // Lets the screen draw between batches.
          await Future<void>.delayed(Duration.zero);
        }
      }
      // The latest text's balance is the account's, whatever came before.
      for (final MapEntry(key: id, value: gap) in gaps.entries) {
        _closeGap(id, gap);
      }
    });
    final summary = SmsImportSummary(
      finishedAt: now(),
      texts: texts.length,
      recorded: recorded,
      already: already,
      notRead: notRead,
    );
    ledger.recordSmsImport(summary);
    onProgress?.call(parts.length, parts.length);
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

  /// When a text's stated balance isn't what Ranga has, money moved without a
  /// text. Once the next text with a balance agrees, so it isn't just one text
  /// out of order, the difference is recorded where it first showed.
  void _followBalance(
    MessageCapture capture,
    MoneyMovement? movement,
    Map<String, _Gap> gaps,
  ) {
    final account = _accountOf(capture, movement);
    final stated = movement?.balanceMinor;
    if (account == null || stated == null || movement!.isDayOnly) return;
    final offset = ledger.balanceOf(account.id) - stated;
    final gap = gaps[account.id];
    if (offset == 0) {
      gaps.remove(account.id);
    } else if (gap != null && gap.offset == offset) {
      _closeGap(account.id, gap);
      gaps.remove(account.id);
    } else {
      gaps[account.id] = _Gap(offset, movement.occurredAt);
    }
  }

  void _closeGap(String accountId, _Gap gap) {
    final at = gap.at.subtract(const Duration(seconds: 1));
    ledger.recordBalanceFromText(
      accountId: accountId,
      deltaMinor: -gap.offset,
      occurredAt: at,
      idempotencyKey: 'text-balance:$accountId:${at.toUtc().toIso8601String()}',
    );
  }

  /// When a text's balance is the one before it, moved by its amount and fee,
  /// it's taken as the provider's, so it isn't left asking for review.
  void _followChain(
    MessageCapture capture,
    MoneyMovement? movement,
    Map<String, int> balances,
    Map<String, int> latest,
  ) {
    final account = _accountOf(capture, movement);
    if (account == null) return;
    final trusted = balances[account.id];
    final seen = latest[account.id];
    final change = movement!.isOutgoing
        ? -movement.amount - movement.fee
        : movement.amount - movement.fee;
    final balance = movement.balanceMinor;
    if (balance == null) {
      // No balance to check, but the chain carries on through it.
      if (trusted != null) balances[account.id] = trusted + change;
      if (seen != null) latest[account.id] = seen + change;
      return;
    }
    latest[account.id] = balance;
    // It follows on from the last balance that did, or from the last one
    // given, when that was real but money had moved without a text.
    final follows =
        (trusted != null && trusted + change == balance) ||
        (seen != null && seen + change == balance);
    if (!follows) return;
    balances[account.id] = balance;
    final id = ledger.transactionIdForKey('message:${movement.reference}');
    if (id != null && ledger.activityItem(id).needsReview) {
      ledger.confirmFromMessage(id);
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

/// One part of a provider text, with what it says moved and when.
class _Part {
  _Part(this.body, this.movement, this.at);

  factory _Part.read(String body, DateTime receivedAt) {
    final movement = readMoneyMovement(body);
    // A text giving only the day is placed by when it came.
    final at = movement == null || movement.isDayOnly
        ? receivedAt
        : movement.occurredAt;
    return _Part(body, movement, at);
  }

  final String body;
  final MoneyMovement? movement;
  final DateTime at;
}

/// A difference between Ranga's balance and a text's, and when it showed.
class _Gap {
  const _Gap(this.offset, this.at);

  final int offset;
  final DateTime at;
}
