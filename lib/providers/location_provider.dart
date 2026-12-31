import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/l10n.dart';
import '../models/location_data.dart';
import '../services/geomagnetic.dart';

/// نتيجة محاولة تحديد الموقع من GPS (ليعرض الواجهة سبب الفشل).
enum GpsResult {
  ok,
  serviceDisabled,
  denied,
  deniedForever,
  imprecise, // مُنح «الموقع التقريبي» والمطلوب دقيق
  unavailable,
}

/// يوفّر موقع المستخدم: يبدأ بالمخزّن/الافتراضي فوراً، ثم يحدّثه من GPS **إن كان
/// الإذن ممنوحاً مسبقاً** — طلب الإذن نفسه لا يجري إلا بفعل صريح من الواجهة
/// ([requestGps]) بعد شرح السبب، كي لا يتزاحم مع طلبات أذونات أخرى عند الإقلاع
/// (أندرويد يُسقط كل طلب متزامن عدا واحداً).
class LocationNotifier extends Notifier<LocationData> {
  static const _kLocation = 'location.last';
  static const _kPermissionAsked = 'location.permissionAsked';

  late Future<void> _ready;
  StreamSubscription<Position>? _movement;
  bool _foreground = true;

  /// يكتمل بعد تحميل الموقع المخزّن ومحاولة GPS الصامتة الأولى.
  Future<void> get ready => _ready;

  @override
  LocationData build() {
    ref.onDispose(() => _movement?.cancel());
    _ready = _init();
    return LocationData.fallback; // حتى يصل المخزّن/GPS
  }

  Future<void> _init() async {
    try {
      final p = await SharedPreferences.getInstance();
      final cached = p.getString(_kLocation);
      if (cached != null) {
        state = LocationData.fromJson(
            jsonDecode(cached) as Map<String, dynamic>);
      }
    } catch (_) {/* تجاهل المخزّن التالف أو منصّة بلا تخزين */}
    // الموقع اليدوي اختيار صريح من المستخدم: لا يطغى عليه GPS تلقائياً.
    if (!state.isManual) await refreshFromGps(request: false);
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString(_kLocation, jsonEncode(state.toJson()));
  }

  /// هل نعرض شرح طلب الإذن الآن؟ مرة واحدة فقط لكل تثبيت، وحين لا موقع يدوي
  /// ولا إذن ممنوح ولا رفض نهائي. بعدها يبقى الشريط التنبيهي طريقَ المستخدم.
  Future<bool> shouldExplainPermission() async {
    await ready;
    if (state.isManual) return false;
    try {
      final p = await SharedPreferences.getInstance();
      if (p.getBool(_kPermissionAsked) ?? false) return false;
      return await Geolocator.checkPermission() == LocationPermission.denied;
    } catch (_) {
      return false; // منصّة لا تدعم الموقع (مثل Linux desktop أو الاختبارات)
    }
  }

