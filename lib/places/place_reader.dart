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

/// What tunga may read.
enum PlaceAccess {
  /// Precise location: places can be recorded.
  precise,

  /// Only approximate location, too rough for merchants.
  approximate,

  denied,

  /// Android won't ask again; only app settings can change it.
  blocked,
}

/// Reads where the phone is, once, while tunga is open.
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

  /// Whether the phone can name places: it needs a map service, such as
  /// Google's.
  Future<bool> canName();

  /// A short name for where [latitude], [longitude] is, from the phone's map
  /// service, which is sent the coordinates. Empty when it has none; null when
  /// the lookup failed, such as with no connection.
  Future<String?> nameOf(double latitude, double longitude);
}

/// A short name from an address's parts: the place or street, then the area,
/// such as "KG 7 Ave, Kimihurura". Plus codes and bare house numbers are left
/// out. Empty when nothing is usable.
String placeLabel(Map<String, String> parts) {
  String? usable(String? text) {
    final trimmed = text?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    // A plus code, such as "XQ2C+4F", or a house number.
    if (RegExp(r'^[0-9A-Z]{2,8}\+[0-9A-Z]{0,3}$').hasMatch(trimmed)) {
      return null;
    }
    if (RegExp(r'^\d+[A-Za-z]?$').hasMatch(trimmed)) return null;
    return trimmed;
  }

  final area =
      usable(parts['area']) ??
      usable(parts['town']) ??
      usable(parts['district']) ??
      usable(parts['province']);
  final street = usable(parts['street']);
  final feature = usable(parts['feature']);
  // The feature is often the area again.
  final place = feature != null && feature != area ? feature : street;
  return [place, area].nonNulls.toSet().join(', ');
}

/// Android's own location service, with the foreground permission only.
class AndroidPlaceReader implements PlaceReader {
  const AndroidPlaceReader();

  static const _channel = MethodChannel('tech.corecrest.tunga/places');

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

  @override
  Future<bool> canName() async =>
      await _channel.invokeMethod<bool>('canName') ?? false;

  @override
  Future<String?> nameOf(double latitude, double longitude) async {
    final parts = await _channel.invokeMapMethod<String, String>('name', {
      'latitude': latitude,
      'longitude': longitude,
    });
    return parts == null ? null : placeLabel(parts);
  }
}
