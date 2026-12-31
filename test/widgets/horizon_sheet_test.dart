import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timer_grobi/core/app_language.dart';
import 'package:timer_grobi/core/horizon.dart';
import 'package:timer_grobi/models/location_data.dart';
import 'package:timer_grobi/providers/horizon_provider.dart';
import 'package:timer_grobi/theme.dart';
import 'package:timer_grobi/widgets/horizon_bar.dart';

import '../fake_terrain.dart';
import '../helpers.dart';

/// قياس يقترح ارتفاعاً من GPS (الموقع في هذه الاختبارات يدوي فلا يُقرأ الارتفاع).
class _Suggesting extends HorizonNotifier {
  final int meters;
  _Suggesting(this.meters);

  @override
  Future<HorizonMeasurement> measure(
      {ObserverHeight height = ObserverHeight.ground,
      void Function(double fraction)? onProgress}) async {
    final m = await super.measure(height: height, onProgress: onProgress);
    return HorizonMeasurement(m.profile, m.uncertainty,
        suggestedMeters: meters);
  }
}

void main() {
  late FakeTerrain terrain;
  setUpAll(() async {
    // خط التطبيق الحقيقي: خط الاختبار الافتراضي مربّعات أعرض من النص الفعلي.
    final loader = FontLoader('Cairo')
      ..addFont(rootBundle.load('assets/fonts/Cairo.ttf'));
    await loader.load();
  });
  setUp(() => terrain = FakeTerrain());
  tearDown(() => AppLanguage.code = 'ar');

  Future<ProviderContainer> pump(WidgetTester tester,
      {String language = 'ar',
      Size size = const Size(360, 640),
      int? suggested}) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);
    // موقع يدوي: القياس لا يحتاج GPS.
    SharedPreferences.setMockInitialValues({
      'location.last': jsonEncode(const LocationData(
              latitude: 18.27,
              longitude: 42.365,
              source: LocationSource.manual)
          .toJson()),
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        terrainStoreProvider.overrideWithValue(terrain),
        if (suggested != null)
          horizonProvider.overrideWith(() => _Suggesting(suggested)),
      ],
      child: localizedApp(
          Theme(
              data: buildAppTheme(),
              child: const Scaffold(body: Column(children: [HorizonBar()]))),
          language: language),
    ));
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(tester.element(find.byType(HorizonBar)));
  }

  testWidgets('قياس ثم عرض ثم تطبيق ثم إيقاف', (tester) async {
    final c = await pump(tester);
    expect(find.text('المواقيت بلا تصحيح أفق'), findsOneWidget);

    await tester.tap(find.text('تصحيح الأفق'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '٤');
    await tester.tap(find.text('قياس الأفق'));
    await tester.pumpAndSettle();
    expect(terrain.asked.last.$2, const ObserverHeight.floors(4));
    // الأثر معروض ولم يُطبَّق.
    expect(find.textContaining('يتأخّر'), findsOneWidget);
    expect(find.text('بلا تغيير'), findsOneWidget);
    expect(c.read(activeHorizonProvider), isNull);

    await tester.tap(find.text('تطبيق'));
    await tester.pumpAndSettle();
    expect(c.read(activeHorizonProvider)!.height,
        const ObserverHeight.floors(4));
    expect(find.textContaining('المغرب يتأخّر'), findsOneWidget);

    await tester.tap(find.text('تفاصيل'));
    await tester.pumpAndSettle();
    expect(find.text('٤'), findsOneWidget, reason: 'الارتفاع المحفوظ');
    await tester.ensureVisible(find.text('إيقاف التصحيح'));
    await tester.tap(find.text('إيقاف التصحيح'));
    await tester.pumpAndSettle();
    expect(c.read(activeHorizonProvider), isNull);
    expect(find.text('المواقيت بلا تصحيح أفق'), findsOneWidget);
  });

  testWidgets('تغيير الارتفاع بعد القياس يُسقط النتيجة القديمة', (tester) async {
    await pump(tester);
    await tester.tap(find.text('تصحيح الأفق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قياس الأفق'));
    await tester.pumpAndSettle();
    expect(find.text('تطبيق'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '٩');
    await tester.pumpAndSettle();
    expect(find.text('تطبيق'), findsNothing);
    expect(find.text('قياس الأفق'), findsOneWidget);
  });

  Future<void> tap(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text));
    await tester.tap(find.text(text));
    await tester.pumpAndSettle();
  }

  testWidgets('GPS يقدّر برجاً: سؤال قبل النتيجة، و«نعم» تحسبه بالمتر',
      (tester) async {
    final c = await pump(tester, suggested: 105);
    await tap(tester, 'تصحيح الأفق');
    await tap(tester, 'قياس الأفق');
    expect(find.textContaining('١٠٥ م'), findsOneWidget);
    expect(find.text('تطبيق'), findsNothing, reason: 'الجواب أولاً');

    await tap(tester, 'نعم، احسبها');
    expect(terrain.asked.last.$2, const ObserverHeight.meters(105));
    expect(find.text('١٠٥'), findsOneWidget);
    await tap(tester, 'تطبيق');
    expect(c.read(activeHorizonProvider)!.height,
        const ObserverHeight.meters(105));

    await tap(tester, 'تفاصيل');
    expect(
        tester
            .widget<SegmentedButton<bool>>(find.byType(SegmentedButton<bool>))
            .selected,
        {false},
        reason: 'محفوظ بالمتر');
  });

  testWidgets('«لا، تجاهلها» تُبقي ما أدخله المستخدم', (tester) async {
    final c = await pump(tester, suggested: 105);
    await tap(tester, 'تصحيح الأفق');
    await tap(tester, 'قياس الأفق');
    await tap(tester, 'لا، تجاهلها');
    await tap(tester, 'تطبيق');
    expect(c.read(activeHorizonProvider)!.height, ObserverHeight.ground);
  });

  testWidgets('إدخال الارتفاع بالمتر', (tester) async {
    await pump(tester);
    await tap(tester, 'تصحيح الأفق');
    await tap(tester, 'متر');
    await tester.enterText(find.byType(TextField), '45');
    await tap(tester, 'قياس الأفق');
    expect(terrain.asked.last.$2, const ObserverHeight.meters(45));
  });

  testWidgets('أفق مستوٍ: لا حاجة للتصحيح', (tester) async {
    terrain.dip = 0;
    await pump(tester);
    await tester.tap(find.text('تصحيح الأفق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قياس الأفق'));
    await tester.pumpAndSettle();
    expect(find.text('بلا تغيير'), findsNWidgets(2));
    await tester.tap(find.text('تطبيق'));
    await tester.pumpAndSettle();
    expect(find.text('الأفق هنا لا يغيّر المواقيت'), findsOneWidget);
  });

  testWidgets('بلا إنترنت: السبب ظاهر، والإعادة ممكنة', (tester) async {
    terrain.online = false;
    await pump(tester);
    await tester.tap(find.text('تصحيح الأفق'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('قياس الأفق'));
    await tester.pumpAndSettle();
    expect(find.textContaining('تعذّر تحميل التضاريس'), findsOneWidget);
    terrain.online = true;
    await tester.tap(find.text('قياس الأفق'));
    await tester.pumpAndSettle();
    expect(find.text('تطبيق'), findsOneWidget);
    expect(find.textContaining('تعذّر تحميل التضاريس'), findsNothing);
  });

  for (final language in ['ar', 'en']) {
    testWidgets('الورقة لا تفيض على شاشة صغيرة بخطّ مكبَّر ($language)',
        (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      terrain.steady = false;
      await pump(tester,
          language: language, size: const Size(320, 568), suggested: 105);
      await tester.tap(find.byType(TextButton));
      await tester.pumpAndSettle();
      final measure = find.byType(FilledButton);
      await tester.ensureVisible(measure);
      await tester.tap(measure);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final ignore =
          find.text(language == 'ar' ? 'لا، تجاهلها' : 'No, ignore it');
      await tester.ensureVisible(ignore);
      await tester.tap(ignore);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining(language == 'ar' ? 'قرب حافة' : 'near an edge'),
          findsOneWidget);
    });
  }
}
