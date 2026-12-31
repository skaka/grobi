import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/altitude_reading.dart';
import '../models/location_data.dart';
import '../services/diag_log.dart';
import '../services/phone_altitude.dart';
import 'location_provider.dart';
import 'settings_provider.dart';

/// حالة ارتفاع الجوال: آخر قراءة، وهل يجري القياس، وسبب آخر فشل.
class PhoneAltitudeState {
  final AltitudeReading? reading;
  final bool measuring;
  final AltitudeFailure? failure;

  const PhoneAltitudeState(
      {this.reading, this.measuring = false, this.failure});
}

/// دالة القياس — تُستبدل في الاختبارات.
final altitudeReaderProvider =
    Provider<Future<AltitudeReading> Function()>((ref) => PhoneAltitude.read);

/// ارتفاع الجوال فوق سطح البحر. مفعّل افتراضياً ما لم يُلغه المستخدم
/// ([AppSettings.autoHeight]).
///
/// يُقاس عند كل فتح للتطبيق وكل تحديث للموقع من GPS (ومنه الابتعاد
/// [kRefreshDistanceMeters] والتطبيق مفتوح). وإلى أن تصل القراءة الجديدة، أو إن
/// تعذّرت (داخل مبنى)، تبقى المحفوظة ما دامت قريبة.
class PhoneAltitudeNotifier extends Notifier<PhoneAltitudeState> {
  static const _kReading = 'altitude.last';

  late Future<void> _ready;
  bool _started = false;
  bool _busy = false;
  bool _disposed = false;

  /// يكتمل بعد تحميل القراءة المحفوظة وقياس الإقلاع.
  Future<void> get ready => _ready;

  @override
  PhoneAltitudeState build() {
    ref.listen(locationProvider, (_, _) {
      if (_started) _measure();
    });
    ref.onDispose(() => _disposed = true);
    _ready = _init();
    // الإقلاع جزء من القياس: لا يُقال «لا موقع» قبل أن يصل الموقع نفسه.
    return const PhoneAltitudeState(measuring: true);
  }

  Future<void> _init() async {
    try {
      final p = await SharedPreferences.getInstance();
      final cached = p.getString(_kReading);
      if (cached != null && state.reading == null) {
        state = PhoneAltitudeState(
            reading: AltitudeReading.fromJson(
                jsonDecode(cached) as Map<String, dynamic>),
            measuring: state.measuring);
      }
    } catch (_) {/* قراءة تالفة: نقيس من جديد */}
    if (_disposed) return;
    await ref.read(settingsProvider.notifier).ready;
    if (_disposed) return;
    await ref.read(locationProvider.notifier).ready;
    if (_disposed) return;
    _started = true; // تحديثات الموقع أثناء الإقلاع يكفيها قياس واحد
    await _measure();
    // لم يلزم قياس (ملغى أو موقع يدوي): انتهى الإقلاع.
    if (!_disposed && !_busy && state.measuring) {
      state = PhoneAltitudeState(reading: state.reading);
    }
  }

  /// قياس للموقع الحالي، بلا طلب إذن.
  Future<void> _measure() async {
    if (_busy ||
        !ref.read(settingsProvider).autoHeight ||
        ref.read(locationProvider).source != LocationSource.gps) {
      return;
    }
    _busy = true;
    state = PhoneAltitudeState(reading: state.reading, measuring: true);
    try {
      await _read();
    } finally {
      _busy = false;
    }
  }

  /// يفعّل الارتفاع التلقائي بطلب صريح من المستخدم.
  Future<void> enable() async {
    ref.read(settingsProvider.notifier).setAutoHeight(true);
    await refresh(request: true);
  }

  /// يحدّث الموقع والارتفاع معاً. [request] = بفعل صريح من المستخدم، فيُطلب الموقع
  /// الدقيق إن لزم (التقريبي بلا ارتفاع). لا يمسّ موقعاً اختاره المستخدم يدوياً.
  Future<void> refresh({bool request = false}) async {
    if (_busy || ref.read(locationProvider).isManual) return;
    _busy = true;
    state = PhoneAltitudeState(reading: state.reading, measuring: true);
    try {
      if (request) await _requestPrecise();
      final location = ref.read(locationProvider.notifier);
      final located = location.refreshFromGps(request: false);
      await _read();
      // قد لا يصل الموقع إلا بعد أن يلتقط GPS الأقمار لقياس الارتفاع.
      if (await located != GpsResult.ok && state.failure == null) {
        await location.refreshFromGps(request: false);
      }
    } finally {
      _busy = false;
    }
  }

  Future<void> _requestPrecise() async {
    try {
      final permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied ||
          await Geolocator.getLocationAccuracy() ==
              LocationAccuracyStatus.reduced) {
        await Geolocator.requestPermission();
      }
    } catch (_) {/* منصّة بلا موقع — القياس نفسه يُبلغ عن السبب */}
  }

  Future<void> _read() async {
    final previous = state.reading;
    try {
      final measured = await ref.read(altitudeReaderProvider)();
      final reading = measured.settledFrom(previous);
      state = PhoneAltitudeState(reading: reading);
      await DiagLog.add('altitude',
          'الارتفاع ${measured.meters.round()} م (±${measured.accuracy.round()})');
      final p = await SharedPreferences.getInstance();
      await p.setString(_kReading, jsonEncode(reading.toJson()));
    } on AltitudeException catch (e) {
      state = PhoneAltitudeState(reading: previous, failure: e.reason);
      await DiagLog.add('altitude', 'تعذّر قياس الارتفاع: ${e.reason.name}');
    }
  }
}

final phoneAltitudeProvider =
    NotifierProvider<PhoneAltitudeNotifier, PhoneAltitudeState>(
        PhoneAltitudeNotifier.new);

/// الارتفاع (متر) الداخل في حساب الشروق والمغرب: من الجوال إن فُعِّل وكانت قراءته
/// تخصّ الموقع الحالي (وإلا 0 = بلا تصحيح)، أو المُدخَل يدوياً.
final effectiveHeightProvider = Provider<double>((ref) {
  final (auto, manual) = ref.watch(
      settingsProvider.select((s) => (s.autoHeight, s.horizonHeight)));
  if (!auto) return manual;
  final altitude = ref.watch(phoneAltitudeProvider);
  final reading = altitude.reading;
  final loc = ref.watch(locationProvider);
  if (reading == null || loc.source != LocationSource.gps) return 0;
  // أثناء القياس يبقى الرقم السابق كي لا يقفز المغرب دقائق ثم يعود كلما تحرّك
  // المستخدم؛ وإن تعذّر القياس في مكان بعيد فلا تصحيح.
  if (!altitude.measuring && !reading.appliesTo(loc)) return 0;
  return math.max(0, reading.meters);
});
