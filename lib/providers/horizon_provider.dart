import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/horizon.dart';
import '../models/location_data.dart';
import '../services/diag_log.dart';
import '../services/phone_altitude.dart';
import '../services/terrain_store.dart';
import 'location_provider.dart';

/// تعذّر قياس الأفق: بسبب الموقع ([gps])، أو التحميل، أو مكان خارج المدعوم.
class HorizonException implements Exception {
  final GpsResult? gps;
  final bool unsupported;
  const HorizonException.location(GpsResult this.gps) : unsupported = false;
  const HorizonException.download()
      : gps = null,
        unsupported = false;
  const HorizonException.unsupported()
      : gps = null,
        unsupported = true;
}

/// تصحيح الأفق المحفوظ. بلا [measured] التصحيح متوقّف والمواقيت على أفق مستوٍ.
class HorizonState {
  /// ما قاسه المستخدم بالزر وطبّقه، ومكانه مثبّت: تذبذب GPS لا يغيّره.
  final HorizonProfile? measured;

  /// حُسب تلقائياً من الخرائط المحفوظة بعد الابتعاد عن مكان [measured].
  final HorizonProfile? nearby;
  final bool working;

  const HorizonState({this.measured, this.nearby, this.working = false});

  /// أبعد من هذا (متر) يُعدّ مكاناً آخر. أكبر من خطأ قراءات الموقع المعتادة (~100 م).
  static const double samePlace = 200;

  /// الأفق الصالح للموقع [loc]، أو null.
  HorizonProfile? at(LocationData loc) {
    if (measured == null || loc.isFallback) return null;
    for (final p in [measured, nearby]) {
      if (p != null &&
          Geolocator.distanceBetween(
                  p.latitude, p.longitude, loc.latitude, loc.longitude) <=
              samePlace) {
        return p;
      }
    }
    return null;
  }
}

/// نتيجة قياس لم تُطبَّق بعد.
class HorizonMeasurement {
  final HorizonProfile profile;
  final double uncertainty; // خطأ الموقع بالمتر

  /// ارتفاعٌ فوق الأرض يقدّره GPS أعلى بوضوح ممّا أدخله المستخدم — للسؤال عنه لا
  /// لتطبيقه: خطؤه الرأسي نحو 10 م، ورقم الطابق أدقّ منه. null إن لا داعي للسؤال.
  final int? suggestedMeters;

  const HorizonMeasurement(this.profile, this.uncertainty,
      {this.suggestedMeters});
}

final terrainStoreProvider = Provider<TerrainStore>((ref) => TerrainStore());

/// قراءة ارتفاع الجوال — تُستبدل في الاختبارات.
final altitudeReaderProvider =
    Provider<Future<Altitude?> Function()>((ref) => PhoneAltitude.read);

class HorizonNotifier extends Notifier<HorizonState> {
  static const _kMeasured = 'horizon.measured';
  static const _kNearby = 'horizon.nearby';

  /// كلما ابتعدنا عن خط الاستواء اتّسع مدى جهات الشروق والغروب وتضاعف التحميل: ~100
  /// بلاطة في الجزيرة العربية، و220 هنا، و580 عند 60°.
  static const double maxLatitude = 45;

  late Future<void> _ready;
  bool _following = false;
  bool _disposed = false;

  /// يكتمل بعد تحميل التصحيح المحفوظ.
  Future<void> get ready => _ready;

  @override
  HorizonState build() {
    ref.listen(locationProvider, (_, _) => _follow());
    ref.onDispose(() => _disposed = true);
    _ready = _load();
    return const HorizonState();
  }

  Future<void> _load() async {
    try {
      final p = await SharedPreferences.getInstance();
      HorizonProfile? read(String key) {
        final saved = p.getString(key);
        return saved == null
            ? null
            : HorizonProfile.fromJson(
                jsonDecode(saved) as Map<String, dynamic>);
      }

      if (_disposed) return;
      state = HorizonState(measured: read(_kMeasured), nearby: read(_kNearby));
    } catch (_) {/* محفوظ تالف: كأن لا تصحيح */}
    _follow();
  }

  Future<void> _save(String key, HorizonProfile? profile) async {
    final p = await SharedPreferences.getInstance();
    if (profile == null) {
      await p.remove(key);
    } else {
      await p.setString(key, jsonEncode(profile.toJson()));
    }
  }

