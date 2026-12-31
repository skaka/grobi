import 'package:adhan/adhan.dart';

import '../models/day_times.dart';
import '../models/location_data.dart';
import 'date_utils.dart';
import 'elevation.dart';
import 'umm_alqura_corrections.dart';

/// يحسب مواقيت يوم [date] لموقع [loc] بطريقة [method].
///
/// **الثواني تُرفع دائماً إلى الدقيقة التالية** (5:22:44 ⇐ 5:23) في كل الأوقات، فلا
/// يُعرض وقت قبل لحظته المحسوبة.
///
/// [horizonHeight] = الارتفاع بالمتر (0 = بلا تصحيح)، من الجوال أو إدخال يدوي
/// (`effectiveHeightProvider`). انخفاض الأفق المرئي يخصّ **رؤية قرص الشمس** فقط:
/// **الشروق `−Δt` والمغرب `+Δt`**؛ أمّا الفجر والعشاء (زاويتا شفق) والعصر (نسبة
/// ظلّ) والظهر (الزوال) فلا تتأثّر، والعشاء الفاصلي (أم القرى/قطر) يتبع المغرب.
/// جداول أم القرى لا تحتسب الارتفاع، فالمغرب معه يتأخّر عنها (الرياض: ~4 دقائق).
///
/// وفي أم القرى يكون العشاء = المغرب + 90 دقيقة، **و120 دقيقة في رمضان** رسمياً؛
/// نحدِّد رمضان من التاريخ الهجري لليلة التي تبدأ بمغرب [date] (مع [hijriAdjust]).
///
/// ومنتصف الليل الشرعي = منتصف ما بين **غروب** [date] وفجر الغد في الموقع نفسه.
DayTimes computeDayTimes(
  LocationData loc,
  DateTime date,
  CalculationMethod method, {
  int hijriAdjust = 0,
  Map<int, int> adjustments = const {},
  double horizonHeight = 0,
}) {
  final params = method.getParameters();
  final pt = _timesRoundedUp(loc, date, params);

  // التصحيح يُضاف قبل الرفع إلى الدقيقة لا بعده، فيُقرَّب الوقت مرة واحدة.
  final dt = Duration(
      milliseconds:
          (elevationDeltaMinutes(loc.latitude, date, horizonHeight) * 60000)
              .round());
  final maghrib = _timesRoundedUp(loc, date, params, shift: dt).maghrib;
  final sunrise = _timesRoundedUp(loc, date, params, shift: -dt).sunrise;

  // الغروب نفسه: يسبق المغرب في الطرق التي تضيف إليه دقائق (دبي، تركيا…) أو تجعله
  // بزاوية شفق (طهران).
  final sunset = _timesRoundedUp(
          loc, date, method.getParameters()..maghribAngle = null, shift: dt)
      .maghrib
      .subtract(Duration(
          minutes:
              params.adjustments.maghrib + params.methodAdjustments.maghrib));
  final nextFajr = _timesRoundedUp(loc, addDays(date, 1), params).fajr;

  // عشاء رمضان في أم القرى: +30 دقيقة (90 ⇐ 120). العشاء يقع بعد مغرب [date]
  // فيخصّ اليوم الإسلامي الذي يبدأ بذلك المغرب (= هجري اليوم التقويمي التالي).
  var ramadanExtra = Duration.zero;
  if (method == CalculationMethod.umm_al_qura) {
    final islamicEvening = correctedHijri(addDays(date, 1), adjustments,
        manualAdjust: hijriAdjust);
    if (islamicEvening.hMonth == 9) ramadanExtra = const Duration(minutes: 30);
  }
  // العشاء الفاصلي (ishaInterval > 0) يُعدّ من المغرب المعروض؛ والزاوي مستقل عنه.
  final isha = params.ishaInterval > 0
      ? maghrib.add(Duration(minutes: params.ishaInterval))
      : pt.isha;

  return DayTimes(
    fajr: pt.fajr,
    sunrise: sunrise,
    dhuhr: pt.dhuhr,
    asr: pt.asr,
    maghrib: maghrib,
    isha: isha.add(ramadanExtra),
    midnight: _ceilMinute(sunset.add(nextFajr.difference(sunset) ~/ 2)),
  );
}

/// مواقيت `adhan` مزاحةً بـ[shift] ثم **مرفوعةً إلى الدقيقة التالية**.
///
/// `adhan` يقرّب لأقرب دقيقة ولا يُخرج الثواني. فنُزيح خط الطول غرباً (كل 1° = 240
/// ثانية) بمقدار [shift] + نصف دقيقة: كل الأوقات تتأخّر بالقدر نفسه، والتقريب لأقرب
/// دقيقة بعد نصف دقيقة هو الرفع بعينه — في كل الطرق، ومنها قواعد العروض العليا.
PrayerTimes _timesRoundedUp(
    LocationData loc, DateTime date, CalculationParameters params,
    {Duration shift = Duration.zero}) {
  final seconds = shift.inMilliseconds / 1000 + 30;
  return PrayerTimes(Coordinates(loc.latitude, loc.longitude - seconds / 240),
      DateComponents.from(date), params);
}

/// يرفع إلى الدقيقة التالية إن وُجدت ثوانٍ.
DateTime _ceilMinute(DateTime t) {
  final past = t.microsecondsSinceEpoch % Duration.microsecondsPerMinute;
  return past == 0
      ? t
      : t.add(Duration(microseconds: Duration.microsecondsPerMinute - past));
}

/// طرق الحساب المعروضة في الإعدادات (أم القرى أولاً = الافتراضي).
const List<CalculationMethod> supportedMethods = [
  CalculationMethod.umm_al_qura,
  CalculationMethod.muslim_world_league,
  CalculationMethod.egyptian,
  CalculationMethod.karachi,
  CalculationMethod.north_america,
  CalculationMethod.dubai,
  CalculationMethod.qatar,
  CalculationMethod.kuwait,
  CalculationMethod.moon_sighting_committee,
  CalculationMethod.singapore,
  CalculationMethod.turkey,
  CalculationMethod.tehran,
];
