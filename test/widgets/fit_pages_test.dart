import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timer_grobi/core/app_language.dart';
import 'package:timer_grobi/models/day_times.dart';
import 'package:timer_grobi/models/location_data.dart';
import 'package:timer_grobi/providers/time_providers.dart';
import 'package:timer_grobi/screens/clock_screen.dart';
import 'package:timer_grobi/screens/main_shell.dart';
import 'package:timer_grobi/theme.dart';
import 'package:timer_grobi/widgets/calendar_cell.dart';
import 'package:timer_grobi/widgets/fit_page.dart';
import 'package:timer_grobi/widgets/next_prayer_card.dart';
import 'package:timer_grobi/widgets/prayer_tile.dart';

import '../helpers.dart';

const _accel = 'dev.fluttercommunity.plus/sensors/accelerometer';
const _mag = 'dev.fluttercommunity.plus/sensors/magnetometer';

/// (العرض، الارتفاع، شريط الحالة، شريط التنقّل) بالنقاط المنطقية.
const _phones = {
  'صغير قديم 320×568': (320.0, 568.0, 20.0, 0.0),
  'قصير 360×640 بأزرار': (360.0, 640.0, 24.0, 48.0),
  'S23 Ultra مكبَّر 339×727 بأزرار': (339.0, 727.0, 29.0, 48.0),
  'متوسط 360×800': (360.0, 800.0, 30.0, 24.0),
  'كبير 412×915': (412.0, 915.0, 36.0, 24.0),
  'آيفون كبير 440×956': (440.0, 956.0, 62.0, 34.0),
};

class _FixedSecond extends SecondTicker {
  final DateTime time;
  _FixedSecond(this.time);
  @override
  DateTime build() => time;
  void set(DateTime t) => state = t;
}

class _FixedMinute extends MinuteTicker {
  final DateTime time;
  _FixedMinute(this.time);
  @override
  DateTime build() => time;
}

final _gps = jsonEncode(const LocationData(
        latitude: 24.7136, longitude: 46.6753, source: LocationSource.gps)
    .toJson());

Future<ProviderContainer> _pumpShell(
  WidgetTester tester, {
  (double, double, double, double) phone = (360, 800, 30, 24),
  double textScale = 1,
  String language = 'ar',
  bool located = true,
  bool solar = false,
  DateTime? now,
}) async {
  final (w, h, top, bottom) = phone;
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = Size(w, h)
    ..padding = FakeViewPadding(top: top, bottom: bottom)
    ..viewPadding = FakeViewPadding(top: top, bottom: bottom);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  SharedPreferences.setMockInitialValues({
    if (located) 'location.last': _gps,
    if (solar) 'settings.showSolarTime': true,
  });
  final time = now ?? DateTime(2026, 12, 2, 13, 0);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      secondTickerProvider.overrideWith(() => _FixedSecond(time)),
      minuteTickerProvider.overrideWith(() => _FixedMinute(time)),
    ],
    child: localizedApp(
        Theme(data: buildAppTheme(), child: const MainShell()),
        language: language),
  ));
  await tester.pump(const Duration(milliseconds: 300));
  return ProviderScope.containerOf(tester.element(find.byType(MainShell)));
}

