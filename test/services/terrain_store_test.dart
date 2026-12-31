import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:timer_grobi/core/horizon.dart';
import 'package:timer_grobi/core/terrain.dart';
import 'package:timer_grobi/services/terrain_store.dart';

import '../terrain_fixtures.dart';

void main() {
  const lat = 21.0, lon = 42.0;
  late Directory root;
  final plain = terrariumPng((_, _) => 1000);
  const tower = ObserverHeight.floors(33);

  setUp(() => root = Directory.systemTemp.createTempSync('terrain_test'));
  tearDown(() => root.deleteSync(recursive: true));

  TerrainStore store(Future<http.Response> Function(http.Request) handler) =>
      TerrainStore(client: () => MockClient(handler), root: () async => root);
  List<File> saved() =>
      Directory('${root.path}/terrain').listSync().cast<File>();

  test('يحمّل المنطقة مرة، ثم يحسب المكان وما حوله بلا إنترنت', () async {
    final urls = <Uri>[];
    final progress = <double>[];
    final s = store((r) async {
      urls.add(r.url);
      return http.Response.bytes(plain, 200);
    });
    expect(await s.savedHorizon(lat, lon), isNull, reason: 'لا خرائط بعد');

    await s.download(lat, lon, onProgress: progress.add);
    final needed = tilesFor(lat, lon, margin: 3000).length;
    expect(urls.toSet().length, needed);
    expect(urls.length, needed);
    expect(saved().length, needed);
    expect(progress.last, 1);
    expect(progress, orderedEquals([...progress]..sort()));

    // الخادم يعرف أرقام المربّعات فقط.
    final tile = RegExp(
        r'^https://s3\.amazonaws\.com/elevation-tiles-prod/terrarium/\d+/\d+/\d+\.png$');
    expect(urls.every((u) => tile.hasMatch('$u')), isTrue);

    final offline = store((_) async => throw const SocketException('لا شبكة'));
    final here = await offline.savedHorizon(lat, lon,
        height: const ObserverHeight.floors(33), uncertainty: 100);
    expect(here!.height, const ObserverHeight.floors(33));
    expect(here.sunsetDips.first, closeTo(0.348, 0.005));
    expect(await offline.savedGround(lat, lon, 50), 1000);
    expect(await offline.savedGround(lat + 1, lon, 50), isNull);
    expect(await offline.savedHorizon(lat + 0.02, lon), isNotNull);
    expect(await offline.savedHorizon(lat + 1, lon), isNull,
        reason: 'منطقة أخرى');
    // كل شيء محفوظ: لا اتصال.
    await offline.download(lat, lon);
  });

  test('مؤشّر تقدّم مرتبط بالواجهة لا يُرسل إلى خيط الحساب', () async {
    final finished = Completer<void>(); // لا يُرسل بين الخيوط، كحالة الورقة
    await store((_) async => http.Response.bytes(plain, 200)).download(lat, lon,
        onProgress: (fraction) {
      if (fraction == 1) finished.complete();
    });
    expect(finished.isCompleted, isTrue);
  });

  test('انقطاع في منتصف التحميل: خطأ، وما اكتمل لا يُعاد', () async {
    var served = 0;
    final broken = store((_) async {
      if (served >= 20) throw const SocketException('انقطع');
      served++;
      return http.Response.bytes(plain, 200);
    });
    await expectLater(broken.download(lat, lon), throwsA(isA<Exception>()));
    // قد يكون بعض العمّال في منتصف كتابته حين فشل غيره.
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(await broken.savedHorizon(lat, lon), isNull);

    var rest = 0;
    await store((_) async {
      rest++;
      return http.Response.bytes(plain, 200);
    }).download(lat, lon);
    expect(rest, tilesFor(lat, lon, margin: 3000).length - 20);
  });

  test('ردّ خادم غير ناجح لا يُحفظ', () async {
    final s = store((_) async => http.Response('<html>', 503));
    await expectLater(s.download(lat, lon), throwsA(isA<HttpException>()));
    expect(saved().where((f) => f.path.endsWith('.png')), isEmpty);
  });

  test('خريطة تالفة تُحذف وتُحمَّل من جديد', () async {
    final s = store((_) async => http.Response.bytes(plain, 200));
    await s.download(lat, lon);
    final bad = saved().firstWhere((f) => f.path.contains('/10_'));
    bad.writeAsStringSync('<html>');
    expect(await s.savedHorizon(lat, lon, height: tower), isNull);
    expect(bad.existsSync(), isFalse);
    await s.download(lat, lon);
    expect(await s.savedHorizon(lat, lon, height: tower), isNotNull);
  });
}
