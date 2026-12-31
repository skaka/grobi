import 'package:flutter_test/flutter_test.dart';
import 'package:timer_grobi/core/next_prayer.dart';
import 'package:timer_grobi/models/day_times.dart';

DayTimes _day(int day) => DayTimes(
      fajr: DateTime(2026, 1, day, 5, 30),
      sunrise: DateTime(2026, 1, day, 6, 50),
      dhuhr: DateTime(2026, 1, day, 12, 10),
      asr: DateTime(2026, 1, day, 15, 20),
      maghrib: DateTime(2026, 1, day, 17, 30),
      isha: DateTime(2026, 1, day, 19, 0),
      midnight: DateTime(2026, 1, day, 23, 30),
    );

NextPrayer _at(int h, int m, [int s = 0]) => nextPrayerAt(
      DateTime(2026, 1, 10, h, m, s),
      yesterday: _day(9),
      today: _day(10),
      tomorrow: _day(11),
    );

void main() {
  test('الصلاة القادمة على مدار اليوم — الشروق ليس صلاة', () {
    expect(_at(1, 0).kind, PrayerKind.fajr);
    expect(_at(6, 0).kind, PrayerKind.dhuhr);
    expect(_at(13, 0).kind, PrayerKind.asr);
    expect(_at(16, 0).kind, PrayerKind.maghrib);
    expect(_at(18, 0).kind, PrayerKind.isha);
  });

  test('منتصف الليل ليس صلاة: بعد العشاء ينتظر الفجر لا منتصف الليل', () {
    expect(_at(23, 0).kind, PrayerKind.fajr);
    expect(_day(10).ordered.last.key, PrayerKind.midnight);
  });

  test('بعد العشاء ⇒ فجر الغد، ووقته الغروبي من مغرب اليوم', () {
    final next = _at(20, 0);
    expect(next.kind, PrayerKind.fajr);
    expect(next.time, DateTime(2026, 1, 11, 5, 30));
    expect(next.ghuroubi, '12:00'); // 17:30 → 05:30 = 12 ساعة
  });

  test('الوقت الغروبي: المغرب 12:00، والعشاء بعده بساعة ونصف', () {
    expect(_at(16, 0).ghuroubi, '12:00');
    expect(_at(18, 0).ghuroubi, '1:30');
    expect(_at(13, 0).ghuroubi, '9:50'); // من مغرب الأمس
  });

  test('تنتقل للصلاة التالية لحظة دخول الوقت', () {
    expect(_at(12, 9, 59).kind, PrayerKind.dhuhr);
    expect(_at(12, 10).kind, PrayerKind.asr);
  });

  test('«قريبة» حين يبقى أقل من 15 دقيقة تماماً', () {
    final dhuhr = _at(11, 0);
    expect(dhuhr.isSoonAt(DateTime(2026, 1, 10, 11, 54, 59)), isFalse);
    expect(dhuhr.isSoonAt(DateTime(2026, 1, 10, 11, 55)), isFalse);
    expect(dhuhr.isSoonAt(DateTime(2026, 1, 10, 11, 55, 1)), isTrue);
    expect(dhuhr.remainingAt(DateTime(2026, 1, 10, 13)), Duration.zero);
  });
}