  /// انتقل المستخدم إلى مكان قريب: يُحسب أفقه من الخرائط المحفوظة. إن نقصت، أو كان
  /// قرب حافة لا تكفيها دقّة الموقع المعتادة، فلا تصحيح حتى يضغط الزر من جديد.
  Future<void> _follow() async {
    if (_following) return;
    _following = true;
    try {
      while (!_disposed) {
        final loc = ref.read(locationProvider);
        if (state.measured == null || loc.isFallback || state.at(loc) != null) {
          return;
        }
        state = HorizonState(
            measured: state.measured, nearby: state.nearby, working: true);
        // الارتفاع فوق الأرض يخصّ مكان القياس، فالمكان الجديد على الأرض.
        final profile = await ref.read(terrainStoreProvider).savedHorizon(
            loc.latitude, loc.longitude,
            uncertainty: 100);
        if (_disposed || state.measured == null) return;
        if (ref.read(locationProvider) != loc) continue;
        if (profile != null && profile.steady) {
          state = HorizonState(measured: state.measured, nearby: profile);
          await _save(_kNearby, profile);
        }
        return;
      }
    } catch (e) {
      await DiagLog.add('horizon', 'تعذّر الحساب من الخرائط المحفوظة: $e');
    } finally {
      _following = false;
      if (!_disposed && state.working) {
        state = HorizonState(measured: state.measured, nearby: state.nearby);
      }
    }
  }

  /// يقيس الأفق في مكان المستخدم الآن دون تطبيقه، أو يرمي [HorizonException].
  /// [onProgress]: نسبة تحميل الخرائط، ولا يُستدعى إن كانت محفوظة.
  Future<HorizonMeasurement> measure(
      {ObserverHeight height = ObserverHeight.ground,
      void Function(double fraction)? onProgress}) async {
    final uncertainty = await _locate();
    final loc = ref.read(locationProvider);
    if (loc.latitude.abs() > maxLatitude) {
      throw const HorizonException.unsupported();
    }
    // يُقرأ أثناء تحميل الخرائط، ولا يرمي.
    final altitude = loc.isManual
        ? Future<Altitude?>.value()
        : ref.read(altitudeReaderProvider)();
    final store = ref.read(terrainStoreProvider);
    Future<HorizonProfile?> saved() => store.savedHorizon(
        loc.latitude, loc.longitude,
        height: height, uncertainty: uncertainty);
    try {
      var profile = await saved();
      if (profile == null) {
        onProgress?.call(0);
        await store.download(loc.latitude, loc.longitude,
            onProgress: onProgress);
        profile = await saved();
      }
      if (profile != null) {
        return HorizonMeasurement(profile, uncertainty,
            suggestedMeters: _suggestion(
                await altitude,
                await store.savedGround(loc.latitude, loc.longitude,
                    math.max(30, uncertainty)),
                height));
      }
    } catch (e) {
      await DiagLog.add('horizon', 'تعذّر تحميل التضاريس: $e');
    }
    throw const HorizonException.download();
  }

  static int? _suggestion(
      Altitude? altitude, double? ground, ObserverHeight entered) {
    if (altitude == null || ground == null) return null;
    final above = altitude.meters - ground;
    // أقل من هذا قد يكون خطأ GPS والخريطة وحدهما، والمستخدم في الشارع.
    final noise = math.max(25, 2 * altitude.accuracy);
    const tallest = 1000; // أعلى من أي برج: قراءة شاردة
    if (above - entered.meters < noise || above > tallest) return null;
    return (above / 5).round() * 5;
  }

  /// يعيد حساب [measurement] في مكانها بارتفاع آخر، من الخرائط المحفوظة.
  Future<HorizonMeasurement> withHeight(
      HorizonMeasurement measurement, ObserverHeight height) async {
    final place = measurement.profile;
    final profile = await ref.read(terrainStoreProvider).savedHorizon(
        place.latitude, place.longitude,
        height: height, uncertainty: measurement.uncertainty);
    if (profile == null) throw const HorizonException.download();
    return HorizonMeasurement(profile, measurement.uncertainty);
  }

  /// يثبّت الموقع بدقّة الأمتار، ويُرجع خطأه بالمتر.
  Future<double> _locate() async {
    final loc = ref.read(locationProvider);
    if (loc.isManual) return loc.cityId == null ? 10 : 500;
    final (result, accuracy) =
        await ref.read(locationProvider.notifier).locatePrecisely();
    if (result != GpsResult.ok) throw HorizonException.location(result);
    return accuracy;
  }

  void apply(HorizonProfile profile) {
    state = HorizonState(measured: profile);
    _save(_kMeasured, profile);
    _save(_kNearby, null);
    _follow(); // ربما تغيّر الموقع أثناء عرض النتيجة
  }

  /// يوقف التصحيح. الخرائط تبقى، فإعادته في المكان نفسه لا تحتاج إنترنت.
  void turnOff() {
    state = const HorizonState();
    _save(_kMeasured, null);
    _save(_kNearby, null);
  }
}

final horizonProvider =
    NotifierProvider<HorizonNotifier, HorizonState>(HorizonNotifier.new);

/// الأفق الداخل في حساب الشروق والمغرب الآن (null = بلا تصحيح).
final activeHorizonProvider = Provider<HorizonProfile?>(
    (ref) => ref.watch(horizonProvider).at(ref.watch(locationProvider)));
