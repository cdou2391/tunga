import 'dart:async';

import 'package:tunga/places/place_reader.dart';

/// Gives a set place, and answers permission requests as told.
class FakePlaceReader implements PlaceReader {
  FakePlaceReader({this.place, this.granted = PlaceAccess.precise});

  Place? place;

  /// What asking gives, and then what access is.
  PlaceAccess granted;
  PlaceAccess? current;

  /// When set, the next reading waits for it.
  Completer<Place?>? next;
  Object? error;
  int reads = 0;
  int asks = 0;

  @override
  Future<PlaceAccess> access() async => current ?? PlaceAccess.denied;

  @override
  Future<PlaceAccess> ask() async {
    asks++;
    current = granted;
    return granted;
  }

  @override
  Future<Place?> read({
    Duration maxAge = const Duration(minutes: 2),
    Duration timeout = const Duration(seconds: 10),
  }) async {
    reads++;
    final waiting = next;
    next = null;
    if (waiting != null) return waiting.future;
    final failure = error;
    if (failure != null) throw failure;
    return place;
  }

  /// Whether the phone can name places.
  bool namer = true;

  /// Names by coordinates, as "latitude,longitude"; a place not here has no
  /// name. When [offline], every lookup fails.
  Map<String, String> names = {};
  bool offline = false;
  final List<(double, double)> lookups = [];

  @override
  Future<bool> canName() async => namer;

  @override
  Future<String?> nameOf(double latitude, double longitude) async {
    lookups.add((latitude, longitude));
    if (offline) return null;
    return names['$latitude,$longitude'] ?? '';
  }
}
