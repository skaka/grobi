import 'package:flutter/material.dart';
import 'package:timer_grobi/core/app_language.dart';
import 'package:timer_grobi/core/horizon.dart';
import 'package:timer_grobi/l10n/app_localizations.dart';

/// غلاف اختبارات الواجهة: MaterialApp بالترجمات ولغة الواجهة المطلوبة، كما في
/// التطبيق (`TimerGrobiApp`) — يضبط [AppLanguage] لِما يُنسَّق خارج الشجرة.
Widget localizedApp(Widget home, {String language = 'ar'}) {
  AppLanguage.code = language;
  return MaterialApp(
    locale: Locale(language),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    home: home,
  );
}

/// أفق بانخفاض ثابت في كل اتجاه (درجة)، لكل جهة على حدة.
HorizonProfile evenHorizon(double latitude, double longitude,
    {double sunrise = 0,
    double sunset = 0,
    ObserverHeight height = ObserverHeight.ground,
    bool steady = true}) {
  final bearings = yearBearings(latitude);
  return HorizonProfile(
    latitude: latitude,
    longitude: longitude,
    height: height,
    steady: steady,
    firstBearing: bearings.first,
    sunriseDips: List.filled(bearings.length, sunrise),
    sunsetDips: List.filled(bearings.length, sunset),
  );
}
