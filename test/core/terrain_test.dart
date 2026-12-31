import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:timer_grobi/core/horizon.dart';
import 'package:timer_grobi/core/terrain.dart';

import '../terrain_fixtures.dart';

void main() {
  const lat = 21.0, lon = 42.0;
  // هضبة 1000 م تنتهي بحافة على بعد ~20 م غرب الراصد، وبعدها البحر.
  double cliff(double la, double lo) => lo < lon - 0.0002 ? 0 : 1000;
  double deepest(List<double> dips) => dips.reduce(math.max);

  group('الأفق من التضاريس', () {
    test('أرض مستوية: لا تصحيح مهما ارتفعت (0 أو 1000 أو 3000 م)', () {
      for (final height in [0.0, 1000.0, 3000.0]) {
        final h = computeHorizon(lat, lon, terrainOf((_, _) => height));
        // عين واقف: 0.0347·√1.7 = 0.045° ≈ 12 ثانية.
        expect(deepest(h.sunsetDips), lessThan(0.05), reason: '$height');
        expect(deepest(h.sunriseDips), lessThan(0.05), reason: '$height');
      }
    });

    test('حافة فوق البحر غرباً: الغروب وحده يتأخّر، بقدر 0.0347·√h', () {
      final h = computeHorizon(lat, lon, terrainOf(cliff));
      for (final dip in h.sunsetDips) {
        expect(dip, closeTo(0.0347 * math.sqrt(1001.7), 0.01));
      }
      expect(deepest(h.sunriseDips), lessThan(0.05));
    });

    test('بعيداً عن الحافة 200م: الهضبة نفسها تحجب الأفق البعيد', () {
      final (_, back) = pointAt(lat, lon, 90, 180);
      final h = computeHorizon(lat, back, terrainOf(cliff));
      // خط النظر يلامس طرف الهضبة: 1.7 م على 200 م ≈ 0.49°.
      expect(deepest(h.sunsetDips), closeTo(0.55, 0.05));
    });

    test('برج 100م على هضبة مستوية ⇒ أثر 100م لا أثر ارتفاع الهضبة', () {
      final h =
          computeHorizon(lat, lon, terrainOf((_, _) => 1000),
              height: const ObserverHeight.meters(100));
      for (final dip in [...h.sunsetDips, ...h.sunriseDips]) {
        expect(dip, closeTo(0.0347 * math.sqrt(101.7), 0.005));
      }
      expect(
          computeHorizon(lat, lon, terrainOf((_, _) => 1000),
                  height: const ObserverHeight.floors(33))
              .sunsetDips
              .first,
          closeTo(0.0347 * math.sqrt(100.7), 0.005));
    });

    test('جبل غرباً أعلى من الراصد: لا تقديم للمغرب ولا تأخير', () {
      final h = computeHorizon(
          lat,
          lon,
          terrainOf((la, lo) =>
              lo < lon - 0.2 && lo > lon - 0.25 ? 3000 : cliff(la, lo)));
      expect(deepest(h.sunsetDips), 0);
    });

    test('قمة بعيدة ضيّقة لا تفلت بين نقاط الفحص', () {
      // سور عرضه ~1.5 كم على بعد ~100 كم، أعلى من خط النظر.
      final h = computeHorizon(
          lat,
          lon,
          terrainOf((la, lo) =>
              lo < lon - 0.96 && lo > lon - 0.975 ? 2500 : cliff(la, lo)));
      expect(deepest(h.sunsetDips), 0);
    });

    test('قرب حافة: خطأ الموقع يغيّر النتيجة فتُعلَّم غير ثابتة', () {
      final terrain = terrainOf(cliff);
      expect(computeHorizon(lat, lon, terrain, uncertainty: 10).steady, isTrue);
      expect(
          computeHorizon(lat, lon, terrain, uncertainty: 400).steady, isFalse);
      expect(
          computeHorizon(lat, lon + 0.5, terrain, uncertainty: 400).steady,
          isTrue);
    });
  });

  group('الأرض حول المستخدم', () {
    test('أرض مستوية: ارتفاعها نفسه', () {
      expect(highestGround(lat, lon, 50, terrainOf((_, _) => 612)), 612);
    });

    test('أسفل منحدر: تُؤخذ الأرض الأعلى القريبة فلا يبدو كأنه في برج', () {
      double foot(double la, double lo) => lo < lon + 0.0003 ? 200 : 260;
      expect(highestGround(lat, lon, 50, terrainOf(foot)), 260);
      expect(highestGround(lat, lon, 10, terrainOf(foot)), 200);
    });
  });

  group('البلاطات اللازمة', () {
    test('تكفي الحساب في المكان وحوله ضمن الهامش، شمالاً وجنوباً', () {
      for (final (la, lo) in [(lat, lon), (-34.6, 18.4), (45.0, 30.3)]) {
        final tiles = tilesFor(la, lo, margin: 3000);
        // أرض مستوية: لا شيء يقطع الفحص قبل أبعد نقطة.
        Float32List only(TileId tile) {
          expect(tiles, contains(tile));
          return Float32List(256 * 256);
        }

        computeHorizon(la, lo, only, uncertainty: 100);
        for (final bearing in [20.0, 110.0, 200.0, 290.0]) {
          final (la2, lo2) = pointAt(la, lo, bearing, 2000);
          computeHorizon(la2, lo2, only);
        }
        expect(tiles.length, lessThan(230), reason: '$la');
      }
    });

    test('عبر خط التاريخ الدولي: أرقام بلاطات صالحة', () {
      for (final t in tilesFor(-17.0, 179.95)) {
        expect(t.x, inInclusiveRange(0, (1 << t.z) - 1));
        expect(t.y, inInclusiveRange(0, (1 << t.z) - 1));
      }
    });
  });

  group('فكّ صور Terrarium', () {
    double height(int x, int y) => (x * 7 + y * 13) % 3000 + (x % 4) / 4;

    test('كل مرشّحات PNG، بقناة شفافية وبدونها', () {
      for (final alpha in [false, true]) {
        final decoded = decodeTerrarium(
            terrariumPng(height, filterOf: (y) => y % 5, alpha: alpha));
        for (var y = 0; y < 256; y++) {
          for (var x = 0; x < 256; x++) {
            expect(decoded[y * 256 + x], height(x, y));
          }
        }
      }
    });

    test('أعماق البحار ⇒ سطح الماء', () {
      expect(decodeTerrarium(terrariumPng((_, _) => -2500)).first, 0);
    });

    test('ملف ناقص أو ليس صورة ⇒ FormatException', () {
      final png = terrariumPng(height);
      for (final bad in [
        Uint8List(0),
        Uint8List.fromList('<html>'.codeUnits),
        png.sublist(0, 20),
        png.sublist(0, png.length ~/ 2),
      ]) {
        expect(() => decodeTerrarium(bad), throwsFormatException);
      }
    });
  });

  test('الأفق المستوي القياسي لم يتغيّر', () {
    expect(standardHorizonAngle, 0.833);
  });
}
