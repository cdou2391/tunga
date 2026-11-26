import 'dart:math' as math;

import 'package:sqlite3/sqlite3.dart';
import 'package:uuid/uuid.dart';

import 'place_reader.dart';

/// A merchant paid near where the phone is now.
class NearbyMerchant {
  const NearbyMerchant({
    required this.code,
    required this.distanceM,
    required this.payments,
    this.name,
  });

  final String code;

  /// The saved beneficiary's name, when the code is saved.
  final String? name;

  /// From here to the nearest place it was paid.
  final double distanceM;

  /// Places recorded for it, which is how often it was paid with one.
  final int payments;
}

/// One place a merchant was paid.
class MerchantPlace {
  const MerchantPlace({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
    required this.recordedAt,
  });

  final double latitude;
  final double longitude;
  final double accuracyM;
  final DateTime recordedAt;
}

/// A merchant with the places it was paid, newest first.
class PlacedMerchant {
  const PlacedMerchant({required this.code, required this.places, this.name});

  final String code;

  /// The saved beneficiary's name, when the code is saved.
  final String? name;

  final List<MerchantPlace> places;
}

/// Where the person paid merchants, kept on the phone, and whether tunga
/// records it. Readings are taken only while paying a merchant or opening Pay.
class MerchantPlaces {
  MerchantPlaces(this._db, {DateTime Function()? now, String Function()? newId})
    : _now = now ?? DateTime.now,
      _newId = newId ?? const Uuid().v7;

  final Database _db;
  final DateTime Function() _now;
  final String Function() _newId;

  /// A reading less accurate than this isn't kept.
  static const double maxAccuracyM = 100;

  /// How far a merchant can be and still count as here, beyond the reading's
  /// own accuracy.
  static const double nearM = 75;

  /// Places kept for each merchant; the oldest go first.
  static const int perMerchant = 10;

  /// Merchant payments after a "Not now" before asking again.
  static const int askAgainAfter = 5;

  static const String _onKey = 'places.on';
  static const String _askAfterKey = 'places.ask_after';
  static const String _declinedKey = 'places.declined';

  // ---------------------------------------------------------------- Settings

  bool get isOn => _setting(_onKey) == '1';

  /// Turning it on also answers the offer. Turning it off keeps the places
  /// until they're forgotten.
  void setOn(bool on) {
    _set(_onKey, on ? '1' : '0');
    if (on) closeOffer();
  }

  /// The offer is answered and isn't made again.
  void closeOffer() => _set(_declinedKey, 'never');

  /// Whether to offer recording places before this merchant payment: never
  /// once answered, and after a "Not now", only five merchant payments later.
  bool get shouldOffer {
    if (isOn || _setting(_declinedKey) != null && !_mayAskAgain) return false;
    final askAfter = int.tryParse(_setting(_askAfterKey) ?? '') ?? 0;
    return _merchantPayments() >= askAfter;
  }

  bool get _mayAskAgain => _setting(_declinedKey) == 'once';

  /// "Not now": asked once more, five merchant payments later, then never.
  void declineOffer() {
    if (_setting(_declinedKey) == null) {
      _set(_declinedKey, 'once');
      _set(_askAfterKey, '${_merchantPayments() + askAgainAfter}');
    } else {
      _set(_declinedKey, 'never');
    }
  }

  int _merchantPayments() =>
      _db
              .select(
                "SELECT count(*) AS n FROM payment_intents "
                "WHERE destination_kind = 'MERCHANT_CODE'",
              )
              .first['n']
          as int;

  String? _setting(String key) =>
      _db.select('SELECT value FROM app_settings WHERE key = ?', [
            key,
          ]).firstOrNull?['value']
          as String?;

  void _set(String key, String value) => _db.execute(
    'INSERT INTO app_settings (key, value) VALUES (?, ?) '
    'ON CONFLICT (key) DO UPDATE SET value = excluded.value',
    [key, value],
  );

  // ------------------------------------------------------------------ Places

  /// Whether [place] is good enough to keep.
  static bool isUsable(Place place) =>
      place.accuracyM <= maxAccuracyM &&
      place.latitude.abs() <= 90 &&
      place.longitude.abs() <= 180;

