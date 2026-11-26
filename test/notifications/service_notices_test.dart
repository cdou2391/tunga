import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tunga/data/database/app_database.dart';
import 'package:tunga/data/database/migrations.dart';
import 'package:tunga/ledger/ledger.dart';
import 'package:tunga/ledger/ledger_types.dart';
import 'package:tunga/notifications/service_notice_book.dart';
import 'package:tunga/payments/payment_orchestrator.dart';
import 'package:tunga/payments/payment_rail.dart';
import 'package:tunga/payments/provider_messages.dart';

import '../support/test_database.dart';

const maintenanceNotice =
    "Y'ello, due to a system maintenance activity scheduled "
    'on 11th November 2026, the MoMo Services will be unavailable for 60 minutes '
    'between 02:00 and 05:00AM';

class _Messages implements ProviderMessages, ProviderServiceMessages {
  final transactions = StreamController<String>.broadcast();
  final notices = StreamController<ServiceNoticeMessage>.broadcast();
  List<String> showing = [];
  List<ServiceNoticeMessage> serviceShowing = [];
  bool failsTransactions = false;
  bool failsNotices = false;
  Completer<List<ServiceNoticeMessage>>? pending;
  final acknowledged = <ServiceNoticeMessage>[];
  bool failsAcknowledgement = false;

  @override
  Future<bool> isEnabled() async => true;
  @override
  Future<void> openSettings() async {}
  @override
  Future<List<String>> active() async {
    if (failsTransactions) throw Exception('transaction access failed');
    return showing;
  }

  @override
  Future<List<ServiceNoticeMessage>> activeNotices() async {
    if (failsNotices) throw Exception('notice access failed');
    return pending?.future ?? serviceShowing;
  }

  @override
  Stream<String> get incoming => transactions.stream;
  @override
  Stream<ServiceNoticeMessage> get incomingNotices => notices.stream;
  @override
  Future<void> acknowledgeNotice(ServiceNoticeMessage notice) async {
    if (failsAcknowledgement) throw Exception('acknowledgement unavailable');
    acknowledged.add(notice);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late TestDatabase database;
  late Ledger ledger;
  late PaymentOrchestrator payments;
  final at = DateTime.utc(2026, 11, 9, 14);
  ServiceNoticeMessage notice({
    String body = maintenanceNotice,
    String sender = 'MoMo',
  }) => ServiceNoticeMessage(sender: sender, body: body, receivedAt: at);

  setUp(() {
    database = TestDatabase();
    ledger = Ledger(
      database.db,
      now: () => at.subtract(const Duration(hours: 1)),
    );
    payments = PaymentOrchestrator(database.db, ledger, const RailRegistry([]));
  });
  tearDown(() => database.dispose());

  test(
    'preserves the complete provider wording, separately from the ledger',
    () {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 20000,
      );
      final count = ledger.activities().length;
      expect(ledger.serviceNotices.record(notice()), isTrue);
      final saved = ledger.serviceNotices.all().single;
      expect(saved.body, maintenanceNotice);
      expect(saved.sender, 'MoMo');
      expect(saved.receivedAt, at);
      expect(saved.isRead, isFalse);
      expect(ledger.serviceNotices.unreadCount, 1);
      expect(ledger.balanceOf(wallet), 20000);
      expect(ledger.activities(), hasLength(count));
      expect(ledger.integrityProblems(), isEmpty);
    },
  );

  test(
    'repeated and rewrapped notices preserve read state and original text',
    () {
      final book = ledger.serviceNotices;
      var changes = 0;
      book.addListener(() => changes++);
      book.record(notice());
      book.markRead(book.all().single.id);
      expect(
        book.record(
          notice(
            body: maintenanceNotice.replaceAll(' ', '\n'),
            sender: ' momo ',
          ),
        ),
        isFalse,
      );
      expect(book.all().single.body, maintenanceNotice);
      expect(book.unreadCount, 0);
      expect(changes, 2);
    },
  );

  test('different notices are retained even with the same outage duration', () {
    ledger.serviceNotices.record(notice());
    ledger.serviceNotices.record(
      notice(body: maintenanceNotice.replaceFirst('11th', '12th')),
    );
    expect(ledger.serviceNotices.all(), hasLength(2));
    expect(ledger.serviceNotices.unreadCount, 2);
    ledger.serviceNotices.markRead(ledger.serviceNotices.all().first.id);
    expect(ledger.serviceNotices.unreadCount, 1);
    ledger.serviceNotices.markAllRead();
    expect(ledger.serviceNotices.unreadCount, 0);
  });

  test('rejects unrelated senders and empty text', () {
    for (final sender in ['MoMo offers', 'M-Money', 'someone', '']) {
      expect(ledger.serviceNotices.record(notice(sender: sender)), isFalse);
    }
    expect(ledger.serviceNotices.record(notice(body: ' \n ')), isFalse);
    expect(ledger.serviceNotices.all(), isEmpty);
  });

