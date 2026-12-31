import 'package:adhan/adhan.dart';

/// إعدادات التطبيق المحفوظة.
class AppSettings {
  final CalculationMethod method;
  final int hijriAdjust; // تعديل يدوي ±يوم للتاريخ الهجري (احتياطي فوق تثبيت الإعلانات)
  final bool showSolarTime; // اعرض التوقيت الزوالي (للاطّلاع، لا يدخل في حساب)
  final String? countryCode; // دولة الإعلانات (اشتراك/مزامنة)
  final String? languageCode; // لغة الواجهة: null = لغة الجهاز، أو 'ar' / 'en'

  const AppSettings({
    this.method = CalculationMethod.umm_al_qura,
    this.hijriAdjust = 0,
    this.showSolarTime = false,
    this.countryCode,
    this.languageCode,
  });

  AppSettings copyWith({
    CalculationMethod? method,
    int? hijriAdjust,
    bool? showSolarTime,
    String? countryCode,
    String? languageCode,
    bool useDeviceLanguage = false,
  }) {
    return AppSettings(
      method: method ?? this.method,
      hijriAdjust: hijriAdjust ?? this.hijriAdjust,
      showSolarTime: showSolarTime ?? this.showSolarTime,
      countryCode: countryCode ?? this.countryCode,
      languageCode:
          useDeviceLanguage ? null : (languageCode ?? this.languageCode),
    );
  }
}
