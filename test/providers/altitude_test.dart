import 'dart:convert';

import 'package:adhan/adhan.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timer_grobi/core/date_utils.dart';
import 'package:timer_grobi/core/prayer_service.dart';
import 'package:timer_grobi/models/altitude_reading.dart';
import 'package:timer_grobi/models/day_times.dart';
import 'package:timer_grobi/models/location_data.dart';
import 'package:timer_grobi/providers/altitude_provider.dart';
import 'package:timer_grobi/providers/location_provider.dart';
import 'package:timer_grobi/providers/settings_provider.dart';
import 'package:timer_grobi/providers/time_providers.dart';
import 'package:timer_grobi/screens/prayer_screen.dart';
import 'package:timer_grobi/screens/settings_screen.dart';
import 'package:timer_grobi/services/phone_altitude.dart';
import 'package:timer_grobi/theme.dart';

import '../helpers.dart';

const _riyadh = LocationData(latitude: 24.7136, longitude: 46.6753);
const _riyadhReading = AltitudeReading(
    meters: 612, accuracy: 4, latitude: 24.72, longitude: 46.68);

Map<String, Object> _prefs(
        {bool auto = true, AltitudeReading? cached, LocationData loc = _riyadh}) =>
    {
      'location.last': jsonEncode(loc.toJson()),
      'settings.autoHeight': auto,
      if (cached != null) 'altitude.last': jsonEncode(cached.toJson()),
    };

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final date = DateTime(2026, 5, 1);
  var reads = 0;

  Future<ProviderContainer> start(Map<String, Object> prefs,
      {AltitudeReading reading = _riyadhReading,
      AltitudeFailure? failure}) async {
    reads = 0;
    SharedPreferences.setMockInitialValues(prefs);
    final c = ProviderContainer(overrides: [
      altitudeReaderProvider.overrideWithValue(() async {
        reads++;
        if (failure != null) throw AltitudeException(failure);
        return reading;
      }),
    ]);
    addTearDown(c.dispose);
    c.listen(prayerDayProvider(date), (_, _) {});
    await c.read(settingsProvider.notifier).ready;
    await c.read(locationProvider.notifier).ready;
    if (c.read(settingsProvider).autoHeight) {
      await c.read(phoneAltitudeProvider.notifier).ready;
    }
    return c;
  }

  /// خدمة الموقع متوقّفة: يبقى الموقع المحفوظ.
  void noLocationService(WidgetTester tester) =>
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/geolocator'),
          (call) async =>
              call.method == 'isLocationServiceEnabled' ? false : null);

  DayTimes timesAt(double height) => computeDayTimes(
      _riyadh, date, CalculationMethod.umm_al_qura,
      horizonHeight: height);

  test('مفعّل افتراضياً: يُقاس من أول فتح', () async {
    final c = await start({'location.last': jsonEncode(_riyadh.toJson())});
    expect(c.read(settingsProvider).autoHeight, isTrue);
    expect(reads, 1);
    expect(c.read(prayerDayProvider(date)).maghrib, timesAt(612).maghrib);
  });

  test('من أدخل ارتفاعه يدوياً في نسخة سابقة يبقى على رقمه', () async {
    final c = await start({
      'location.last': jsonEncode(_riyadh.toJson()),
      'settings.horizonHeight': 300.0,
    });
    expect(c.read(settingsProvider).autoHeight, isFalse);
    expect(reads, 0);
    expect(c.read(effectiveHeightProvider), 300);
  });

  test('الإلغاء يزيل التلقائي واليدوي معاً، ويبقى بعد إعادة الفتح', () async {
    final c = await start({..._prefs(), 'settings.horizonHeight': 300.0});
    expect(c.read(effectiveHeightProvider), 612);
    c.read(settingsProvider.notifier).cancelHeight();
    expect(c.read(effectiveHeightProvider), 0);
    expect(c.read(prayerDayProvider(date)).maghrib, timesAt(0).maghrib);
    await Future<void>.delayed(Duration.zero);

    final again = ProviderContainer();
    addTearDown(again.dispose);
    await again.read(settingsProvider.notifier).ready;
    expect(again.read(settingsProvider).autoHeight, isFalse);
    expect(again.read(effectiveHeightProvider), 0);
  });

  test('مفعّل: ارتفاع الجوال يدخل الشروق والمغرب فقط، ويُحفظ', () async {
    final c = await start(_prefs());
    expect(reads, 1);
    final t = c.read(prayerDayProvider(date));
    expect(t.maghrib, timesAt(612).maghrib);
    expect(t.sunrise, timesAt(612).sunrise);
    expect(t.maghrib.difference(timesAt(0).maghrib).inMinutes,
        inInclusiveRange(3, 5));
    expect(t.fajr, timesAt(0).fajr);
    expect(t.dhuhr, timesAt(0).dhuhr);
    expect(t.asr, timesAt(0).asr);
    await Future<void>.delayed(Duration.zero);
    final p = await SharedPreferences.getInstance();
    expect(p.getString('altitude.last'), contains('612'));
  });

  test('يُقاس عند كل فتح ولو وُجدت قراءة محفوظة، ومع كل تحديث للموقع', () async {
    final c = await start(_prefs(cached: _riyadhReading));
    expect(reads, 1);
    await c.read(phoneAltitudeProvider.notifier).refresh();
    expect(reads, 2);
  });

  test('تذبذب GPS ضمن خطأ القياس لا يغيّر الرقم؛ والفرق الحقيقي يغيّره',
      () async {
    AltitudeReading at(double meters, [double accuracy = 4]) => AltitudeReading(
        meters: meters, accuracy: accuracy, latitude: 24.72, longitude: 46.68);
    final noisy =
        await start(_prefs(cached: _riyadhReading), reading: at(615));
    expect(noisy.read(effectiveHeightProvider), 612);
    final higher =
        await start(_prefs(cached: _riyadhReading), reading: at(660));
    expect(higher.read(effectiveHeightProvider), 660);
    // قراءة أدقّ تحلّ محلّ قراءة رديئة ولو كان الفرق ضمن خطأ القديمة.
    final better = await start(_prefs(cached: at(640, 40)), reading: at(612));
    expect(better.read(effectiveHeightProvider), 612);
  });

  test('تعذّر القياس قرب المكان نفسه ⇒ تبقى القراءة المحفوظة', () async {
    final c = await start(_prefs(cached: _riyadhReading),
        failure: AltitudeFailure.noFix);
    expect(reads, 1);
    expect(c.read(effectiveHeightProvider), 612);
  });

  test('حدّ المسافة 3 كم', () {
    // 0.01° عرضاً ≈ 1.11 كم.
    LocationData north(double deg) =>
        LocationData(latitude: 24.72 + deg, longitude: 46.68);
    expect(_riyadhReading.appliesTo(north(0.026)), isTrue); // 2.9 كم
    expect(_riyadhReading.appliesTo(north(0.028)), isFalse); // 3.1 كم
  });

  test('بعد السفر تُهمَل القراءة القديمة ويُقاس من جديد', () async {
    const abha = AltitudeReading(
        meters: 2270, accuracy: 5, latitude: 18.2164, longitude: 42.5053);
    final ok = await start(_prefs(cached: abha));
    expect(reads, 1);
    expect(ok.read(effectiveHeightProvider), 612);

    final failed =
        await start(_prefs(cached: abha), failure: AltitudeFailure.noFix);
    expect(failed.read(effectiveHeightProvider), 0,
        reason: 'لا يُطبَّق ارتفاع أبها في الرياض');
    expect(failed.read(phoneAltitudeProvider).failure, AltitudeFailure.noFix);
  });

  test('مدينة يدوية لا تأخذ ارتفاع الجوال', () async {
    final c = await start(_prefs(cached: _riyadhReading));
    c
        .read(locationProvider.notifier)
        .setManual(24.7136, 46.6753, cityId: 'sa/riyadh');
    expect(c.read(effectiveHeightProvider), 0);
    final before = reads;
    await c.read(phoneAltitudeProvider.notifier).refresh();
    expect(reads, before);
    expect(c.read(locationProvider).cityId, 'sa/riyadh');
  });

  test('تحت سطح البحر ⇒ بلا تصحيح؛ وإيقافه يعيد الارتفاع اليدوي', () async {
    final c = await start({..._prefs(), 'settings.horizonHeight': 300.0},
        reading: const AltitudeReading(
            meters: -390, accuracy: 4, latitude: 24.72, longitude: 46.68));
    expect(c.read(effectiveHeightProvider), 0);
    c.read(settingsProvider.notifier).setAutoHeight(false);
    expect(c.read(effectiveHeightProvider), 300);
  });

  testWidgets('زر الإلغاء في صفحة المواقيت يعيد المغرب، والاحتساب يرجعه',
      (tester) async {
    noLocationService(tester);
    SharedPreferences.setMockInitialValues(_prefs());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        altitudeReaderProvider.overrideWithValue(() async => _riyadhReading),
      ],
      child: localizedApp(Theme(
          data: buildAppTheme(), child: const Scaffold(body: PrayerScreen()))),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
    }

    expect(find.text('جارٍ قياس الارتفاع…'), findsOneWidget,
        reason: 'أثناء الإقلاع');
    await settle();
    final c =
        ProviderScope.containerOf(tester.element(find.byType(PrayerScreen)));
    DateTime maghrib() =>
        c.read(prayerDayProvider(dateOnly(DateTime.now()))).maghrib;
    final withHeight = maghrib();
    expect(find.textContaining('الارتفاع ٦١٢ م'), findsOneWidget);

    await tester.tap(find.text('إلغاء'));
    await settle();
    expect(find.text('المواقيت محسوبة بلا ارتفاع'), findsOneWidget);
    expect(withHeight.difference(maghrib()).inMinutes, inInclusiveRange(3, 5));

    await tester.tap(find.text('احتساب'));
    await settle();
    expect(find.textContaining('الارتفاع ٦١٢ م'), findsOneWidget);
    expect(maghrib(), withHeight);

    // مدينة يدوية: السبب ظاهر، ولا زر قياس.
    c.read(locationProvider.notifier).setManual(30.0444, 31.2357);
    await settle();
    expect(find.textContaining('بلا ارتفاع: '), findsOneWidget);
    expect(find.text('قياس'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  });

  testWidgets('إذن «تقريبي» فقط: السبب ظاهر، وزر «قياس» يعيد المحاولة',
      (tester) async {
    var precise = false;
    noLocationService(tester);
    SharedPreferences.setMockInitialValues(_prefs());
    await tester.pumpWidget(ProviderScope(
      overrides: [
        altitudeReaderProvider.overrideWithValue(() async => precise
            ? _riyadhReading
            : throw const AltitudeException(AltitudeFailure.needsPrecise)),
      ],
      child: localizedApp(Theme(
          data: buildAppTheme(), child: const Scaffold(body: PrayerScreen()))),
    ));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.textContaining('إذن الموقع «الدقيق»'), findsOneWidget);
    precise = true;
    await tester.tap(find.text('قياس'));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.textContaining('الارتفاع ٦١٢ م'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  });

  for (final (language, value, effect) in [
    ('ar', '٦١٢ م فوق سطح البحر (±٤ م)', 'يؤخّر المغرب'),
    ('en', '612 m above sea level (±4 m)', 'Delays Maghrib'),
  ]) {
    testWidgets('الإعدادات: التفعيل يطلب الموقع الدقيق ثم يعرض القيمة ($language)',
        (tester) async {
      await tester.runAsync(() => (FontLoader('Cairo')
            ..addFont(rootBundle.load('assets/fonts/Cairo.ttf')))
          .load());
      // إذن «تقريبي» فقط إلى أن يُطلب: لا قياس قبل الترقية.
      var precise = false;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          const MethodChannel('flutter.baseflow.com/geolocator'), (call) async {
        switch (call.method) {
          case 'isLocationServiceEnabled':
            return true;
          case 'checkPermission':
            return 2; // whileInUse
          case 'requestPermission':
            precise = true;
            return 2;
          case 'getLocationAccuracy':
            return precise ? 1 : 0;
          case 'getCurrentPosition':
            return {
              'latitude': 24.7136,
              'longitude': 46.6753,
              'timestamp': 0,
              'accuracy': 5.0,
            };
        }
        return null;
      });
      tester.view.physicalSize = const Size(360, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues(_prefs(auto: false));
      await tester.pumpWidget(ProviderScope(
        overrides: [
          altitudeReaderProvider.overrideWithValue(() async => precise
              ? _riyadhReading
              : throw const AltitudeException(AltitudeFailure.needsPrecise)),
        ],
        child: localizedApp(
            Theme(data: buildAppTheme(), child: const SettingsScreen()),
            language: language),
      ));
      await tester.pump(const Duration(seconds: 1));
      expect(find.byIcon(Icons.terrain_outlined), findsOneWidget);

      await tester.tap(find.byType(Switch).first);
      for (var i = 0; i < 5; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(find.text(value), findsOneWidget);
      expect(find.textContaining(effect), findsOneWidget);
      expect(find.byIcon(Icons.terrain_outlined), findsNothing,
          reason: 'الإدخال اليدوي يختفي مع التلقائي');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 6));
    });
  }
}