  test('notices and read state survive reopening the encrypted database', () {
    ledger.serviceNotices.record(notice());
    ledger.serviceNotices.markAllRead();
    database.reopen();
    final reopened = Ledger(database.db);
    expect(reopened.serviceNotices.all().single.body, maintenanceNotice);
    expect(reopened.serviceNotices.unreadCount, 0);
    expect(reopened.serviceNotices.record(notice()), isFalse);
  });

  test('upgrading v7 keeps financial records and adds an empty inbox', () {
    final directory = Directory.systemTemp.createTempSync('tunga_notices_');
    addTearDown(() => directory.deleteSync(recursive: true));
    final path = '${directory.path}/old.db';
    final old = openAppDatabase(
      path: path,
      keyHex: testKey,
      migrations: appMigrations.take(7).toList(),
    );
    final wallet = Ledger(old).createAccount(
      name: 'Existing',
      type: TrackedAccountType.cash,
      openingBalanceMinor: 12345,
    );
    old.close();
    final upgraded = openAppDatabase(path: path, keyHex: testKey);
    try {
      final current = Ledger(upgraded);
      expect(current.balanceOf(wallet), 12345);
      expect(current.serviceNotices.all(), isEmpty);
      expect(
        File(migrationBackupPath(path, appMigrations.length)).existsSync(),
        isTrue,
      );
      expect(current.integrityProblems(), isEmpty);
    } finally {
      upgraded.close();
    }
  });

  group('capture', () {
    late _Messages source;
    late MessageWatcher watcher;
    setUp(() {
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
    });

    test('reads active notices once without settling payments', () async {
      source.serviceShowing = [notice(), notice()];
      await watcher.check();
      await watcher.check();
      expect(ledger.serviceNotices.all(), hasLength(1));
      expect(ledger.activities(), isEmpty);
      expect(payments.settledByMessage.value, 0);
      expect(source.acknowledged, hasLength(4));
    });

    test(
      'acknowledgement failures retry without creating duplicate notices',
      () async {
        source.serviceShowing = [notice()];
        source.failsAcknowledgement = true;
        await watcher.check();
        expect(ledger.serviceNotices.unreadCount, 1);
        expect(source.acknowledged, isEmpty);
        source.failsAcknowledgement = false;
        await watcher.check();
        expect(ledger.serviceNotices.all(), hasLength(1));
        expect(source.acknowledged, hasLength(1));
      },
    );

    test(
      'notices are acknowledged only after the database accepts them',
      () async {
        database.db.execute(
          "CREATE TRIGGER reject_notice BEFORE INSERT ON service_notices BEGIN SELECT RAISE(ABORT, 'storage unavailable'); END",
        );
        source.serviceShowing = [notice()];
        await watcher.check();
        expect(source.acknowledged, isEmpty);
        expect(ledger.serviceNotices.all(), isEmpty);
        database.db.execute('DROP TRIGGER reject_notice');
        await watcher.check();
        expect(source.acknowledged, hasLength(1));
        expect(ledger.serviceNotices.unreadCount, 1);
      },
    );

    test(
      'live notices use their own stream, never the transaction parser',
      () async {
        final wallet = ledger.createAccount(
          name: 'Wallet',
          type: TrackedAccountType.mobileWallet,
          institution: 'MTN MoMo',
          fundingProvider: 'MTN MoMo',
          openingBalanceMinor: 20000,
        );
        watcher.start();
        source.notices.add(
          notice(
            body: 'You have received 100 RWF from TEST (***123) at 2026-11-09 16:00:00. FT Id: 90000001',
          ),
        );
        await Future<void>.delayed(Duration.zero);
        expect(ledger.balanceOf(wallet), 20000);
        expect(ledger.serviceNotices.all(), hasLength(1));
        source.transactions.add(
          'You have received 100 RWF from TEST (***123) at 2026-11-09 16:00:00. FT Id: 90000001',
        );
        await Future<void>.delayed(Duration.zero);
        expect(ledger.balanceOf(wallet), 20100);
        expect(ledger.serviceNotices.all(), hasLength(1));
      },
    );

    test(
      'a failure reading transaction notifications does not lose notices',
      () async {
        source.failsTransactions = true;
        source.serviceShowing = [notice()];
        await watcher.check();
        expect(ledger.serviceNotices.unreadCount, 1);
      },
    );

    test('a notice read failure does not lose transaction messages', () async {
      final wallet = ledger.createAccount(
        name: 'Wallet',
        type: TrackedAccountType.mobileWallet,
        institution: 'MTN MoMo',
        fundingProvider: 'MTN MoMo',
        openingBalanceMinor: 20000,
      );
      source.failsNotices = true;
      source.showing = [
        'You have received 100 RWF from TEST (***123) at 2026-11-09 16:00:00. FT Id: 90000001',
      ];
      await watcher.check();
      expect(ledger.balanceOf(wallet), 20100);
    });

    test(
      'a pending notification read is ignored after the watcher stops',
      () async {
        source.pending = Completer<List<ServiceNoticeMessage>>();
        final checking = watcher.check();
        await Future<void>.delayed(Duration.zero);
        watcher.stop();
        source.pending!.complete([notice()]);
        await checking;
        expect(ledger.serviceNotices.all(), isEmpty);
      },
    );
  });
}
