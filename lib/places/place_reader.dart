import 'package:flutter/services.dart';

/// Where the phone was, as one location reading.
class Place {
  const Place({
    required this.latitude,
    required this.longitude,
    required this.accuracyM,
  });

  final double latitude;
  final double longitude;

  /// How far off it may be, in metres.
  final double accuracyM;
}

/// What Ranga may read.
enum PlaceAccess {
  /// Precise location: places can be recorded.
  precise,

  /// Only approximate location, too rough for merchants.
  approximate,

  denied,

  /// Android won't ask again; only app settings can change it.
  blocked,
}

/// Reads where the phone is, once, while Ranga is open.
abstract interface class PlaceReader {
  Future<PlaceAccess> access();

  /// Asks Android for precise location.
  Future<PlaceAccess> ask();

  /// A reading no older than [maxAge], or a new one within [timeout]. Null when
  /// there's none, or location isn't allowed or is off.
  Future<Place?> read({
    Duration maxAge = const Duration(minutes: 2),
    Duration timeout = const Duration(seconds: 10),
  });
}

/// Android's own location service, with the foreground permission only.
class AndroidPlaceReader implements PlaceReader {
  const AndroidPlaceReader();

  static const _channel = MethodChannel('tech.corecrest.ranga/places');

  static PlaceAccess _accessFrom(String? wire) => switch (wire) {
    'precise' => PlaceAccess.precise,
    'approximate' => PlaceAccess.approximate,
    'blocked' => PlaceAccess.blocked,
    _ => PlaceAccess.denied,
  };

  @override
  Future<PlaceAccess> access() async =>
      _accessFrom(await _channel.invokeMethod<String>('access'));

  @override
  Future<PlaceAccess> ask() async =>
      _accessFrom(await _channel.invokeMethod<String>('ask'));

  @override
  Future<Place?> read({
    Duration maxAge = const Duration(minutes: 2),
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final reading = await _channel.invokeMapMethod<String, Object?>('read', {
      'maxAgeMs': maxAge.inMilliseconds,
      'timeoutMs': timeout.inMilliseconds,
    });
    final latitude = reading?['latitude'];
    final longitude = reading?['longitude'];
    final accuracy = reading?['accuracyM'];
    if (latitude is! num || longitude is! num || accuracy is! num) return null;
    return Place(
      latitude: latitude.toDouble(),
      longitude: longitude.toDouble(),
      accuracyM: accuracy.toDouble(),
    );
  }
}
