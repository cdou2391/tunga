import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/notifications/service_notice_book.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/provider_messages.dart';

import '../support/test_database.dart';

class _Messages implements ProviderMessages, ProviderServiceMessages, SmsInbox {
  final transactions = StreamController<String>.broadcast();
  final notices = StreamController<ServiceNoticeMessage>.broadcast();
  List<String> showing = [];
  List<ServiceNoticeMessage> showingNotices = [];
  List<SmsText> unread = [];
  Completer<List<SmsText>>? pendingSms;
  void Function()? onReadSms;
  void Function()? beforeAcknowledgement;
  bool failsBatchAcknowledgement = false;
  int acknowledgementAttempts = 0;
  int acknowledgedBatches = 0;
  final acknowledgedNotices = <ServiceNoticeMessage>[];
  bool failsNoticeAcknowledgement = false;

  @override
  Future<bool> isEnabled() async => true;
  @override
  Future<void> openSettings() async {}
  @override
  Future<List<String>> active() async => showing;
  @override
  Stream<String> get incoming => transactions.stream;
  @override
  Future<List<ServiceNoticeMessage>> activeNotices() async => showingNotices;
  @override
  Stream<ServiceNoticeMessage> get incomingNotices => notices.stream;
  @override
  Future<void> acknowledgeNotice(ServiceNoticeMessage notice) async {
    if (failsNoticeAcknowledgement) throw Exception('notice queue unavailable');
    acknowledgedNotices.add(notice);
  }

  @override
  Future<bool> hasSmsAccess() async => true;
  @override
  Future<SmsAccess> requestSmsAccess() async => SmsAccess.granted;
  @override
  Future<void> openAppSettings() async {}
  @override
  Future<List<SmsText>> unreadSms() async {
    onReadSms?.call();
    return pendingSms?.future ?? unread;
  }

  @override
  Future<void> acknowledgeSms() async {
    acknowledgementAttempts++;
    beforeAcknowledgement?.call();
    if (failsBatchAcknowledgement) {
      throw Exception('SMS acknowledgement failed');
    }
    acknowledgedBatches++;
    unread = [];
  }

  // No history or notification copy can rescue a failed inbox recording.
  @override
  Future<List<SmsText>> smsSince(DateTime since) async => const [];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  late _Messages source;
  late MessageWatcher watcher;
  late String wallet;
  final at = DateTime.utc(2026, 11, 9, 14);

  // Fabricated provider messages with distinct identities.
  String received(int amount) =>
      'You have received $amount RWF from TEST PERSON (*********111) at '
      '2026-11-09 16:00:00. FT Id: 90000$amount';

  SmsText text(String body, {String sender = 'M-Money'}) =>
      SmsText(sender: sender, body: body, receivedAt: at);

  ServiceNoticeMessage notice() => ServiceNoticeMessage(
    sender: 'MoMo',
    body: 'Test service maintenance notice.',
    receivedAt: at,
  );

  void rejectTransactions({int? amount}) {
    database.db.execute('''
      CREATE TRIGGER reject_message BEFORE INSERT ON ledger_entries
      ${amount == null ? '' : 'WHEN abs(NEW.amount_minor) = $amount'}
      BEGIN SELECT RAISE(ABORT, 'test storage unavailable'); END
    ''');
  }