  /// Holds [place] on a payment until it's posted. A later reading for the
  /// same payment, such as on a retry, replaces it.
  void hold(String intentId, Place place) => _db.execute(
    'UPDATE payment_intents SET place_latitude = ?, place_longitude = ?, '
    'place_accuracy_m = ? WHERE id = ?',
    [
      _round(place.latitude),
      _round(place.longitude),
      place.accuracyM,
      intentId,
    ],
  );

  /// Makes a posted merchant payment's held reading a place, once.
  void keep(String intentId) {
    final row = _db
        .select(
          '''
      SELECT destination_identifier, place_latitude, place_longitude,
             place_accuracy_m
      FROM payment_intents
      WHERE id = ? AND destination_kind = 'MERCHANT_CODE'
        AND place_latitude IS NOT NULL
      ''',
          [intentId],
        )
        .firstOrNull;
    if (row == null) return;
    final code = row['destination_identifier'] as String;
    _db.execute(
      'INSERT OR IGNORE INTO merchant_places (id, merchant_code, latitude, '
      'longitude, accuracy_m, payment_intent_id, recorded_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?)',
      [
        _newId(),
        code,
        row['place_latitude'],
        row['place_longitude'],
        row['place_accuracy_m'],
        intentId,
        _now().toUtc().toIso8601String(),
      ],
    );
    _db.execute(
      '''
      DELETE FROM merchant_places WHERE merchant_code = ? AND id NOT IN (
        SELECT id FROM merchant_places WHERE merchant_code = ?
        ORDER BY recorded_at DESC, id DESC LIMIT ?)
      ''',
      [code, code, perMerchant],
    );
  }

  /// A payment that turned out not to happen leaves no place.
  void unkeep(String intentId) => _db.execute(
    'DELETE FROM merchant_places WHERE payment_intent_id = ?',
    [intentId],
  );

  int get count =>
      _db.select('SELECT count(*) AS n FROM merchant_places').first['n'] as int;

  /// Deletes every place, and the readings payments still hold.
  void forget() {
    _db.execute('DELETE FROM merchant_places');
    _db.execute(
      'UPDATE payment_intents SET place_latitude = NULL, '
      'place_longitude = NULL, place_accuracy_m = NULL '
      'WHERE place_latitude IS NOT NULL',
    );
  }

  /// Every merchant with places, the most recently paid first.
  List<PlacedMerchant> merchants() {
    final rows = _db.select('''
      SELECT p.merchant_code, p.latitude, p.longitude, p.accuracy_m,
             p.recorded_at,
             (SELECT b.display_name FROM beneficiary_destinations d
              JOIN beneficiaries b ON b.id = d.beneficiary_id
              WHERE d.kind = 'MERCHANT_CODE' AND d.identifier = p.merchant_code
                AND d.archived_at IS NULL AND b.archived_at IS NULL
              LIMIT 1) AS name
      FROM merchant_places p
      ORDER BY p.recorded_at DESC, p.id DESC
      ''');
    final byCode = <String, List<MerchantPlace>>{};
    final names = <String, String?>{};
    for (final row in rows) {
      final code = row['merchant_code'] as String;
      names[code] = row['name'] as String?;
      (byCode[code] ??= []).add(
        MerchantPlace(
          latitude: row['latitude'] as double,
          longitude: row['longitude'] as double,
          accuracyM: row['accuracy_m'] as double,
          recordedAt: DateTime.parse(row['recorded_at'] as String),
        ),
      );
    }
    return [
      for (final MapEntry(key: code, value: places) in byCode.entries)
        PlacedMerchant(code: code, name: names[code], places: places),
    ];
  }

  /// Where any of the merchants with [codes] was last paid, if anywhere.
  MerchantPlace? latestFor(Iterable<String> codes) {
    final list = codes.toList();
    if (list.isEmpty) return null;
    final row = _db
        .select(
          'SELECT latitude, longitude, accuracy_m, recorded_at '
          'FROM merchant_places '
          'WHERE merchant_code IN (${List.filled(list.length, '?').join(', ')}) '
          'ORDER BY recorded_at DESC, id DESC LIMIT 1',
          list,
        )
        .firstOrNull;
    if (row == null) return null;
    return MerchantPlace(
      latitude: row['latitude'] as double,
      longitude: row['longitude'] as double,
      accuracyM: row['accuracy_m'] as double,
      recordedAt: DateTime.parse(row['recorded_at'] as String),
    );
  }

