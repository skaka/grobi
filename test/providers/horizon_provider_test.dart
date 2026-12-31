import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timer_grobi/core/horizon.dart';
import 'package:timer_grobi/models/location_data.dart';
import 'package:timer_grobi/providers/horizon_provider.dart';
import 'package:timer_grobi/providers/location_provider.dart';
import 'package:timer_grobi/providers/time_providers.dart';
import 'package:timer_grobi/services/phone_altitude.dart';

import '../fake_terrain.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const lat = 18.27, lon = 42.365;
  late FakeTerrain terrain;
  late ProviderContainer c;
  Altitude? phone;
  var accuracy = 5.0, granted = 2, precise = 1;

  Map<String, Object> at(double latitude,
          {LocationSource source = LocationSource.gps}) =>
      {
        'location.last': jsonEncode(LocationData(
                latitude: latitude, longitude: lon, source: source)
            .toJson()),
      };

  Future<void> settle() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<void> boot(Map<String, Object> prefs) async {
    SharedPreferences.setMockInitialValues(prefs);
    c = ProviderContainer(overrides: [
      terrainStoreProvider.overrideWithValue(terrain),
      altitudeReaderProvider.overrideWithValue(() async => phone),
    ]);
    addTearDown(c.dispose);
    c.listen(activeHorizonProvider, (_, _) {});
    await c.read(locationProvider.notifier).ready;
    await c.read(horizonProvider.notifier).ready;
    await settle();
  }

  setUp(() {
    terrain = FakeTerrain();
    phone = null;
    accuracy = 5;
    granted = 2;
    precise = 1;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/geolocator'),
        (call) async => switch (call.method) {
              'isLocationServiceEnabled' => true,
              'checkPermission' || 'requestPermission' => granted,
              'getLocationAccuracy' => precise,
              'getCurrentPosition' => {
                  'latitude': lat,
                  'longitude': lon,
                  'timestamp': 0,
                  'accuracy': accuracy,
                },
              _ => null,
            });
    messenger.setMockStreamHandler(
        const EventChannel('flutter.baseflow.com/geolocator_updates'),
        MockStreamHandler.inline(onListen: (_, _) {}));
  });

  HorizonNotifier notifier() => c.read(horizonProvider.notifier);
  HorizonProfile? active() => c.read(activeHorizonProvider);
  void moveTo(double latitude) =>
      c.read(locationProvider.notifier).setManual(latitude, lon);

  Matcher fails({GpsResult? gps, bool unsupported = false}) =>
      throwsA(isA<HorizonException>()
          .having((e) => e.gps, 'gps', gps)
          .having((e) => e.unsupported, 'unsupported', unsupported));

  test('بلا ضغط الزر: لا تصحيح ولا حساب ولا تحميل', () async {
    await boot(at(lat));
    moveTo(lat + 1);
    await settle();
    expect(active(), isNull);
    expect(terrain.asked, isEmpty);
    expect(terrain.downloads, 0);
  });

  test('القياس لا يغيّر المواقيت حتى يُطبَّق، ويُحفظ بعد التطبيق', () async {
    await boot(at(lat));
    final day = DateTime(2026, 12, 31);
    c.listen(prayerDayProvider(day), (_, _) {});
    final before = c.read(prayerDayProvider(day));

    final progress = <double>[];
    const third = ObserverHeight.floors(3);
    final HorizonMeasurement(:profile) =
        await notifier().measure(height: third, onProgress: progress.add);
    expect(terrain.downloads, 1);
    expect(progress, [0, 1]);
    expect((profile.height, terrain.asked.last.$3), (third, 5.0));
    expect(active(), isNull);

    notifier().apply(profile);
    final after = c.read(prayerDayProvider(day));
    expect(after.maghrib.difference(before.maghrib).inMinutes,
        inInclusiveRange(5, 7));
    expect(after.sunrise, before.sunrise);

    // قياس ثانٍ في المكان نفسه (طابق آخر): الخرائط محفوظة.
    terrain.online = false;
    const ninth = ObserverHeight.floors(9);
    expect((await notifier().measure(height: ninth)).profile.height, ninth);

    await settle();
    final p = await SharedPreferences.getInstance();
    final saved = p.getString('horizon.measured')!;
    terrain = FakeTerrain();
    await boot({...at(lat), 'horizon.measured': saved});
    expect(active()!.height, third);
    expect(terrain.asked, isEmpty, reason: 'لا يُعاد الحساب عند الإقلاع');
  });

  test('تذبذب الموقع لا يغيّر النتيجة، والانتقال القريب يُحسب محلياً', () async {
    await boot(at(lat));
    notifier().apply((await notifier()
            .measure(height: const ObserverHeight.floors(5)))
        .profile);
    final pinned = active();
    terrain
      ..online = false
      ..dip = 0.4;
    final calls = terrain.asked.length;

    moveTo(lat + 0.0015); // ~170 م
    await settle();
    expect(active(), same(pinned));
    expect(terrain.asked.length, calls);

    moveTo(lat + 0.02); // ~2.2 كم
    await settle();
    expect(terrain.asked.last, (lat + 0.02, ObserverHeight.ground, 100.0),
        reason: 'على الأرض، وبدقّة الموقع المعتادة');
    expect(active()!.sunsetDips.first, 0.4);

    moveTo(lat); // عاد إلى مكان القياس
    await settle();
    expect(active(), same(pinned));

    moveTo(lat + 1); // خارج الخرائط
    await settle();
    expect(active(), isNull);
    expect(c.read(horizonProvider).working, isFalse);
    expect(terrain.downloads, 1, reason: 'لا تحميل بلا طلب');
  });

  test('قرب حافة: الانتقال التلقائي لا يخمّن، والقياس المباشر يُعرض', () async {
    await boot(at(lat));
    terrain.steady = false;
    final profile = (await notifier().measure()).profile;
    expect(profile.steady, isFalse);
    notifier().apply(profile);
    expect(active(), isNotNull);
    moveTo(lat + 0.02);
    await settle();
    expect(active(), isNull);
  });

  test('تغيّر الموقع أثناء الحساب: النتيجة للمكان الأخير', () async {
    await boot(at(lat));
    notifier().apply((await notifier().measure()).profile);
    terrain.gate = Completer();
    moveTo(lat + 0.01);
    await settle();
    expect(c.read(horizonProvider).working, isTrue);
    moveTo(lat + 0.02);
    await settle();
    terrain.gate!.complete();
    await settle();
    expect(active()!.latitude, lat + 0.02);
    expect(c.read(horizonProvider).working, isFalse);
  });

  test('الإيقاف أثناء الحساب لا يُعيد التصحيح', () async {
    await boot(at(lat));
    notifier().apply((await notifier().measure()).profile);
    terrain.gate = Completer();
    moveTo(lat + 0.01);
    await settle();
    notifier().turnOff();
    terrain.gate!.complete();
    await settle();
    expect(c.read(horizonProvider).measured, isNull);
    expect(active(), isNull);
    final p = await SharedPreferences.getInstance();
    expect(p.containsKey('horizon.measured'), isFalse);
    expect(p.containsKey('horizon.nearby'), isFalse);
  });

  group('ارتفاع يقدّره GPS (أرض الخريطة 600 م)', () {
    Future<int?> suggested(double meters,
        {double error = 4, ObserverHeight height = ObserverHeight.ground}) async {
      phone = (meters: meters, accuracy: error);
      return (await notifier().measure(height: height)).suggestedMeters;
    }

    test('في برج ولم يُدخل ارتفاعه: يُسأل، ولا يُطبَّق بلا تأكيد', () async {
      await boot(at(lat));
      phone = (meters: 703, accuracy: 4);
      final m = await notifier().measure();
      expect(m.suggestedMeters, 105);
      expect(m.profile.height, ObserverHeight.ground);

      final asked = terrain.asked.length;
      const confirmed = ObserverHeight.meters(105);
      final again = await notifier().withHeight(m, confirmed);
      expect(again.profile.height, confirmed);
      expect(again.suggestedMeters, isNull);
      expect(terrain.asked.last, (lat, confirmed, 5.0));
      expect(terrain.asked.length, asked + 1);
      expect(terrain.downloads, 1);
    });

    test('ضمن خطأ القياس: لا سؤال (في الشارع أو دور منخفض)', () async {
      await boot(at(lat));
      for (final meters in [560.0, 600.0, 612.0, 624.0]) {
        expect(await suggested(meters), isNull, reason: '$meters');
      }
      expect(await suggested(626), 25);
      // قراءة ضعيفة داخل مبنى: ±30 م لا تكفي للقول بأنه أعلى بـ50 م.
      expect(await suggested(650, error: 30), isNull);
      expect(await suggested(670, error: 30), 70);
    });

    test('أدخل طابقه: لا سؤال إلا إن كان GPS أعلى منه بوضوح', () async {
      await boot(at(lat));
      expect(
          await suggested(700, height: const ObserverHeight.floors(30)), isNull);
      expect(await suggested(600, height: const ObserverHeight.floors(30)),
          isNull);
      expect(await suggested(700, height: const ObserverHeight.floors(2)), 100);
    });

    test('قراءة شاردة، أو بلا قراءة، أو موقع يدوي: القياس يكمل بلا سؤال',
        () async {
      await boot(at(lat));
      expect(await suggested(9000), isNull);
      phone = null;
      expect((await notifier().measure()).suggestedMeters, isNull);
      phone = (meters: 700, accuracy: 4);
      moveTo(lat);
      expect((await notifier().measure()).suggestedMeters, isNull);
    });
  });

  test('أسباب التعذّر', () async {
    await boot(at(lat));
    terrain.online = false;
    await expectLater(notifier().measure(), fails());
    terrain.online = true;
    precise = 0; // «تقريبي» فقط
    await expectLater(
        notifier().measure(), fails(gps: GpsResult.imprecise));
    precise = 1;
    granted = 0;
    await expectLater(notifier().measure(), fails(gps: GpsResult.denied));
    granted = 1;
    await expectLater(
        notifier().measure(), fails(gps: GpsResult.deniedForever));
    granted = 2;
    moveTo(51.5);
    await expectLater(notifier().measure(), fails(unsupported: true));
    expect(terrain.downloads, 0);
  });

  test('مدينة من القائمة: مركزها تقريبي؛ وإحداثيات المستخدم دقيقة', () async {
    await boot(at(lat));
    final location = c.read(locationProvider.notifier);
    location.setManual(18.22, 42.5, cityId: 'sa/abha');
    await notifier().measure();
    expect(terrain.asked.last.$3, 500);
    location.setManual(18.23, 42.5);
    await notifier().measure();
    expect(terrain.asked.last.$3, 10);
  });

  test('محفوظ تالف: كأن لا تصحيح', () async {
    await boot({...at(lat), 'horizon.measured': '{"latitude":1}'});
    expect(c.read(horizonProvider).measured, isNull);
    expect(active(), isNull);
  });
}
