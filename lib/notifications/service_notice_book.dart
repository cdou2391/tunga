import 'package:flutter/foundation.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

@immutable
class ServiceNoticeMessage {
  const ServiceNoticeMessage({
    required this.sender,
    required this.body,
    required this.receivedAt,
  });

  final String sender;
  final String body;
  final DateTime receivedAt;

  static ServiceNoticeMessage? fromPlatform(Object? value) {
    if (value is! Map) return null;
    final sender = value['sender'];
    final body = value['body'];
    final at = value['receivedAt'];
    if (sender is! String || body is! String || at is! int || at <= 0) {
      return null;
    }
    try {
      return ServiceNoticeMessage(
        sender: sender,
        body: body,
        receivedAt: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      );
    } on ArgumentError {
      return null;
    }
  }
}

@immutable
class ServiceNotice {
  const ServiceNotice({
    required this.id,
    required this.sender,
    required this.body,
    required this.receivedAt,
    required this.isRead,
  });

  final String id;
  final String sender;
  final String body;
  final DateTime receivedAt;
  final bool isRead;
}

/// Saves service notices in the encrypted app database, never as transactions.
class ServiceNoticeBook extends ChangeNotifier {
  ServiceNoticeBook(this._db, {DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Database _db;
  final DateTime Function() _now;
  static const _uuid = Uuid();

  /// Notification summaries and repeated deliveries can show the same text.
  /// Keep one copy, preserving its original wording and read state.
  bool record(ServiceNoticeMessage message) {
    if (message.sender.trim().toLowerCase() != 'momo') return false;
    final body = message.body.trim();
    if (body.isEmpty) return false;
    final key = body.replaceAll(RegExp(r'\s+'), ' ');
    _db.execute(
      'INSERT OR IGNORE INTO service_notices '
      '(id, sender, body, body_key, received_at) VALUES (?, ?, ?, ?, ?)',
      [
        _uuid.v4(),
        'MoMo',
        body,
        key,
        message.receivedAt.toUtc().toIso8601String(),
      ],
    );
    if (_db.updatedRows == 0) return false;
    notifyListeners();
    return true;
  }

  int get unreadCount =>
      _db
              .select(
                'SELECT COUNT(*) AS count FROM service_notices WHERE read_at IS NULL',
              )
              .single['count']
          as int;

  List<ServiceNotice> all() => _db
      .select(
        'SELECT * FROM service_notices ORDER BY received_at DESC, rowid DESC',
      )
      .map(
        (row) => ServiceNotice(
          id: row['id'] as String,
          sender: row['sender'] as String,
          body: row['body'] as String,
          receivedAt: DateTime.parse(row['received_at'] as String),
          isRead: row['read_at'] != null,
        ),
      )
      .toList();

  void markRead(String id) {
    _db.execute(
      'UPDATE service_notices SET read_at = ? WHERE id = ? AND read_at IS NULL',
      [_now().toUtc().toIso8601String(), id],
    );
    if (_db.updatedRows > 0) notifyListeners();
  }

  void markAllRead() {
    _db.execute(
      'UPDATE service_notices SET read_at = ? WHERE read_at IS NULL',
      [_now().toUtc().toIso8601String()],
    );
    if (_db.updatedRows > 0) notifyListeners();
  }
}
