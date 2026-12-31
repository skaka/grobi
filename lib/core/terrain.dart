import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';

import 'horizon.dart';

/// حساب الأفق من بلاطات التضاريس العامة (Terrain Tiles بصيغة Terrarium): صور PNG
/// ‏256×256 بإسقاط مركاتور، ولون كل نقطة ارتفاعُها بالمتر.

/// بلاطة واحدة من الخريطة.
typedef TileId = ({int z, int x, int y});

/// ارتفاعات بلاطة (256×256، صفّاً صفّاً من الشمال). يرمي إن لم تكن محفوظة.
typedef TileLoader = Float32List Function(TileId tile);

const int _tileSize = 256;
const double _earthRadius = 6371000;
const double _rad = math.pi / 180;

/// أبعد ما يُفحص: أفق البحر من قمة 3000 م على نحو 210 كم.
const double _farthest = 250000;

/// ارتفاع العين فوق الأرض أو أرضية الطابق.
const double _eyeHeight = 1.7;

/// التفاصيل حيث تؤثّر: ~9 م للنقطة قرب الراصد (دقّة المصدر نفسه ~30 م)، ثم ~35 م،
/// ثم ~140 م للبعيد.
int _zoomAt(double distance) => distance < 3000
    ? 14
    : distance < 15000
        ? 12
        : 10;

/// أبعاد نقاط الفحص: كل 1% من البعد (10 أمتار على الأقل) كي لا تفلت قمّة بينها.
final List<double> _distances = () {
  final list = <double>[];
  for (var d = 30.0; d < _farthest; d += math.max(10, d * 0.01)) {
    list.add(d);
  }
  return list;
}();

/// النقطة على بعد [distance] متراً من ([lat]، [lon]) باتجاه [bearing] من الشمال.
(double, double) pointAt(
    double lat, double lon, double bearing, double distance) {
  final p = lat * _rad, b = bearing * _rad, s = distance / _earthRadius;
  final sinP2 =
      math.sin(p) * math.cos(s) + math.cos(p) * math.sin(s) * math.cos(b);
  final l2 = math.atan2(math.sin(b) * math.sin(s) * math.cos(p),
      math.cos(s) - math.sin(p) * sinP2);
  return (math.asin(sinP2) / _rad, lon + l2 / _rad);
}

/// موضع نقطة بين مراكز نقاط الخريطة عند التكبير [z].
(double, double) _pixel(int z, double lat, double lon) {
  final size = (1 << z) * _tileSize;
  final s = math.sin(lat * _rad);
  return (
    (lon + 180) / 360 * size - 0.5,
    (0.5 - math.log((1 + s) / (1 - s)) / (4 * math.pi)) * size - 0.5,
  );
}

TileId _tileOf(int z, int px, int py) =>
    (z: z, x: (px ~/ _tileSize) % (1 << z), y: py ~/ _tileSize);

/// كل البلاطات اللازمة لحساب الأفق عند ([lat]، [lon])، وعند أي مكان حوله حتى [margin]
/// متراً: يُعاد الحساب بعد الانتقال القريب بلا إنترنت.
Set<TileId> tilesFor(double lat, double lon, {double margin = 0}) {
  final tiles = <TileId>{};
  void add(int z, double la, double lo) {
    final (x, y) = _pixel(z, la, lo);
    final px = x.floor(), py = y.floor();
    tiles
      ..add(_tileOf(z, px, py))
      ..add(_tileOf(z, px + 1, py))
      ..add(_tileOf(z, px, py + 1))
      ..add(_tileOf(z, px + 1, py + 1));
  }

  final origins = [
    (lat, lon),
    if (margin > 0)
      for (var b = 0; b < 360; b += 45) pointAt(lat, lon, b.toDouble(), margin),
  ];
  for (final (la, lo) in origins) {
    add(_zoomAt(0), la, lo);
    for (final bearing in yearBearings(la)) {
      for (final d in _distances) {
        for (final azimuth in [bearing, 360 - bearing]) {
          final (la2, lo2) = pointAt(la, lo, azimuth, d);
          add(_zoomAt(d), la2, lo2);
        }
      }
    }
  }
  return tiles;
}