  Future<void> markPermissionExplained() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kPermissionAsked, true);
  }

  /// يطلب الإذن (إن لزم) ثم يحدّث الموقع من GPS — بفعل صريح من المستخدم.
  Future<GpsResult> requestGps() => refreshFromGps(request: true);

  /// يحاول تحديث الموقع من GPS؛ عند الفشل يُبقي الحالة الحالية. لا يطلب الإذن
  /// إلا إن كان [request] = true.
  Future<GpsResult> refreshFromGps({bool request = true}) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return GpsResult.serviceDisabled;
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && request) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return GpsResult.deniedForever;
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.unableToDetermine) {
        return GpsResult.denied;
      }

      final accuracy = await _accuracy();
      try {
        final pos = await _currentPosition(accuracy);
        if (pos == null) return GpsResult.unavailable;
        // اختار المستخدم مدينة أثناء انتظار تحديث تلقائي: اختياره أولى.
        if (!request && state.isManual) return GpsResult.unavailable;
        await _apply(pos);
        return GpsResult.ok;
      } finally {
        if (!state.isManual) _watchMovement(accuracy);
      }
    } catch (_) {
      // منصّة غير مدعومة أو مهلة/خطأ — نُبقي الموقع المخزّن/الافتراضي.
      return GpsResult.unavailable;
    }
  }

  /// موقع بدقّة الأمتار وخطؤه بالمتر، بفعل صريح من المستخدم (قياس الأفق). يطلب
  /// الموقع الدقيق إن لم يُمنح إلا التقريبي.
  Future<(GpsResult, double)> locatePrecisely() async {
    const enough = 15.0, worst = 50.0; // متر
    const limit = Duration(seconds: 40), refining = Duration(seconds: 12);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return (GpsResult.serviceDisabled, 0.0);
      }
      Future<bool> reduced() async =>
          await Geolocator.getLocationAccuracy() ==
          LocationAccuracyStatus.reduced;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied || await reduced()) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.deniedForever) {
        return (GpsResult.deniedForever, 0.0);
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.unableToDetermine) {
        return (GpsResult.denied, 0.0);
      }
      if (await reduced()) return (GpsResult.imprecise, 0.0);

      // أول قراءة قد تكون من أبراج الاتصال؛ نعيدها حتى تلتقط الأقمار.
      Position? best;
      final clock = Stopwatch()..start();
      while (clock.elapsed <
              (best == null || best.accuracy > worst ? limit : refining) &&
          (best == null || best.accuracy > enough)) {
        try {
          final pos = await Geolocator.getCurrentPosition(
              locationSettings: LocationSettings(
                  accuracy: LocationAccuracy.best,
                  timeLimit: limit - clock.elapsed));
          if (best == null || pos.accuracy < best.accuracy) best = pos;
        } on TimeoutException {
          break;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
      if (best == null || best.accuracy > worst) {
        return (GpsResult.unavailable, 0.0);
      }
      await _apply(best);
      _watchMovement(LocationAccuracy.medium);
      return (GpsResult.ok, best.accuracy);
    } catch (_) {
      return (GpsResult.unavailable, 0.0);
    }
  }

  Future<void> _apply(Position pos) {
    state = LocationData(
      latitude: pos.latitude,
      longitude: pos.longitude,
      source: LocationSource.gps,
    );
    return _save();
  }

  /// يتابع الحركة والتطبيق مفتوح، ويحدّث الموقع قبل أن يبتعد [kRefreshDistanceMeters].
  void _watchMovement(LocationAccuracy accuracy) {
    if (_movement != null || !_foreground) return;
    // النظام يُبلغ كل [step] ونحن نقرّر: لو تركنا له المسافة كلها لقاسها من أول حدث
    // لا من الموقع المحفوظ، فيضيع الحدث لفرق أمتار ويتأخّر التحديث إلى ضعفها.
    const step = 500;
    _movement = Geolocator.getPositionStream(
      locationSettings: defaultTargetPlatform == TargetPlatform.android
          ? AndroidSettings(
              accuracy: accuracy,
              distanceFilter: step,
              // 15 ثانية = 500 م بسرعة الطريق؛ الافتراضي (5 ثوانٍ) يستنزف.
              intervalDuration: const Duration(seconds: 15))
          : LocationSettings(accuracy: accuracy, distanceFilter: step),
    ).listen((pos) {
      if (state.isManual ||
          (!state.isFallback &&
              Geolocator.distanceBetween(state.latitude, state.longitude,
                      pos.latitude, pos.longitude) <
                  kRefreshDistanceMeters - step)) {
        return;
      }
      _apply(pos);
    }, onError: (Object _) => _stopWatching());
  }

  void _stopWatching() {
    _movement?.cancel();
    _movement = null;
  }

  /// التطبيق صار في الخلفية: لا متابعة للموقع إلا وهو مفتوح.
  void onBackground() {
    _foreground = false;
    _stopWatching();
  }

  /// عاد التطبيق للواجهة. المتابعة تُستأنف مع أول [refreshFromGps].
  void onForeground() => _foreground = true;

  /// الدقّة المناسبة للإذن الممنوح. من منح «الموقع التقريبي» فقط لا يصله إصلاح عالي
  /// الدقّة أبداً (يفشل بعد المهلة ويبقى على الافتراضي)، فنطلب دقّة منخفضة (مستوى
  /// المدينة يكفي: كل كيلومتر ≈ ثانيتين إلى أربع في المواقيت).
  Future<LocationAccuracy> _accuracy() async {
    try {
      if (await Geolocator.getLocationAccuracy() ==
          LocationAccuracyStatus.reduced) {
        return LocationAccuracy.low;
      }
    } catch (_) {/* منصّة لا تُميّز الدقّة — نُبقي المتوسّطة */}
    return LocationAccuracy.medium;
  }

  /// الموقع الحالي. عند انقضاء المهلة (داخل مبنى مثلاً) نكتفي بآخر موقع معروف للجهاز.
  Future<Position?> _currentPosition(LocationAccuracy accuracy) async {
    try {
      return await Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(
          accuracy: accuracy,
          timeLimit: const Duration(seconds: 15),
        ),
      );
    } on TimeoutException {
      return Geolocator.getLastKnownPosition();
    }
  }

  /// تعيين موقع يدوي (مدينة من القائمة أو إحداثيات) — يُلغي الاعتماد على GPS
  /// حتى يطلبه المستخدم ثانيةً.
  void setManual(double latitude, double longitude, {String? cityId}) {
    _stopWatching();
    state = LocationData(
      latitude: latitude,
      longitude: longitude,
      source: LocationSource.manual,
      cityId: cityId,
    );
    _save();
  }
}

final locationProvider =
    NotifierProvider<LocationNotifier, LocationData>(LocationNotifier.new);

/// الانحراف المغناطيسي عند الموقع الحالي (null إن لم يتوفّر على المنصّة). يتغيّر
/// ببطء شديد مكاناً وزماناً، فلا يُعاد حسابه إلا عند تغيّر الموقع.
final declinationProvider = FutureProvider<double?>((ref) {
  final (lat, lon) =
      ref.watch(locationProvider.select((l) => (l.latitude, l.longitude)));
  return Geomagnetic.declination(lat, lon);
});

/// رسالة (بلغة الواجهة) لنتيجة GPS فاشلة، أو null عند النجاح.
String? gpsResultMessage(GpsResult r) {
  switch (r) {
    case GpsResult.ok:
      return null;
    case GpsResult.serviceDisabled:
      return tr.gpsServiceDisabled;
    case GpsResult.denied:
      return tr.gpsDenied;
    case GpsResult.deniedForever:
      return tr.gpsDeniedForever;
    case GpsResult.imprecise:
      return tr.gpsImprecise;
    case GpsResult.unavailable:
      return tr.gpsUnavailable;
  }
}
