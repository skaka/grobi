import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:timer_grobi/core/horizon.dart';

import '../helpers.dart';

double _minutes(Duration d) => d.inMilliseconds / 60000;

void main() {
  final december = DateTime(2026, 12, 21), june = DateTime(2026, 6, 21);

  test('جهة الشمس: شرقاً تماماً في الاعتدال، وتميل شمالاً صيفاً وجنوباً شتاءً', () {
    expect(sunBearing(0, 0, 0), closeTo(90, 1e-9));
    expect(sunBearing(29.96, -23.44, 0.833), closeTo(116.9, 0.3));
    expect(sunBearing(29.96, 23.44, 0.833), closeTo(62.2, 0.3));
  });

  test('اتجاهات السنة تحيط بكل شروق وغروب، شمال خط الاستواء وجنوبه', () {
    for (final latitude in [-60.0, -34.0, 0.0, 21.4, 37.0, 60.0]) {
      final bearings = yearBearings(latitude);
      for (var declination = -23.44; declination < 23.45; declination += 1.0) {
        for (final depression in [0.833, 3.0]) {
          expect(sunBearing(latitude, declination, depression),
              inInclusiveRange(bearings.first, bearings.last),
              reason: '$latitude $declination');
        }
      }
    }
  });

  test('قمة 1000م فوق البحر ⇒ ~5 دقائق، وأفق مستوٍ ⇒ صفر', () {
    final top = evenHorizon(21.4, 39.8, sunset: 1.097);
    expect(_minutes(top.sunsetDelay(DateTime(2026, 3, 20))), closeTo(4.7, 0.1));
    expect(top.sunriseAdvance(december), Duration.zero);
  });

  test('الاتجاه بحسب الفصل: أفق منخفض جنوب غرب يؤخّر غروب الشتاء وحده', () {
    final bearings = yearBearings(21.4);
    final profile = HorizonProfile(
      latitude: 21.4,
      longitude: 39.8,
      firstBearing: bearings.first,
      sunriseDips: List.filled(bearings.length, 0),
      sunsetDips: [for (final b in bearings) b > 100 ? 1.0 : 0.0],
    );
    expect(_minutes(profile.sunsetDelay(december)), greaterThan(4));
    expect(profile.sunsetDelay(june), Duration.zero);
  });

  test('الشمس تُتبَّع على مسارها: فجوة خلفها أفق أعلى تنتهي عند حدّها', () {
    // تنزل شمس نصف الكرة الشمالي مائلةً نحو الشمال (الزاوية تصغر).
    final bearings = yearBearings(35);
    final start = sunBearing(35, 0, standardHorizonAngle);
    final profile = HorizonProfile(
      latitude: 35,
      longitude: 39.8,
      firstBearing: bearings.first,
      sunriseDips: List.filled(bearings.length, 0),
      sunsetDips: [for (final b in bearings) b > start - 0.6 ? 2.0 : 0.0],
    );
    final delay = profile.shiftMinutes(profile.sunsetDips, 0);
    final full = profile.shiftMinutes(List.filled(bearings.length, 2.0), 0);
    expect(delay, inExclusiveRange(0.5, full * 0.75));
  });

  test('شمس لا تغيب ولا تشرق (منطقة قطبية) ⇒ صفر', () {
    final polar = evenHorizon(80, 20, sunrise: 1, sunset: 1);
    expect(polar.sunsetDelay(june), Duration.zero);
    expect(polar.sunriseAdvance(december), Duration.zero);
  });

  test('الحفظ والاسترجاع: الدقائق نفسها', () {
    final saved = evenHorizon(18.27, 42.365,
        sunrise: 0.12345, sunset: 1.88888, height: const ObserverHeight.meters(95), steady: false);
    final read = HorizonProfile.fromJson(
        jsonDecode(jsonEncode(saved.toJson())) as Map<String, dynamic>);
    expect((read.latitude, read.longitude, read.height, read.steady),
        (18.27, 42.365, const ObserverHeight.meters(95), false));
    for (final day in [december, june]) {
      expect(_minutes(read.sunsetDelay(day)),
          closeTo(_minutes(saved.sunsetDelay(day)), 0.1));
      expect(_minutes(read.sunriseAdvance(day)),
          closeTo(_minutes(saved.sunriseAdvance(day)), 0.1));
    }
    expect(jsonEncode(saved.toJson()).length, lessThan(3000));
  });

  test('الارتفاع فوق الأرض: الطابق 3 أمتار، ويُحفظ كما أُدخل', () {
    expect(const ObserverHeight.floors(10).meters, 30);
    expect(const ObserverHeight.meters(100).meters, 100);
    for (final height in const [
      ObserverHeight.floors(4),
      ObserverHeight.meters(12),
    ]) {
      expect(
          HorizonProfile.fromJson(evenHorizon(21, 42, height: height).toJson())
              .height,
          height);
    }
  });
}
