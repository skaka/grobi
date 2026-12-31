import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:timer_grobi/core/horizon.dart';
import 'package:timer_grobi/services/terrain_store.dart';

/// أفق أماكن حقيقية من الخرائط الحقيقية (يحمّل ~50 م.ب). شغّله بـ
/// `tool/test_horizon_live.sh`؛ يُتجاوز في التشغيل المعتاد.
void main() {
  final live = Platform.environment['LIVE_TERRAIN'] == '1';
  final december = DateTime(2026, 12, 31);
  double minutes(Duration d) => d.inMilliseconds / 60000;

  // (العرض، الطول، الطابق، تأخّر المغرب، تقدّم الشروق) بالدقائق يوم 31 ديسمبر.
  const places = {
    'سكاكا': (29.9648, 40.1949, 0, 0.0, 0.0),
    'سكاكا، برج 100 م': (29.9648, 40.1949, 33, 0.9, 0.3),
    'الرياض': (24.67, 46.69, 0, 0.0, 0.3),
    'أبها': (18.2164, 42.5053, 0, 0.0, 0.0),
    'السودة، تطلّ على تهامة': (18.27, 42.365, 0, 8.6, 0.0),
    'جدة': (21.54, 39.17, 0, 0.1, 0.0),
    'صنعاء': (15.35, 44.20, 0, 0.0, 0.0),
  };

  setUpAll(() => HttpOverrides.global = null);

  for (final MapEntry(key: name, value: (lat, lon, floor, later, earlier))
      in places.entries) {
    test(name, () async {
      final root = Directory.systemTemp.createTempSync('terrain_live');
      addTearDown(() => root.deleteSync(recursive: true));
      final store = TerrainStore(root: () async => root);
      await store.download(lat, lon);
      final h = await store.savedHorizon(lat, lon,
          height: ObserverHeight.floors(floor));
      expect(minutes(h!.sunsetDelay(december)), closeTo(later, 0.3));
      expect(minutes(h.sunriseAdvance(december)), closeTo(earlier, 0.3));
    }, skip: live ? false : 'LIVE_TERRAIN=1');
  }
}