/// يحسب الأفق عند ([lat]، [lon]) من بلاطات [load]. [uncertainty] = خطأ الموقع بالمتر:
/// إن غيّر النتيجةَ أكثر من دقيقة فالمكان قرب حافة ([HorizonProfile.steady] = false).
HorizonProfile computeHorizon(double lat, double lon, TileLoader load,
    {ObserverHeight height = ObserverHeight.ground, double uncertainty = 0}) {
  final terrain = _Terrain(load);
  final profile = terrain.profile(lat, lon, height);
  final steady = uncertainty == 0 ||
      [0.0, 90.0, 180.0, 270.0].every((bearing) {
        final (la, lo) = pointAt(lat, lon, bearing, uncertainty);
        return _agree(profile, terrain.profile(la, lo, height));
      });
  return HorizonProfile(
    latitude: lat,
    longitude: lon,
    height: height,
    steady: steady,
    firstBearing: profile.firstBearing,
    sunriseDips: profile.sunriseDips,
    sunsetDips: profile.sunsetDips,
  );
}

/// أعلى أرض ضمن [radius] متراً. مرجع متحفّظ لارتفاع المستخدم فوق الأرض: قرب منحدر قد
/// تكون الخريطة تحته بعشرات الأمتار لخطأ يسير في المكان، فيبدو كأنه في برج.
double highestGround(double lat, double lon, double radius, TileLoader load) {
  final terrain = _Terrain(load);
  double at(double la, double lo) => terrain._heightAt(_zoomAt(0), la, lo);
  var highest = at(lat, lon);
  for (final distance in [radius / 2, radius]) {
    for (var bearing = 0; bearing < 360; bearing += 45) {
      final (la, lo) = pointAt(lat, lon, bearing.toDouble(), distance);
      highest = math.max(highest, at(la, lo));
    }
  }
  return highest;
}

/// هل يتّفق الأفقان ضمن دقيقة على مدار السنة؟
bool _agree(HorizonProfile a, HorizonProfile b) {
  for (var declination = -23.4; declination <= 23.4; declination += 3.9) {
    for (final (x, y) in [
      (a.sunriseDips, b.sunriseDips),
      (a.sunsetDips, b.sunsetDips),
    ]) {
      final difference =
          a.shiftMinutes(x, declination) - b.shiftMinutes(y, declination);
      if (difference.abs() > 1) return false;
    }
  }
  return true;
}

class _Terrain {
  final TileLoader _load;
  final Map<TileId, Float32List> _tiles = {};

  _Terrain(this._load);

  HorizonProfile profile(double lat, double lon, ObserverHeight height) {
    final eye = _heightAt(_zoomAt(0), lat, lon) + _eyeHeight + height.meters;
    final bearings = yearBearings(lat);
    return HorizonProfile(
      latitude: lat,
      longitude: lon,
      height: height,
      firstBearing: bearings.first,
      sunriseDips: [for (final b in bearings) _dip(lat, lon, b, eye)],
      sunsetDips: [for (final b in bearings) _dip(lat, lon, 360 - b, eye)],
    );
  }

  /// انخفاض الشمس الذي تختفي عنده خلف أعلى نقطة في الاتجاه [azimuth].
  double _dip(double lat, double lon, double azimuth, double eye) {
    const bend = (1 - terrestrialRefraction) / (2 * _earthRadius);
    var highest = double.negativeInfinity;
    for (final d in _distances) {
      final (la, lo) = pointAt(lat, lon, azimuth, d);
      final slope = (_heightAt(_zoomAt(d), la, lo) - eye) / d - d * bend;
      if (slope >= 0) return 0; // أفق أعلى من الراصد: لا تصحيح
      highest = math.max(highest, slope);
    }
    // الشعاع ينحني على امتداده كلّه، فالشمس الحقيقية أخفض ممّا تبدو.
    return -math.atan(highest) / _rad / (1 - terrestrialRefraction);
  }

