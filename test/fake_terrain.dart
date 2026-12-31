import 'dart:async';

import 'package:timer_grobi/core/horizon.dart';
import 'package:timer_grobi/services/terrain_store.dart';

import 'helpers.dart';

/// مخزن بلا ملفات: الخرائط «محفوظة» ضمن [covered] درجة من آخر تحميل.
class FakeTerrain extends TerrainStore {
  double? center;
  bool online = true;
  bool steady = true;
  double dip = 1.2;
  int downloads = 0;
  final asked = <(double lat, int floor, double uncertainty)>[];
  Completer<void>? gate;

  @override
  Future<HorizonProfile?> savedHorizon(double lat, double lon,
      {int floor = 0, double uncertainty = 0}) async {
    asked.add((lat, floor, uncertainty));
    await gate?.future;
    final c = center;
    return c == null || (lat - c).abs() > 0.03
        ? null
        : evenHorizon(lat, lon, sunset: dip, floor: floor, steady: steady);
  }

  @override
  Future<void> download(double lat, double lon,
      {void Function(double fraction)? onProgress}) async {
    if (!online) throw Exception('لا شبكة');
    downloads++;
    onProgress?.call(1);
    center = lat;
  }
}
