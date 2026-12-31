import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timer_grobi/core/app_language.dart';
import 'package:timer_grobi/models/location_data.dart';
import 'package:timer_grobi/providers/horizon_provider.dart';
import 'package:timer_grobi/theme.dart';
import 'package:timer_grobi/widgets/horizon_bar.dart';

import '../fake_terrain.dart';
import '../helpers.dart';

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
      {String language = 'ar', Size size = const Size(360, 640)}) async {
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
      overrides: [terrainStoreProvider.overrideWithValue(terrain)],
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
    expect(terrain.asked.last.$2, 4);
    // الأثر معروض ولم يُطبَّق.
    expect(find.textContaining('يتأخّر'), findsOneWidget);
    expect(find.text('بلا تغيير'), findsOneWidget);
    expect(c.read(activeHorizonProvider), isNull);

    await tester.tap(find.text('تطبيق'));
    await tester.pumpAndSettle();
    expect(c.read(activeHorizonProvider)!.floor, 4);
    expect(find.textContaining('المغرب يتأخّر'), findsOneWidget);

    await tester.tap(find.text('تفاصيل'));
    await tester.pumpAndSettle();
    expect(find.text('٤'), findsOneWidget, reason: 'الطابق المحفوظ');
    await tester.ensureVisible(find.text('إيقاف التصحيح'));
    await tester.tap(find.text('إيقاف التصحيح'));
    await tester.pumpAndSettle();
    expect(c.read(activeHorizonProvider), isNull);
    expect(find.text('المواقيت بلا تصحيح أفق'), findsOneWidget);
  });

  testWidgets('تغيير الطابق بعد القياس يُسقط النتيجة القديمة', (tester) async {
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
      await pump(tester, language: language, size: const Size(320, 568));
      await tester.tap(find.byType(TextButton));
      await tester.pumpAndSettle();
      final measure = find.byType(FilledButton);
      await tester.ensureVisible(measure);
      await tester.tap(measure);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining(language == 'ar' ? 'قرب حافة' : 'near an edge'),
          findsOneWidget);
    });
  }
}