  double _heightAt(int z, double lat, double lon) {
    final (x, y) = _pixel(z, lat, lon);
    final px = x.floor(), py = y.floor();
    final fx = x - px, fy = y - py;
    return (_height(z, px, py) * (1 - fx) + _height(z, px + 1, py) * fx) *
            (1 - fy) +
        (_height(z, px, py + 1) * (1 - fx) +
                _height(z, px + 1, py + 1) * fx) *
            fy;
  }

  double _height(int z, int px, int py) {
    final id = _tileOf(z, px, py);
    final tile = _tiles[id] ??= _load(id);
    return tile[(py % _tileSize) * _tileSize + px % _tileSize];
  }
}

/// يفكّ صورة Terrarium إلى ارتفاعات. أعماق البحار تصير 0 (سطح الماء هو الأفق).
Float32List decodeTerrarium(Uint8List png) {
  const signature = [137, 80, 78, 71, 13, 10, 26, 10];
  for (var i = 0; i < signature.length; i++) {
    if (png.length <= i || png[i] != signature[i]) {
      throw const FormatException('ليست صورة PNG');
    }
  }
  final view = ByteData.sublistView(png);
  final packed = BytesBuilder(copy: false);
  var channels = 0;
  for (var at = 8; at + 12 <= png.length;) {
    final length = view.getUint32(at);
    final type = String.fromCharCodes(png, at + 4, at + 8);
    final body = at + 8;
    if (body + length + 4 > png.length) {
      throw const FormatException('صورة ناقصة');
    }
    if (type == 'IHDR') {
      channels = switch (png[body + 9]) { 2 => 3, 6 => 4, _ => 0 };
      if (view.getUint32(body) != _tileSize ||
          view.getUint32(body + 4) != _tileSize ||
          png[body + 8] != 8 ||
          png[body + 12] != 0 ||
          channels == 0) {
        throw const FormatException('صيغة PNG غير متوقّعة');
      }
    } else if (type == 'IDAT') {
      packed.add(Uint8List.sublistView(png, body, body + length));
    }
    at = body + length + 4;
  }

  final stride = _tileSize * channels;
  final raw = zlib.decode(packed.takeBytes());
  if (channels == 0 || raw.length != (stride + 1) * _tileSize) {
    throw const FormatException('صورة ناقصة');
  }
  final heights = Float32List(_tileSize * _tileSize);
  var previous = Uint8List(stride), row = Uint8List(stride);
  for (var y = 0; y < _tileSize; y++) {
    final start = y * (stride + 1);
    final filter = raw[start];
    for (var i = 0; i < stride; i++) {
      final left = i >= channels ? row[i - channels] : 0;
      final up = previous[i];
      final upLeft = i >= channels ? previous[i - channels] : 0;
      row[i] = raw[start + 1 + i] +
          switch (filter) {
            0 => 0,
            1 => left,
            2 => up,
            3 => (left + up) >> 1,
            4 => _paeth(left, up, upLeft),
            _ => throw const FormatException('مرشّح PNG غير معروف'),
          };
    }
    for (var x = 0; x < _tileSize; x++) {
      final i = x * channels;
      final meters = row[i] * 256 + row[i + 1] + row[i + 2] / 256 - 32768;
      heights[y * _tileSize + x] = math.max(0, meters);
    }
    (previous, row) = (row, previous);
  }
  return heights;
}

int _paeth(int left, int up, int upLeft) {
  final p = left + up - upLeft;
  final a = (p - left).abs(), b = (p - up).abs(), c = (p - upLeft).abs();
  return a <= b && a <= c
      ? left
      : b <= c
          ? up
          : upLeft;
}
