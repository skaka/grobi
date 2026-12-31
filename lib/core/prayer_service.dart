import 'package:adhan/adhan.dart';

import '../models/day_times.dart';
import '../models/location_data.dart';
import 'date_utils.dart';
import 'horizon.dart';
import 'umm_alqura_corrections.dart';

/// يحسب مواقيت يوم [date] لموقع [loc] بطريقة [method].
///
/// **الثواني تُرفع إلى الدقيقة التالية** (5:22:44 ⇐ 5:23) فلا يُعرض وقت قبل لحظته
/// المحسوبة، **إلا الشروق فتُنزَل** (5:22:44 ⇐ 5:22): هو آخر وقت الفجر، فلا يُعرض بعد
/// لحظته. وكذلك جدول أم القرى الرسمي.
///
/// [horizon] = أفق المكان إن قاسه المستخدم (`activeHorizonProvider`)، وبدونه الأفق
/// مستوٍ كجداول أم القرى. الأفق الأخفض من الراصد يخصّ **رؤية قرص الشمس** فقط: يقدّم
/// **الشروق** ويؤخّر **المغرب**، كلٌّ بحسب جهته؛ أمّا الفجر والعشاء (زاويتا شفق)
/// والعصر (نسبة ظلّ) والظهر (الزوال) فلا تتأثّر، والعشاء الفاصلي (أم القرى/قطر) يتبع
/// المغرب. ارتفاع المدينة عن سطح البحر لا يدخل في شيء من ذلك.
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
  HorizonProfile? horizon,
}) {
  final params = method.getParameters();
  final pt = _roundedTimes(loc, date, params);

  // التصحيح يُضاف قبل التقريب إلى الدقيقة لا بعده، فيُقرَّب الوقت مرة واحدة.
  final later = horizon?.sunsetDelay(date) ?? Duration.zero;
  final earlier = horizon?.sunriseAdvance(date) ?? Duration.zero;
  final maghrib = _roundedTimes(loc, date, params, shift: later).maghrib;
  final sunrise =
      _roundedTimes(loc, date, params, shift: -earlier, up: false).sunrise;

  // الغروب نفسه: يسبق المغرب في الطرق التي تضيف إليه دقائق (دبي، تركيا…) أو تجعله
  // بزاوية شفق (طهران).
  final sunset = _roundedTimes(
          loc, date, method.getParameters()..maghribAngle = null, shift: later)
      .maghrib
      .subtract(Duration(
          minutes:
              params.adjustments.maghrib + params.methodAdjustments.maghrib));
  final nextFajr = _roundedTimes(loc, addDays(date, 1), params).fajr;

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

/// مواقيت `adhan` مزاحةً بـ[shift] ثم **مرفوعةً إلى الدقيقة التالية** ([up])، أو
/// مُنزَلةَ الثواني.
///
/// `adhan` يقرّب لأقرب دقيقة ولا يُخرج الثواني. فنُزيح خط الطول غرباً (كل 1° = 240
/// ثانية) بمقدار [shift] + نصف دقيقة: كل الأوقات تتأخّر بالقدر نفسه، والتقريب لأقرب
/// دقيقة بعد نصف دقيقة هو الرفع بعينه — في كل الطرق، ومنها قواعد العروض العليا.
/// وطرحُ نصف الدقيقة بدل إضافته هو الإنزال.
PrayerTimes _roundedTimes(
    LocationData loc, DateTime date, CalculationParameters params,
    {Duration shift = Duration.zero, bool up = true}) {
  final seconds = shift.inMilliseconds / 1000 + (up ? 30 : -30);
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