  /// Deletes one merchant's places, and the readings its payments still hold.
  void forgetMerchant(String code) {
    _db.execute('DELETE FROM merchant_places WHERE merchant_code = ?', [code]);
    _db.execute(
      'UPDATE payment_intents SET place_latitude = NULL, '
      'place_longitude = NULL, place_accuracy_m = NULL '
      "WHERE destination_kind = 'MERCHANT_CODE' "
      'AND destination_identifier = ? AND place_latitude IS NOT NULL',
      [code],
    );
  }

  /// Up to [limit] merchants paid near [here]: nearest first, then the most
  /// paid.
  List<NearbyMerchant> near(Place here, {int limit = 3}) {
    if (!isUsable(here)) return const [];
    // A rough box first, so only places close by are measured.
    final reach = nearM + here.accuracyM;
    final latitudeSpan = reach / 111320;
    final longitudeSpan =
        reach / (111320 * math.cos(here.latitude * math.pi / 180)).abs();
    final rows = _db.select(
      '''
      SELECT p.merchant_code, p.latitude, p.longitude,
             (SELECT b.display_name FROM beneficiary_destinations d
              JOIN beneficiaries b ON b.id = d.beneficiary_id
              WHERE d.kind = 'MERCHANT_CODE' AND d.identifier = p.merchant_code
                AND d.archived_at IS NULL AND b.archived_at IS NULL
              LIMIT 1) AS name
      FROM merchant_places p
      WHERE p.latitude BETWEEN ? AND ? AND p.longitude BETWEEN ? AND ?
      ''',
      [
        here.latitude - latitudeSpan,
        here.latitude + latitudeSpan,
        here.longitude - longitudeSpan,
        here.longitude + longitudeSpan,
      ],
    );
    final nearest = <String, double>{};
    final names = <String, String?>{};
    for (final row in rows) {
      final code = row['merchant_code'] as String;
      final distance = distanceM(
        here.latitude,
        here.longitude,
        row['latitude'] as double,
        row['longitude'] as double,
      );
      if (distance > reach) continue;
      names[code] = row['name'] as String?;
      if (distance < (nearest[code] ?? double.infinity)) {
        nearest[code] = distance;
      }
    }
    if (nearest.isEmpty) return const [];
    final counts = {
      for (final row in _db.select(
        'SELECT merchant_code, count(*) AS n FROM merchant_places '
        'WHERE merchant_code IN (${List.filled(nearest.length, '?').join(', ')}) '
        'GROUP BY merchant_code',
        nearest.keys.toList(),
      ))
        row['merchant_code'] as String: row['n'] as int,
    };
    final merchants = [
      for (final MapEntry(key: code, value: distance) in nearest.entries)
        NearbyMerchant(
          code: code,
          name: names[code],
          distanceM: distance,
          payments: counts[code] ?? 0,
        ),
    ];
    merchants.sort((a, b) {
      // Within a few metres, readings can't tell them apart: the most paid wins.
      final byDistance = (a.distanceM / 10).floor().compareTo(
        (b.distanceM / 10).floor(),
      );
      if (byDistance != 0) return byDistance;
      final byPayments = b.payments.compareTo(a.payments);
      return byPayments != 0 ? byPayments : a.code.compareTo(b.code);
    });
    return merchants.take(limit).toList();
  }

  /// About a metre.
  static double _round(double degrees) =>
      (degrees * 100000).roundToDouble() / 100000;

  /// The distance in metres between two points, along the Earth's surface.
  static double distanceM(
    double latitude1,
    double longitude1,
    double latitude2,
    double longitude2,
  ) {
    const earthRadiusM = 6371000.0;
    double radians(double degrees) => degrees * math.pi / 180;
    final dLatitude = radians(latitude2 - latitude1);
    final dLongitude = radians(longitude2 - longitude1);
    final a =
        math.pow(math.sin(dLatitude / 2), 2) +
        math.cos(radians(latitude1)) *
            math.cos(radians(latitude2)) *
            math.pow(math.sin(dLongitude / 2), 2);
    return 2 * earthRadiusM * math.asin(math.sqrt(a));
  }
}
