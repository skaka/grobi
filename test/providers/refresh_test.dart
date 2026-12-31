import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timer_grobi/models/altitude_reading.dart';
import 'package:timer_grobi/models/location_data.dart';
import 'package:timer_grobi/providers/altitude_provider.dart';
import 'package:timer_grobi/providers/location_provider.dart';
import 'package:timer_grobi/screens/main_shell.dart';
import 'package:timer_grobi/theme.dart';

import '../helpers.dart';

/// متى تُؤخذ قراءات الموقع والارتفاع: كل فتح للتطبيق، وكل 3 كم وهو مفتوح.
void main() {
  Map<String, Object?> position(double latitude) => {
        'latitude': latitude,
        'longitude': 46.6753,
        'timestamp': 0,
        'accuracy': 5.0,
      };

  testWidgets('كل فتح، وكل 3 كم، ولا متابعة في الخلفية', (tester) async {
    var fixes = 0, reads = 0, listeners = 0;
    MockStreamHandlerEventSink? moves;
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
        const MethodChannel('flutter.baseflow.com/geolocator'), (call) async {
      if (call.method == 'getCurrentPosition') fixes++;
      return switch (call.method) {
        'isLocationServiceEnabled' => true,
        'checkPermission' => 2, // whileInUse
        'getLocationAccuracy' => 1, // precise
        'getCurrentPosition' => position(24.7136),
        _ => null,
      };
    });
    messenger.setMockStreamHandler(
        const EventChannel('flutter.baseflow.com/geolocator_updates'),
        MockStreamHandler.inline(onListen: (_, sink) {
          listeners++;
          moves = sink;
        }, onCancel: (_) {
          listeners--;
        }));
    SharedPreferences.setMockInitialValues({
      'location.last': jsonEncode(
          const LocationData(latitude: 24.7136, longitude: 46.6753).toJson()),
      'location.permissionAsked': true,
      'settings.autoHeight': true,
    });
    await tester.pumpWidget(ProviderScope(
      overrides: [
        altitudeReaderProvider.overrideWithValue(() async {
          reads++;
          return const AltitudeReading(
              meters: 612, accuracy: 4, latitude: 24.7136, longitude: 46.6753);
        }),
      ],
      child: localizedApp(
          Theme(data: buildAppTheme(), child: const MainShell())),
    ));
    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    await settle();
    expect((fixes, reads, listeners), (1, 1, 1), reason: 'الإقلاع');
    final c = ProviderScope.containerOf(tester.element(find.byType(MainShell)));

    // حركة داخل 3 كم لا تغيّر شيئاً؛ وبعدها قراءة جديدة للموقع والارتفاع.
    moves!.success(position(24.7136 + 0.02)); // 2.2 كم
    await settle();
    expect(c.read(locationProvider).latitude, 24.7136);
    expect(reads, 1);
    moves!.success(position(24.7136 + 0.026)); // 2.9 كم
    await settle();
    expect(c.read(locationProvider).latitude, 24.7136 + 0.026);
    expect(reads, 2);

    // نافذة إذن (inactive فقط) ليست خروجاً.
    final binding = tester.binding;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect((fixes, reads), (1, 2));

    // خروج ثم عودة: لا متابعة في الخلفية، وقراءة جديدة عند الفتح.
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await settle();
    expect(listeners, 0);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect((fixes, reads, listeners), (2, 3, 1), reason: 'فتح ثانٍ');

    // مدينة يدوية: لا يغيّرها فتح التطبيق ولا الحركة.
    c.read(locationProvider.notifier).setManual(30.0444, 31.2357);
    await settle();
    expect(listeners, 0);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settle();
    expect(c.read(locationProvider).isManual, isTrue);
    expect((fixes, reads), (2, 3));

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 6));
  });
}
