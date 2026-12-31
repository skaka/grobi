import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timer_grobi/core/astronomy.dart';
import 'package:timer_grobi/core/cities.dart';
import 'package:timer_grobi/core/elevation.dart';
import 'package:timer_grobi/core/prayer_service.dart';
import 'package:timer_grobi/models/location_data.dart';

void main() {
  const riyadh = LocationData(latitude: 24.7136, longitude: 46.6753);
  const mecca = LocationData(latitude: 21.4225, longitude: 39.8262);
  const jeddah = LocationData(latitude: 21.4858, longitude: 39.1925);
  const method = CalculationMethod.umm_al_qura;

  /// لحظة بلوغ الشمس انخفاض [depression] بالثواني، محسوبة من `astronomy.dart`
  /// باستقلال عن `adhan` (الاتفاق بينهما ~3 ثوانٍ).
  DateTime sunEvent(LocationData loc, DateTime date, double depression,
      {required bool setting}) {
    final midnight = DateTime.utc(date.year, date.month, date.day);
    DateTime at(double hours) =>
        midnight.add(Duration(milliseconds: (hours * 3600000).round()));
    final noon = 12 - loc.longitude / 15;
    var t = at(noon);
    for (var i = 0; i < 4; i++) {
      final h = hourAngle(depression, loc.latitude, solarDeclination(t)) / 15;
      t = at(noon - equationOfTime(t) / 60 + (setting ? h : -h));
    }
    return t;
  }

  // المعروض بعد الحدث المحسوب بأقل من دقيقة، ولا يسبقه.
  const slack = 5; // ثوانٍ: فرق الخوارزميتين
  // المقارنة بساعة الحائط: في الساعة المكرّرة (تأخير التوقيت الصيفي) يُرجع adhan
  // أولى اللحظتين، والمعروض واحد. لا يقع إلا لمدينة خارج منطقة الجهاز الزمنية.
  DateTime wall(DateTime t) {
    final l = t.toLocal();
    return DateTime.utc(l.year, l.month, l.day, l.hour, l.minute, l.second,
        l.millisecond);
  }

  void expectRoundedUp(DateTime shown, DateTime exact, String reason) {
    expect(shown.second, 0, reason: reason);
    expect(wall(shown).difference(wall(exact)).inMilliseconds / 1000,
        inInclusiveRange(-slack, 60 + slack),
        reason: reason);
  }

  group('الثواني تُرفع إلى الدقيقة التالية', () {
    for (final entry in {'الرياض': riyadh, 'مكة': mecca, 'جدة': jeddah}.entries) {
      test('كل أيام السنة، بلا ارتفاع: ${entry.key}', () {
        final loc = entry.value;
        for (var i = 0; i < 365; i++) {
          final day = DateTime(2026, 1, 1 + i);
          final t = computeDayTimes(loc, day, method);
          expectRoundedUp(
              t.fajr, sunEvent(loc, day, 18.5, setting: false), 'فجر $day');
          expectRoundedUp(t.sunrise,
              sunEvent(loc, day, 50 / 60, setting: false), 'شروق $day');
          expectRoundedUp(t.maghrib,
              sunEvent(loc, day, 50 / 60, setting: true), 'مغرب $day');
        }
      });
    }

    test('كل الأوقات في كل الطرق: دقيقة adhan نفسها أو التي بعدها', () {
      for (final m in supportedMethods) {
        final minutes = <int>{};
        for (var i = 0; i < 365; i += 5) {
          final day = DateTime(2026, 1, 1 + i);
          final ours = computeDayTimes(riyadh, day, m);
          final ref = PrayerTimes(
              Coordinates(riyadh.latitude, riyadh.longitude),
              DateComponents.from(day),
              m.getParameters());
          for (final (a, b) in [
            (ours.fajr, ref.fajr),
            (ours.sunrise, ref.sunrise),
            (ours.dhuhr, ref.dhuhr),
            (ours.asr, ref.asr),
            (ours.maghrib, ref.maghrib),
            // رمضان أم القرى +30: مختبَر أدناه.
            if (m != method) (ours.isha, ref.isha),
          ]) {
            expect(a.difference(b).inSeconds, anyOf(0, 60),
                reason: '${m.name} $day');
            minutes.add(a.difference(b).inMinutes);
          }
        }
        expect(minutes, {0, 1}, reason: m.name);
      }
    });

    test('مثال: مغرب الرياض 2026-02-18 المحسوب 17:49:27 ⇐ 17:50', () {
      final t = computeDayTimes(riyadh, DateTime(2026, 2, 18), method);
      final utc = t.maghrib.toUtc();
      expect((utc.hour + 3, utc.minute), (17, 50));
      // أول رمضان 1447: العشاء = المغرب + 120.
      expect(t.isha.difference(t.maghrib).inMinutes, 120);
    });

    test('مغرب الرياض بلا ارتفاع = المنشور في موقع أم القرى', () {
      final city = cityById('sa/riyadh')!;
      final loc =
          LocationData(latitude: city.latitude, longitude: city.longitude);
      // من ummulqura.org.sa لإحداثياته (24.67، 46.69)، 2026.
      const official = {
        (1, 15): '17:26',
        (2, 18): '17:50',
        (3, 15): '18:03',
        (4, 15): '18:16',
        (5, 15): '18:30',
        (6, 15): '18:44',
        (7, 15): '18:45',
        (8, 15): '18:28',
        (11, 15): '17:07',
        (12, 29): '17:14',
      };
      for (final MapEntry(key: (month, day), :value) in official.entries) {
        final utc = computeDayTimes(loc, DateTime(2026, month, day), method)
            .maghrib
            .toUtc();
        expect('${utc.hour + 3}:${utc.minute.toString().padLeft(2, '0')}',
            value,
            reason: '$day/$month');
      }
    });

    test('ارتفاع GPS المخزّن في الموقع لا يؤثّر وحده في المواقيت', () {
      final date = DateTime(2026, 2, 18);
      final plain = computeDayTimes(riyadh, date, method);
      final withAltitude = computeDayTimes(
          const LocationData(
              latitude: 24.7136, longitude: 46.6753, altitude: 612),
          date,
          method);
      expect(withAltitude.maghrib, plain.maghrib);
      expect(withAltitude.sunrise, plain.sunrise);
    });
  });

  group('مع الارتفاع', () {
    final date = DateTime(2026, 3, 20);
    final low = computeDayTimes(mecca, date, method);
    final top = computeDayTimes(mecca, date, method, horizonHeight: 1500);

    test('مكة 277م ⇒ المغرب يتأخّر ~2.5 دقيقة (مقرَّبة للأعلى)', () {
      final t = computeDayTimes(mecca, date, method, horizonHeight: 277);
      final shift = t.maghrib.difference(low.maghrib).inMinutes;
      expect(shift, inInclusiveRange(2, 3));
      expect(t.maghrib.second, 0);
    });

    test('المغرب يتأخّر والشروق يتقدّم', () {
      expect(top.maghrib.isAfter(low.maghrib), isTrue);
      expect(top.sunrise.isBefore(low.sunrise), isTrue);
    });

    test('الفجر والظهر والعصر لا تتأثّر', () {
      expect(top.fajr, low.fajr);
      expect(top.dhuhr, low.dhuhr);
      expect(top.asr, low.asr);
    });

    test('العشاء الفاصلي في أم القرى يتبع المغرب', () {
      expect(top.isha.difference(top.maghrib), low.isha.difference(low.maghrib));
    });

    test('إزاحة المغرب ضمن المدى المتوقّع لـ1500م (~6 دقائق)', () {
      final shift = top.maghrib.difference(low.maghrib).inMinutes;
      expect(shift, inInclusiveRange(4, 9));
    });

    // التصحيح يُضاف قبل الرفع لا بعده. كان يُضاف إلى دقيقة adhan المقرَّبة ثم
    // يُقرَّب ثانيةً (−28 إلى +88 ثانية).
    for (final h in [5.0, 300.0, 1500.0]) {
      test('رفع واحد طوال السنة عند $hم: المغرب لا يسبق الغروب', () {
        for (final loc in [riyadh, mecca]) {
          for (var i = 0; i < 365; i++) {
            final day = DateTime(2026, 1, 1 + i);
            final t = computeDayTimes(loc, day, method, horizonHeight: h);
            final dt = Duration(
                milliseconds:
                    (elevationDeltaMinutes(loc.latitude, day, h) * 60000)
                        .round());
            final set = sunEvent(loc, day, 50 / 60, setting: true).add(dt);
            final rise =
                sunEvent(loc, day, 50 / 60, setting: false).subtract(dt);
            expectRoundedUp(t.maghrib, set, 'مغرب $day');
            expectRoundedUp(t.sunrise, rise, 'شروق $day');
          }
        }
      });
    }

    test('رفع واحد في كل الطرق (دقائق الطريقة وزاوية مغرب طهران محفوظة)', () {
      for (final m in supportedMethods) {
        final params = m.getParameters();
        for (var month = 1; month <= 12; month++) {
          final day = DateTime(2026, month, 5);
          final t = computeDayTimes(riyadh, day, m, horizonHeight: 300);
          final dt = Duration(
              milliseconds:
                  (elevationDeltaMinutes(riyadh.latitude, day, 300) * 60000)
                      .round());
          final set = sunEvent(riyadh, day, params.maghribAngle ?? 50 / 60,
                  setting: true)
              .add(dt + Duration(minutes: params.methodAdjustments.maghrib));
          final rise = sunEvent(riyadh, day, 50 / 60, setting: false)
              .subtract(dt - Duration(minutes: params.methodAdjustments.sunrise));
          expectRoundedUp(t.maghrib, set, 'مغرب ${m.name} $day');
          expectRoundedUp(t.sunrise, rise, 'شروق ${m.name} $day');
        }
      }
    });

    test('العشاء الفاصلي = المغرب المعروض + 90 كل يوم؛ والزاوي لا يتأثّر', () {
      for (var i = 0; i < 365; i++) {
        final day = DateTime(2026, 1, 1 + i);
        final qatar = computeDayTimes(riyadh, day, CalculationMethod.qatar,
            horizonHeight: 300);
        expect(qatar.isha.difference(qatar.maghrib).inMinutes, 90,
            reason: '$day');
        const angular = CalculationMethod.egyptian;
        expect(
            computeDayTimes(riyadh, day, angular, horizonHeight: 300).isha,
            computeDayTimes(riyadh, day, angular).isha,
            reason: '$day');
      }
    });
  });

  group('منتصف الليل الشرعي', () {
    test('منتصف ما بين المغرب المعروض وفجر الغد كل يوم (أم القرى)', () {
      for (final h in [0.0, 612.0]) {
        for (var i = 0; i < 365; i++) {
          final day = DateTime(2026, 1, 1 + i);
          final t = computeDayTimes(riyadh, day, method, horizonHeight: h);
          final fajr =
              computeDayTimes(riyadh, DateTime(2026, 1, 2 + i), method).fajr;
          final before = t.midnight.difference(t.maghrib);
          final after = fajr.difference(t.midnight);
          // دقيقة واحدة حين يكون طول الليل فردياً (نصف دقيقة تُرفع).
          expect((before - after).inMinutes, inInclusiveRange(0, 1),
              reason: '$day');
        }
      }
    });

    test('مثال: الرياض 2026-12-29', () {
      final t = computeDayTimes(riyadh, DateTime(2026, 12, 29), method);
      final fajr = computeDayTimes(riyadh, DateTime(2026, 12, 30), method).fajr;
      String hm(DateTime d) {
        final r = d.toUtc().add(const Duration(hours: 3));
        return '${r.hour}:${r.minute}';
      }

      expect((hm(t.maghrib), hm(fajr), hm(t.midnight)),
          ('17:14', '5:14', '23:14'));
    });

    test('من الغروب نفسه لا من المغرب المؤخَّر (تركيا ودبي وطهران)', () {
      // رابطة العالم الإسلامي بلا دقائق مضافة: مغربها = الغروب.
      const mwl = CalculationMethod.muslim_world_league;
      for (final h in [0.0, 612.0]) {
        final day = DateTime(2026, 6, 21);
        final sunset =
            computeDayTimes(riyadh, day, mwl, horizonHeight: h).maghrib;
        for (final m in supportedMethods) {
          final t = computeDayTimes(riyadh, day, m, horizonHeight: h);
          final fajr = computeDayTimes(riyadh, DateTime(2026, 6, 22), m).fajr;
          final expected = sunset.add(fajr.difference(sunset) ~/ 2);
          expect(t.midnight.difference(expected).inSeconds,
              inInclusiveRange(0, 59),
              reason: '${m.name} h=$h');
        }
      }
    });
  });

  group('عشاء أم القرى الفاصلي (90/120 دقيقة)', () {
    test('خارج رمضان = المغرب + 90 دقيقة', () {
      final t = computeDayTimes(mecca, DateTime(2025, 6, 15), method);
      expect(t.isha.difference(t.maghrib).inMinutes, 90);
    });

    test('في رمضان = المغرب + 120 دقيقة', () {
      // 2025-03-15 يقع داخل رمضان 1446 (بدأ 2025-03-01).
      final t = computeDayTimes(mecca, DateTime(2025, 3, 15), method);
      expect(t.isha.difference(t.maghrib).inMinutes, 120);
    });
  });
}
