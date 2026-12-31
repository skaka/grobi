import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:timer_grobi/core/terrain.dart';

/// بلاطات تضاريس مصنوعة من دالة ارتفاع، بدل خرائط حقيقية.
TileLoader terrainOf(double Function(double lat, double lon) height) {
  return (tile) {
    final size = (1 << tile.z) * 256;
    final heights = Float32List(256 * 256);
    for (var y = 0; y < 256; y++) {
      final n = math.pi * (1 - 2 * (tile.y * 256 + y + 0.5) / size);
      final lat =
          math.atan((math.exp(n) - math.exp(-n)) / 2) * 180 / math.pi;
      for (var x = 0; x < 256; x++) {
        final lon = (tile.x * 256 + x + 0.5) / size * 360 - 180;
        heights[y * 256 + x] = height(lat, lon);
      }
    }
    return heights;
  };
}

/// صورة Terrarium (PNG) لبلاطة ارتفاعاتها [height]، بمرشّح PNG لكل صفّ.
Uint8List terrariumPng(double Function(int x, int y) height,
    {int Function(int y)? filterOf, bool alpha = false}) {
  final channels = alpha ? 4 : 3, stride = 256 * channels;
  final raw = BytesBuilder();
  var previous = Uint8List(stride);
  for (var y = 0; y < 256; y++) {
    final row = Uint8List(stride);
    for (var x = 0; x < 256; x++) {
      final v = ((height(x, y) + 32768) * 256).round();
      row[x * channels] = v >> 16;
      row[x * channels + 1] = v >> 8;
      row[x * channels + 2] = v;
      if (alpha) row[x * channels + 3] = 255;
    }
    final filter = filterOf?.call(y) ?? 0;
    raw.addByte(filter);
    for (var i = 0; i < stride; i++) {
      final a = i >= channels ? row[i - channels] : 0;
      final b = previous[i];
      final c = i >= channels ? previous[i - channels] : 0;
      final p = a + b - c;
      final pa = (p - a).abs(), pb = (p - b).abs(), pc = (p - c).abs();
      final guess = switch (filter) {
        1 => a,
        2 => b,
        3 => (a + b) ~/ 2,
        4 => pa <= pb && pa <= pc ? a : (pb <= pc ? b : c),
        _ => 0,
      };
      raw.addByte((row[i] - guess) & 255);
    }
    previous = row;
  }
  final png = BytesBuilder()..add([137, 80, 78, 71, 13, 10, 26, 10]);
  void chunk(String type, List<int> body) {
    png
      ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
      ..add(type.codeUnits)
      ..add(body)
      ..add([0, 0, 0, 0]); // CRC لا يُفحص
  }

  chunk('IHDR', [0, 0, 1, 0, 0, 0, 1, 0, 8, alpha ? 6 : 2, 0, 0, 0]);
  final packed = zlib.encode(raw.takeBytes());
  chunk('IDAT', packed.sublist(0, packed.length ~/ 2)); // جزآن كما في الملفات الحقيقية
  chunk('IDAT', packed.sublist(packed.length ~/ 2));
  chunk('IEND', []);
  return png.takeBytes();
}