Future<void> _openTab(WidgetTester tester, IconData icon) async {
  await tester.tap(find.byIcon(icon).last);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

/// الصفحة تملأ ما بين الشريطين تماماً، بلا تمرير عمودي ولا فيضان.
void _expectFills(WidgetTester tester, String reason) {
  expect(tester.takeException(), isNull, reason: reason);
  final page = tester.getRect(find.byType(FitPage));
  final bar = tester.getRect(find.byType(AppBar));
  final nav = tester.getRect(find.byType(NavigationBar));
  expect(page.top, moreOrLessEquals(bar.bottom, epsilon: 0.5), reason: reason);
  expect(page.bottom, moreOrLessEquals(nav.top, epsilon: 0.5), reason: reason);
  expect(
      find.descendant(
          of: find.byType(FitPage), matching: find.byType(Scrollable)),
      findsNothing,
      reason: reason);
}

void main() {
  setUpAll(() async {
    // خط التطبيق الحقيقي: خط الاختبار الافتراضي مربّعات أعرض من النص الفعلي.
    final loader = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo.ttf'));
    await loader.load();
  });

  tearDown(() => AppLanguage.code = 'ar');

  Future<void> emit(String channel, List<double> xyz) =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
        channel,
        const StandardMethodCodec().encodeSuccessEnvelope(
            [...xyz, DateTime.now().microsecondsSinceEpoch.toDouble()]),
        (_) {},
      );

  void mockSensors() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in [
      _accel,
      _mag,
      'dev.fluttercommunity.plus/sensors/method',
    ]) {
      messenger.setMockMethodCallHandler(
          MethodChannel(name), (_) async => null);
    }
    messenger.setMockMethodCallHandler(
        const MethodChannel('com.misoor.grobi/geomagnetic'), (_) async => 3.5);
  }

  for (final MapEntry(key: name, value: phone) in _phones.entries) {
    for (final language in ['ar', 'en']) {
      for (final textScale in [1.0, 1.3, 2.0]) {
        testWidgets('بلا تمرير: $name، $language، خط ×$textScale',
            (tester) async {
          mockSensors();
          for (final located in [true, false]) {
            await tester.pumpWidget(const SizedBox());
            await _pumpShell(tester,
                phone: phone,
                textScale: textScale,
                language: language,
                located: located);
            _expectFills(tester, 'الساعة، موقع محدّد=$located');
            expect(find.byType(DefaultLocationBanner),
                located ? findsNothing : findsOneWidget);
          }

          await _openTab(tester, Icons.mosque_outlined);
          _expectFills(tester, 'المواقيت');
          final rows = tester
              .widgetList(find.byType(PrayerTile))
              .map((w) => tester.getSize(find.byWidget(w)).height)
              .toList();
          expect(rows, hasLength(PrayerKind.values.length));
          expect(rows.every((r) => (r - rows.first).abs() < 0.5), isTrue,
              reason: 'صفوف متساوية: $rows');

          await _openTab(tester, Icons.explore_outlined);
          await emit(_accel, [0, 0, 9.8]);
          await emit(_mag, [0, 30, -30]);
          await tester.pump();
          _expectFills(tester, 'القبلة');
          for (var i = 0; i < 40; i++) {
            await emit(_mag, [150, 150, 0]);
          }
          await tester.pump();
          expect(find.byIcon(Icons.all_inclusive), findsOneWidget);
          _expectFills(tester, 'القبلة مع تنبيه المعايرة');
        });
      }
    }

    testWidgets('الزوالي ظاهر، بلا تمرير: $name', (tester) async {
      mockSensors();
      for (final language in ['ar', 'en']) {
        await tester.pumpWidget(const SizedBox());
        await _pumpShell(tester,
            phone: phone, language: language, solar: true, textScale: 1.3);
        _expectFills(tester, 'الساعة $language');
        await _openTab(tester, Icons.mosque_outlined);
        _expectFills(tester, 'المواقيت $language');
        expect(find.text(language == 'ar' ? 'زوالي' : 'Solar'),
            findsNWidgets(PrayerKind.values.length));
      }
    });

    testWidgets('نافذة مواقيت يوم من التقويم: $name', (tester) async {
      mockSensors();
      await _pumpShell(tester, phone: phone);
      await _openTab(tester, Icons.calendar_month_outlined);
      await tester.tap(find.byType(CalendarCell).at(10));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.byType(PrayerTile), findsNWidgets(PrayerKind.values.length));
      expect(find.text('منتصف الليل'), findsOneWidget);
    });

    testWidgets('بلا تمرير: $name، جهاز بلا حسّاس مغناطيسي', (tester) async {
      mockSensors();
      await _pumpShell(tester, phone: phone);
      await _openTab(tester, Icons.explore_outlined);
      await tester.pump(const Duration(seconds: 4));
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      _expectFills(tester, 'القبلة بلا حسّاس');
    });
  }

  testWidgets('الزوالي مخفي افتراضياً، وخيار الإعدادات يظهره في كل صفحاته ويُحفظ',
      (tester) async {
    mockSensors();
    final container = await _pumpShell(tester);
    expect(find.text('الوقت الآن'), findsOneWidget);
    expect(find.text('التوقيت الزوالي'), findsNothing);
    await _openTab(tester, Icons.mosque_outlined);
    expect(find.text('زوالي'), findsNothing);
    expect(find.text('غروبي'), findsNWidgets(PrayerKind.values.length));
    expect(find.textContaining('مدني'), findsNothing);
    final before = container.read(prayerDayProvider(DateTime(2026, 12, 2)));

    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    final option = find.ancestor(
        of: find.text('إظهار التوقيت الزوالي'), matching: find.byType(Row));
    final toggle =
        find.descendant(of: option.first, matching: find.byType(Switch));
    await tester.ensureVisible(toggle);
    await tester.pump();
    await tester.tap(toggle);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(BackButton));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('زوالي'), findsNWidgets(PrayerKind.values.length));
    final after = container.read(prayerDayProvider(DateTime(2026, 12, 2)));
    expect(after.maghrib, before.maghrib, reason: 'العرض فقط');
    await _openTab(tester, Icons.access_time_outlined);
    expect(find.text('التوقيت الزوالي'), findsOneWidget);
    await _openTab(tester, Icons.calendar_month_outlined);
    await tester.tap(find.byType(CalendarCell).at(10));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('زوالي'), findsNWidgets(PrayerKind.values.length));
    expect(tester.takeException(), isNull);
    final p = await SharedPreferences.getInstance();
    expect(p.getBool('settings.showSolarTime'), isTrue);
  });

  testWidgets('المحتوى يكبر مع حجم الشاشة', (tester) async {
    Future<double> scaleOn((double, double, double, double) phone) async {
      await tester.pumpWidget(const SizedBox());
      await _pumpShell(tester, phone: phone);
      return tester.renderObject<RenderFitPage>(find.byType(FitPage)).scale;
    }

    final small = await scaleOn((320, 568, 20, 0));
    final medium = await scaleOn((360, 800, 30, 24));
    final large = await scaleOn((440, 956, 62, 34));
    expect(small, lessThan(medium));
    expect(medium, lessThan(large));
  });

  group('بطاقة الصلاة القادمة', () {
    Color frame(WidgetTester tester) {
      final box = tester.widget<Container>(find
          .descendant(
              of: find.byType(NextPrayerCard), matching: find.byType(Container))
          .first);
      return ((box.decoration! as BoxDecoration).border! as Border).top.color;
    }

    testWidgets('إطار «اقتربت الصلاة» تحت 15 دقيقة، ثم الصلاة التالية',
        (tester) async {
      final container = await _pumpShell(tester);
      final next = container.read(nextPrayerProvider);
      expect(next.kind, PrayerKind.asr);
      final ticker =
          container.read(secondTickerProvider.notifier) as _FixedSecond;

      expect(find.text('الصلاة القادمة'), findsOneWidget);
      expect(find.text('العصر'), findsOneWidget);

      ticker.set(next.time.subtract(const Duration(minutes: 15)));
      await tester.pump();
      expect(find.text('اقتربت الصلاة'), findsNothing);
      expect(find.text('المتبقي: ١٥د ٠ث'), findsOneWidget);
      expect(frame(tester), isNot(AppColors.alert));

      ticker.set(next.time.subtract(const Duration(minutes: 14, seconds: 59)));
      await tester.pump();
      expect(find.text('اقتربت الصلاة'), findsOneWidget);
      expect(find.text('المتبقي: ١٤د ٥٩ث'), findsOneWidget);
      expect(frame(tester), AppColors.alert);
      _expectFills(tester, 'مع الإطار');

      ticker.set(next.time);
      await tester.pump();
      expect(find.text('المغرب'), findsOneWidget);
      expect(find.text('اقتربت الصلاة'), findsNothing);
    });

    testWidgets('عدّاد الغروب يختفي حين تكون المغرب هي القادمة',
        (tester) async {
      await _pumpShell(tester);
      expect(find.textContaining('بقي للغروب'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      await _pumpShell(tester, now: DateTime(2026, 12, 2, 16, 0));
      expect(find.text('المغرب'), findsOneWidget);
      expect(find.textContaining('بقي للغروب'), findsNothing);
      _expectFills(tester, 'قبل المغرب');
    });
  });
}
