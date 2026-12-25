import '../models/day_times.dart';
import 'ghuroubi_clock.dart';

/// المدة التي تُعدّ الصلاة قبلها «قريبة» فتُميَّز بطاقتها بإطار.
const kPrayerSoonThreshold = Duration(minutes: 15);

/// الصلاة المفروضة القادمة ووقتاها (المدني والغروبي). الشروق ليس صلاة.
class NextPrayer {
  final PrayerKind kind;

  /// وقتها بتوقيت الجهاز.
  final DateTime time;

  /// وقتها بالساعة الغروبية (`H:MM`، المغرب = 12:00).
  final String ghuroubi;

  const NextPrayer(
      {required this.kind, required this.time, required this.ghuroubi});

  /// المتبقّي حتى دخول الوقت (لا ينزل عن الصفر).
  Duration remainingAt(DateTime now) {
    final d = time.difference(now);
    return d.isNegative ? Duration.zero : d;
  }

  /// هل بقي **أقل من** ربع ساعة؟
  bool isSoonAt(DateTime now) => remainingAt(now) < kPrayerSoonThreshold;

  @override
  bool operator ==(Object other) =>
      other is NextPrayer &&
      other.kind == kind &&
      other.time == time &&
      other.ghuroubi == ghuroubi;

  @override
  int get hashCode => Object.hash(kind, time, ghuroubi);
}

/// الصلاة القادمة بعد [now]؛ وبعد العشاء فجر الغد. لحظة دخول الوقت تنتقل للتالية.
NextPrayer nextPrayerAt(
  DateTime now, {
  required DayTimes yesterday,
  required DayTimes today,
  required DayTimes tomorrow,
}) {
  NextPrayer build(PrayerKind kind, DateTime time) => NextPrayer(
        kind: kind,
        time: time,
        ghuroubi: ghuroubiTimeOf(time,
            yesterdayMaghrib: yesterday.maghrib, todayMaghrib: today.maghrib),
      );

  for (final e in today.ordered) {
    if (e.key.isSalah && e.value.isAfter(now)) return build(e.key, e.value);
  }
  return build(PrayerKind.fajr, tomorrow.fajr);
}

/// وقت [time] بالساعة الغروبية: المنقضي منذ الغروب السابق له (المغرب نفسه = 12:00).
String ghuroubiTimeOf(
  DateTime time, {
  required DateTime yesterdayMaghrib,
  required DateTime todayMaghrib,
}) {
  final lastSunset =
      time.isBefore(todayMaghrib) ? yesterdayMaghrib : todayMaghrib;
  return GhuroubiClock(
    sinceSunset: time.difference(lastSunset),
    untilNextSunset: Duration.zero,
    isDaytime: false,
  ).format();
}
