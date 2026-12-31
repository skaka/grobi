/// أنواع الأوقات اليومية (الصلوات الخمس + الشروق + منتصف الليل الشرعي).
enum PrayerKind { fajr, sunrise, dhuhr, asr, maghrib, isha, midnight }

extension PrayerKindName on PrayerKind {
  /// هل هو صلاة مفروضة (لأغراض العدّاد التنازلي)؟ الشروق ومنتصف الليل ليسا صلاة.
  bool get isSalah =>
      this != PrayerKind.sunrise && this != PrayerKind.midnight;
}

/// مواقيت يوم واحد بعد تصحيح الارتفاع (كلها بتوقيت الجهاز المحلي).
/// [maghrib] = الغروب المصحّح، وهو ما يغذّي الساعة الغروبية.
class DayTimes {
  final DateTime fajr;
  final DateTime sunrise;
  final DateTime dhuhr;
  final DateTime asr;
  final DateTime maghrib;
  final DateTime isha;

  /// منتصف الليل الشرعي: منتصف ما بين غروب هذا اليوم وفجر الغد. قد يقع بعد 12
  /// ليلاً، أي في التاريخ التالي.
  final DateTime midnight;

  const DayTimes({
    required this.fajr,
    required this.sunrise,
    required this.dhuhr,
    required this.asr,
    required this.maghrib,
    required this.isha,
    required this.midnight,
  });

  DateTime timeOf(PrayerKind kind) {
    switch (kind) {
      case PrayerKind.fajr:
        return fajr;
      case PrayerKind.sunrise:
        return sunrise;
      case PrayerKind.dhuhr:
        return dhuhr;
      case PrayerKind.asr:
        return asr;
      case PrayerKind.maghrib:
        return maghrib;
      case PrayerKind.isha:
        return isha;
      case PrayerKind.midnight:
        return midnight;
    }
  }

  /// الأوقات مرتّبة زمنياً.
  List<MapEntry<PrayerKind, DateTime>> get ordered => [
        MapEntry(PrayerKind.fajr, fajr),
        MapEntry(PrayerKind.sunrise, sunrise),
        MapEntry(PrayerKind.dhuhr, dhuhr),
        MapEntry(PrayerKind.asr, asr),
        MapEntry(PrayerKind.maghrib, maghrib),
        MapEntry(PrayerKind.isha, isha),
        MapEntry(PrayerKind.midnight, midnight),
      ];
}
