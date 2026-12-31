import 'package:adhan/adhan.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timer_grobi/core/astronomy.dart';
import 'package:timer_grobi/core/cities.dart';
import 'package:timer_grobi/core/horizon.dart';
import 'package:timer_grobi/core/prayer_service.dart';
import 'package:timer_grobi/models/location_data.dart';

import '../helpers.dart';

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

  /// أفق يرى منه الراصد الشمس [dip] درجة تحت الأفق المستوي في الجهتين.
  HorizonProfile lower(LocationData loc, double dip) =>
      evenHorizon(loc.latitude, loc.longitude, sunrise: dip, sunset: dip);

  // المعروض بعد الحدث المحسوب بأقل من دقيقة، ولا يسبقه — والشروق بالعكس.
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

  void expectRoundedDown(DateTime shown, DateTime exact, String reason) {
    expect(shown.second, 0, reason: reason);
    expect(wall(exact).difference(wall(shown)).inMilliseconds / 1000,
        inInclusiveRange(-slack, 60 + slack),
        reason: reason);
  }

  group('الثواني تُرفع إلى الدقيقة التالية، وتُنزَل في الشروق', () {
    for (final entry in {'الرياض': riyadh, 'مكة': mecca, 'جدة': jeddah}.entries) {
      test('كل أيام السنة، بلا ارتفاع: ${entry.key}', () {
        final loc = entry.value;
        for (var i = 0; i < 365; i++) {
          final day = DateTime(2026, 1, 1 + i);
          final t = computeDayTimes(loc, day, method);
          expectRoundedUp(
              t.fajr, sunEvent(loc, day, 18.5, setting: false), 'فجر $day');
          expectRoundedDown(t.sunrise,
              sunEvent(loc, day, 50 / 60, setting: false), 'شروق $day');
          expectRoundedUp(t.maghrib,
              sunEvent(loc, day, 50 / 60, setting: true), 'مغرب $day');
        }
      });
    }

    test('كل الأوقات في كل الطرق: دقيقة adhan نفسها أو التي بعدها، أو قبلها للشروق',
        () {
      for (final m in supportedMethods) {
        final minutes = <int>{}, sunrise = <int>{};
        for (var i = 0; i < 365; i += 5) {
          final day = DateTime(2026, 1, 1 + i);
          final ours = computeDayTimes(riyadh, day, m);
          final ref = PrayerTimes(
              Coordinates(riyadh.latitude, riyadh.longitude),
              DateComponents.from(day),
              m.getParameters());
          for (final (a, b) in [
            (ours.fajr, ref.fajr),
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
          final early = ref.sunrise.difference(ours.sunrise);
          expect(early.inSeconds, anyOf(0, 60), reason: '${m.name} $day');
          sunrise.add(early.inMinutes);
        }
        expect(minutes, {0, 1}, reason: m.name);
        expect(sunrise, {0, 1}, reason: m.name);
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
  });

  // من خادم تقويم أم القرى الرسمي لإحداثياته، 2026: منتصف كل شهر. يطابقه التطبيق في
  // ~95% من أيام السنة، وفي بقيتها يحيد الجدول عن الشروق المحسوب حتى نصف دقيقة.
  // منها في الرياض: 15/9 منشور 5:38 والمحسوب 5:39:18، و15/10 منشور 5:50 والمحسوب
  // 5:51:06؛ فالمتوقّع فيهما هنا المحسوب.
  for (final (name, loc, official) in [
    (
      'سكاكا',
      const LocationData(latitude: 29.97, longitude: 40.20),
      ['7:15', '6:59', '6:29', '5:52', '5:26', '5:17', //
        '5:28', '5:46', '6:03', '6:20', '6:44', '7:07'],
    ),
    (
      'الرياض',
      const LocationData(latitude: 24.67, longitude: 46.69),
      ['6:39', '6:27', '6:02', '5:31', '5:09', '5:03', //
        '5:13', '5:27', '5:39', '5:51', '6:09', '6:29'],
    ),
  ]) {
    test('شروق $name كالمنشور في تقويم أم القرى', () {
      for (var month = 1; month <= 12; month++) {
        final utc = computeDayTimes(loc, DateTime(2026, month, 15), method)
            .sunrise
            .toUtc();
        expect('${utc.hour + 3}:${utc.minute.toString().padLeft(2, '0')}',
            official[month - 1],
            reason: '15/$month');
      }
    });
  }

  group('مع أفق أخفض من الراصد', () {
    final date = DateTime(2026, 3, 20);
    final flat = computeDayTimes(mecca, date, method);
    final top = computeDayTimes(mecca, date, method, horizon: lower(mecca, 1.3));

    test('المغرب يتأخّر والشروق يتقدّم ~6 دقائق', () {
      expect(top.maghrib.difference(flat.maghrib).inMinutes,
          inInclusiveRange(5, 7));
      expect(flat.sunrise.difference(top.sunrise).inMinutes,
          inInclusiveRange(5, 7));
    });

    test('الفجر والظهر والعصر لا تتأثّر', () {
      expect(top.fajr, flat.fajr);
      expect(top.dhuhr, flat.dhuhr);
      expect(top.asr, flat.asr);
    });

    test('العشاء الفاصلي في أم القرى يتبع المغرب', () {
      expect(
          top.isha.difference(top.maghrib), flat.isha.difference(flat.maghrib));
    });

    test('كل جهة مستقلة: أفق منخفض غرباً لا يغيّر الشروق، والعكس', () {
      final west = computeDayTimes(mecca, date, method,
          horizon: evenHorizon(mecca.latitude, mecca.longitude, sunset: 1.3));
      expect(west.maghrib, top.maghrib);
      expect(west.sunrise, flat.sunrise);
      final east = computeDayTimes(mecca, date, method,
          horizon: evenHorizon(mecca.latitude, mecca.longitude, sunrise: 1.3));
      expect(east.maghrib, flat.maghrib);
      expect(east.sunrise, top.sunrise);
    });

    test('أفق مستوٍ = بلا تصحيح', () {
      final t = computeDayTimes(mecca, date, method, horizon: lower(mecca, 0));
      expect((t.sunrise, t.maghrib), (flat.sunrise, flat.maghrib));
    });

    // التصحيح يُضاف قبل التقريب لا بعده. كان يُضاف إلى دقيقة adhan المقرَّبة ثم
    // يُقرَّب ثانيةً (−28 إلى +88 ثانية).
    for (final dip in [0.08, 0.6, 1.9]) {
      test('تقريب واحد طوال السنة عند انخفاض $dip°: المغرب لا يسبق الغروب', () {
        for (final loc in [riyadh, mecca]) {
          for (var i = 0; i < 365; i++) {
            final day = DateTime(2026, 1, 1 + i);
            final t =
                computeDayTimes(loc, day, method, horizon: lower(loc, dip));
            expectRoundedUp(t.maghrib,
                sunEvent(loc, day, 50 / 60 + dip, setting: true), 'مغرب $day');
            expectRoundedDown(t.sunrise,
                sunEvent(loc, day, 50 / 60 + dip, setting: false), 'شروق $day');
          }
        }
      });
    }

    test('تقريب واحد في كل الطرق (دقائق الطريقة وزاوية مغرب طهران محفوظة)', () {
      for (final m in supportedMethods) {
        final params = m.getParameters();
        for (var month = 1; month <= 12; month++) {
          final day = DateTime(2026, month, 5);
          final horizon = lower(riyadh, 0.6);
          final t = computeDayTimes(riyadh, day, m, horizon: horizon);
          final set = sunEvent(riyadh, day, params.maghribAngle ?? 50 / 60,
                  setting: true)
              .add(horizon.sunsetDelay(day) +
                  Duration(minutes: params.methodAdjustments.maghrib));
          final rise = sunEvent(riyadh, day, 50 / 60, setting: false).subtract(
              horizon.sunriseAdvance(day) -
                  Duration(minutes: params.methodAdjustments.sunrise));
          expectRoundedUp(t.maghrib, set, 'مغرب ${m.name} $day');
          expectRoundedDown(t.sunrise, rise, 'شروق ${m.name} $day');
        }
      }
    });

    test('العشاء الفاصلي = المغرب المعروض + 90 كل يوم؛ والزاوي لا يتأثّر', () {
      for (var i = 0; i < 365; i++) {
        final day = DateTime(2026, 1, 1 + i);
        final qatar = computeDayTimes(riyadh, day, CalculationMethod.qatar,
            horizon: lower(riyadh, 0.6));
        expect(qatar.isha.difference(qatar.maghrib).inMinutes, 90,
            reason: '$day');
        const angular = CalculationMethod.egyptian;
        expect(
            computeDayTimes(riyadh, day, angular, horizon: lower(riyadh, 0.6))
                .isha,
            computeDayTimes(riyadh, day, angular).isha,
            reason: '$day');
      }
    });
  });

  group('منتصف الليل الشرعي', () {
    test('منتصف ما بين المغرب المعروض وفجر الغد كل يوم (أم القرى)', () {
      for (final dip in [0.0, 0.86]) {
        for (var i = 0; i < 365; i++) {
          final day = DateTime(2026, 1, 1 + i);
          final t = computeDayTimes(riyadh, day, method,
              horizon: lower(riyadh, dip));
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
      for (final dip in [0.0, 0.86]) {
        final day = DateTime(2026, 6, 21);
        final sunset =
            computeDayTimes(riyadh, day, mwl, horizon: lower(riyadh, dip))
                .maghrib;
        for (final m in supportedMethods) {
          final t = computeDayTimes(riyadh, day, m,
              horizon: lower(riyadh, dip));
          final fajr = computeDayTimes(riyadh, DateTime(2026, 6, 22), m).fajr;
          final expected = sunset.add(fajr.difference(sunset) ~/ 2);
          expect(t.midnight.difference(expected).inSeconds,
              inInclusiveRange(0, 59),
              reason: '${m.name} $dip°');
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