  void rejectNotices() {
    database.db.execute('''
      CREATE TRIGGER reject_notice BEFORE INSERT ON service_notices
      BEGIN SELECT RAISE(ABORT, 'test storage unavailable'); END
    ''');
  }

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(
      database.db,
      now: () => at.subtract(const Duration(hours: 1)),
    );
    wallet = ledger.createAccount(
      name: 'Wallet',
      type: TrackedAccountType.mobileWallet,
      institution: 'MTN MoMo',
      fundingProvider: 'MTN MoMo',
      openingBalanceMinor: 10000,
    );
    payments = PaymentOrchestrator(database.db, ledger, const RailRegistry([]));
    source = _Messages();
    watcher = MessageWatcher(
      source,
      payments,
      serviceNotices: ledger.serviceNotices,
    );
  });

  tearDown(() async {
    watcher.stop();
    await source.transactions.close();
    await source.notices.close();
    database.dispose();
  });

  test(
    'a failed SMS insert stays pending and succeeds on the next check',
    () async {
      source.unread = [text(received(100))];
      final count = ledger.activities().length;
      rejectTransactions();

      await watcher.check();

      expect(source.acknowledgedBatches, 0);
      expect(source.unread, hasLength(1));
      expect(ledger.balanceOf(wallet), 10000);
      expect(ledger.activities(), hasLength(count));

      database.db.execute('DROP TRIGGER reject_message');
      await watcher.check();

      expect(source.acknowledgedBatches, 1);
      expect(source.unread, isEmpty);
      expect(ledger.balanceOf(wallet), 10100);
      expect(ledger.activities(), hasLength(count + 1));
      expect(ledger.integrityProblems(), isEmpty);
    },
  );

  for (final combined in [false, true]) {
    test(
      'a failed ${combined ? 'message part' : 'batch item'} preserves retry without duplicate postings',
      () async {
        source.unread = combined
            ? [text('${received(100)}\n${received(200)}\n${received(300)}')]
            : [text(received(100)), text(received(200)), text(received(300))];
        final count = ledger.activities().length;
        rejectTransactions(amount: 200);

        await watcher.check();

        expect(source.acknowledgedBatches, 0);
        expect(source.unread, isNotEmpty);
        expect(ledger.balanceOf(wallet), 10100);
        expect(ledger.activities(), hasLength(count + 1));

        database.db.execute('DROP TRIGGER reject_message');
        await watcher.check();

        expect(source.acknowledgedBatches, 1);
        expect(ledger.balanceOf(wallet), 10600);
        expect(ledger.activities(), hasLength(count + 3));
        expect(ledger.integrityProblems(), isEmpty);
      },
    );
  }

  for (final noticeFirst in [false, true]) {
    test(
      'a mixed batch stops at its failed ${noticeFirst ? 'transaction' : 'notice'} and retries in full',
      () async {
        final note = text(notice().body, sender: 'MoMo');
        source.unread = noticeFirst
            ? [note, text(received(100)), text(received(200))]
            : [text(received(100)), note, text(received(200))];
        final count = ledger.activities().length;
        if (noticeFirst) {
          rejectTransactions(amount: 100);
        } else {
          rejectNotices();
        }

        await watcher.check();

        expect(source.acknowledgementAttempts, 0);
        expect(source.unread, hasLength(3));
        expect(ledger.balanceOf(wallet), noticeFirst ? 10000 : 10100);
        expect(ledger.activities(), hasLength(count + (noticeFirst ? 0 : 1)));
        expect(ledger.serviceNotices.all(), hasLength(noticeFirst ? 1 : 0));

        database.db.execute(
          'DROP TRIGGER ${noticeFirst ? 'reject_message' : 'reject_notice'}',
        );
        await watcher.check();

        expect(source.acknowledgedBatches, 1);
        expect(source.unread, isEmpty);
        expect(ledger.balanceOf(wallet), 10300);
        expect(ledger.activities(), hasLength(count + 2));
        expect(ledger.serviceNotices.all(), hasLength(1));
        expect(ledger.integrityProblems(), isEmpty);
      },
    );
  }

  test(
    'acknowledgement happens only after every text and message part is saved',
    () async {
      source.unread = [
        text(received(100)),
        text(notice().body, sender: 'MoMo'),
        text('${received(200)}\n${received(300)}'),
      ];
      source.beforeAcknowledgement = () {
        expect(ledger.balanceOf(wallet), 10600);
        expect(ledger.serviceNotices.all(), hasLength(1));
        expect(ledger.integrityProblems(), isEmpty);
      };

      await watcher.check();

      expect(source.acknowledgementAttempts, 1);
      expect(source.acknowledgedBatches, 1);
      expect(source.unread, isEmpty);
    },
  );

  test('a failed batch acknowledgement retains all texts for a duplicate-safe retry', () async {
    source
      ..unread = [text(received(100)), text(notice().body, sender: 'MoMo')]
      ..failsBatchAcknowledgement = true;
    final count = ledger.activities().length;

    await watcher.check();

    expect(source.acknowledgementAttempts, 1);
    expect(source.acknowledgedBatches, 0);
    expect(source.unread, hasLength(2));
    expect(ledger.balanceOf(wallet), 10100);
    expect(ledger.serviceNotices.all(), hasLength(1));

    source.failsBatchAcknowledgement = false;
    await watcher.check();

    expect(source.acknowledgementAttempts, 2);
    expect(source.acknowledgedBatches, 1);
    expect(source.unread, isEmpty);
    expect(ledger.balanceOf(wallet), 10100);
    expect(ledger.activities(), hasLength(count + 1));
    expect(ledger.serviceNotices.all(), hasLength(1));
    expect(ledger.integrityProblems(), isEmpty);
  });

  for (final empty in [false, true]) {
    test(
      'stopping during an inbox read leaves an ${empty ? 'empty' : 'unprocessed'} batch unacknowledged',
      () async {
        final reading = Completer<void>();
        source
          ..pendingSms = Completer<List<SmsText>>()
          ..onReadSms = reading.complete;

        final checking = watcher.check();
        await reading.future;
        watcher.stop();
        source.pendingSms!.complete(empty ? [] : [text(received(100))]);
        await checking;

        expect(source.acknowledgementAttempts, 0);
        expect(ledger.balanceOf(wallet), 10000);
      },
    );
  }

  for (final combined in [false, true]) {
    test(
      'stopping after a save leaves later ${combined ? 'parts' : 'texts'} unprocessed and the batch pending',
      () async {
        source.unread = combined
            ? [text('${received(100)}\n${received(200)}')]
            : [text(received(100)), text(received(200))];
        final count = ledger.activities().length;
        payments.settledByMessage.addListener(watcher.stop);

        await watcher.check();
        payments.settledByMessage.removeListener(watcher.stop);

        expect(source.acknowledgementAttempts, 0);
        expect(source.unread, isNotEmpty);
        expect(ledger.balanceOf(wallet), 10100);
        expect(ledger.activities(), hasLength(count + 1));

        watcher = MessageWatcher(
          source,
          payments,
          serviceNotices: ledger.serviceNotices,
        );
        await watcher.check();

        expect(source.acknowledgedBatches, 1);
        expect(ledger.balanceOf(wallet), 10300);
        expect(ledger.activities(), hasLength(count + 2));
        expect(ledger.integrityProblems(), isEmpty);
      },
    );
  }

  test(
    'a failed SMS notice insert stays pending until it can be saved',
    () async {
      source.unread = [text(notice().body, sender: 'MoMo')];
      rejectNotices();

      await watcher.check();

      expect(source.acknowledgedBatches, 0);
      expect(source.acknowledgedNotices, isEmpty);
      expect(ledger.serviceNotices.all(), isEmpty);

      database.db.execute('DROP TRIGGER reject_notice');
      await watcher.check();

      expect(source.acknowledgedBatches, 1);
      expect(ledger.serviceNotices.all(), hasLength(1));
      expect(ledger.balanceOf(wallet), 10000);
    },
  );

  test(
    'an SMS notice needs a notice store before the batch is acknowledged',
    () async {
      source.unread = [text(notice().body, sender: 'MoMo')];

      await MessageWatcher(source, payments).check();

      expect(source.acknowledgedBatches, 0);
      expect(source.unread, hasLength(1));

      await watcher.check();

      expect(source.acknowledgedBatches, 1);
      expect(ledger.serviceNotices.all(), hasLength(1));
    },
  );

  test(
    'notification queue failure does not block a durably saved SMS notice',
    () async {
      source
        ..showingNotices = [notice()]
        ..unread = [text(notice().body, sender: 'MoMo')]
        ..failsNoticeAcknowledgement = true;

      await watcher.check();

      expect(source.acknowledgedBatches, 1);
      expect(source.acknowledgedNotices, isEmpty);
      expect(ledger.serviceNotices.all(), hasLength(1));

      source.failsNoticeAcknowledgement = false;
      await watcher.check();

      expect(source.acknowledgedNotices, hasLength(1));
      expect(ledger.serviceNotices.all(), hasLength(1));
    },
  );

  test(
    'a live transaction save failure is contained and later parts still record',
    () async {
      watcher.start();
      await Future<void>.delayed(Duration.zero);
      rejectTransactions(amount: 100);

      source.transactions.add('${received(100)}\n${received(200)}');
      source.notices.add(notice());
      await Future<void>.delayed(Duration.zero);

      expect(ledger.balanceOf(wallet), 10200);
      expect(ledger.serviceNotices.all(), hasLength(1));

      database.db.execute('DROP TRIGGER reject_message');
      source.transactions.add(received(100));
      await Future<void>.delayed(Duration.zero);

      expect(ledger.balanceOf(wallet), 10300);
      expect(ledger.integrityProblems(), isEmpty);
    },
  );

  test(
    'a live notice save failure is contained and never acknowledged',
    () async {
      watcher.start();
      await Future<void>.delayed(Duration.zero);
      rejectNotices();

      source.notices.add(notice());
      source.transactions.add(received(100));
      await Future<void>.delayed(Duration.zero);

      expect(source.acknowledgedNotices, isEmpty);
      expect(ledger.serviceNotices.all(), isEmpty);
      expect(ledger.balanceOf(wallet), 10100);

      database.db.execute('DROP TRIGGER reject_notice');
      source.notices.add(notice());
      await Future<void>.delayed(Duration.zero);

      expect(source.acknowledgedNotices, hasLength(1));
      expect(ledger.serviceNotices.all(), hasLength(1));
    },
  );
}
