import 'dart:io';
import 'dart:isolate';

import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../core/horizon.dart';
import '../core/terrain.dart';
import '../models/location_data.dart';

/// خرائط التضاريس المحفوظة على الجهاز: تُحمَّل مرة لكل منطقة بطلب المستخدم، ثم يُحسب
/// الأفق منها بلا إنترنت. الخادم عام (Terrain Tiles على AWS)، والمطلوب منه مربّعات
/// خريطة لا إحداثيات.
class TerrainStore {
  static const _source =
      'https://s3.amazonaws.com/elevation-tiles-prod/terrarium';
  static const _connections = 8;

  /// فوقه تُحذف خرائط المناطق الأخرى (المنطقة 6–15 م.ب).
  static const _maxBytes = 60 * 1000 * 1000;

  final http.Client Function() _client;
  final Future<Directory> Function() _root;

  TerrainStore({
    http.Client Function()? client,
    Future<Directory> Function()? root,
  })  : _client = client ?? http.Client.new,
        _root = root ?? getApplicationSupportDirectory;

  Future<Directory> _directory() async =>
      Directory('${(await _root()).path}/terrain').create(recursive: true);

  static File _file(String directory, TileId t) =>
      File('$directory/${t.z}_${t.x}_${t.y}.png');

  /// الأفق من الخرائط المحفوظة، أو null إن نقصت خريطة. انظر [computeHorizon].
  Future<HorizonProfile?> savedHorizon(double lat, double lon,
      {ObserverHeight height = ObserverHeight.ground,
      double uncertainty = 0}) async {
    final directory = (await _directory()).path;
    return Isolate.run(() => _fromSaved(
        directory,
        (load) => computeHorizon(lat, lon, load,
            height: height, uncertainty: uncertainty)));
  }

  /// أعلى أرض حول المكان من الخرائط المحفوظة، أو null. انظر [highestGround].
  Future<double?> savedGround(double lat, double lon, double radius) async {
    final directory = (await _directory()).path;
    return Isolate.run(() => _fromSaved(
        directory, (load) => highestGround(lat, lon, radius, load)));
  }

  static T? _fromSaved<T>(String directory, T Function(TileLoader load) use) {
    late File file;
    try {
      return use((tile) {
        file = _file(directory, tile);
        return decodeTerrarium(file.readAsBytesSync());
      });
    } on FileSystemException {
      return null;
    } on FormatException {
      file.deleteSync(); // ملف تالف: يُحمَّل من جديد
      return null;
    }
  }

  /// يحمّل ما ينقص لحساب الأفق عند ([lat]، [lon]) وحوله حتى [kRefreshDistanceMeters].
  /// يرمي عند الفشل؛ وما اكتمل يبقى محفوظاً فلا يُعاد تحميله.
  Future<void> download(double lat, double lon,
      {void Function(double fraction)? onProgress}) async {
    final directory = (await _directory()).path;
    final (all, missing) = await _plan(directory, lat, lon);
    final total = missing.length;
    var done = 0;
    final client = _client();
    Future<void> worker() async {
      while (missing.isNotEmpty) {
        final tile = missing.removeLast();
        try {
          await _fetch(client, directory, tile);
        } catch (_) {
          missing.clear(); // يوقف بقية العمّال
          rethrow;
        }
        onProgress?.call(++done / total);
      }
    }

    try {
      await Future.wait([for (var i = 0; i < _connections; i++) worker()]);
    } finally {
      client.close();
    }
    await _prune(directory, all);
  }

  /// بلاطات المنطقة، والناقص منها. في دالة مستقلّة: ما يُرسل إلى خيط الحساب يحمل معه
  /// كل متغيّرات الدالة التي كُتب فيها، ومؤشّر التقدّم والاتصال لا يُرسلان.
  static Future<(Set<TileId>, List<TileId>)> _plan(
          String directory, double lat, double lon) =>
      Isolate.run(() {
        final tiles = tilesFor(lat, lon, margin: kRefreshDistanceMeters);
        return (
          tiles,
          [
            for (final t in tiles)
              if (!_file(directory, t).existsSync()) t,
          ]
        );
      });

  static Future<void> _fetch(
      http.Client client, String directory, TileId t) async {
    final url = Uri.parse('$_source/${t.z}/${t.x}/${t.y}.png');
    for (var attempt = 1;; attempt++) {
      try {
        final response =
            await client.get(url).timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) {
          throw HttpException('${response.statusCode}', uri: url);
        }
        // باسم مؤقّت ثم إعادة تسمية: لا يبقى ملف ناقص إن أُغلق التطبيق أثناء الكتابة.
        final file = _file(directory, t);
        final part = File('${file.path}.part');
        await part.writeAsBytes(response.bodyBytes, flush: true);
        await part.rename(file.path);
        return;
      } catch (_) {
        if (attempt == 2) rethrow;
      }
    }
  }

  static Future<void> _prune(String directory, Set<TileId> keep) async {
    final files = [
      await for (final f in Directory(directory).list())
        if (f is File) f,
    ];
    var bytes = 0;
    for (final f in files) {
      bytes += await f.length();
    }
    if (bytes <= _maxBytes) return;
    final kept = {for (final t in keep) _file(directory, t).path};
    for (final f in files) {
      if (!kept.contains(f.path)) await f.delete();
    }
  }
}
