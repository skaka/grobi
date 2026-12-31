import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

import '../models/altitude_reading.dart';

/// سبب تعذّر قراءة الارتفاع.
enum AltitudeFailure { needsPrecise, gpsOff, noFix, unsupported }

class AltitudeException implements Exception {
  final AltitudeFailure reason;
  const AltitudeException(this.reason);

  @override
  String toString() => 'AltitudeException(${reason.name})';
}

/// ارتفاع الجوال فوق سطح البحر من GPS، دون إنترنت.
///
/// أندرويد: قناة `AltitudeReader.kt` (إضافة geolocator لا تُميّز بين الإهليلجي وسطح
/// البحر). iOS: ارتفاع CoreLocation فوق سطح البحر أصلاً.
class PhoneAltitude {
  static const MethodChannel _channel =
      MethodChannel('com.misoor.grobi/altitude');

  /// أول التقاط للأقمار قد يطول، خصوصاً قرب المباني.
  static const _timeout = Duration(seconds: 45);

  /// دقّة رأسية أسوأ من هذه لا تصلح للحساب.
  static const double maxAccuracyMeters = 50;

  /// يقيس الارتفاع، أو يرمي [AltitudeException].
  static Future<AltitudeReading> read() async {
    final reading = switch (defaultTargetPlatform) {
      _ when kIsWeb => throw const AltitudeException(AltitudeFailure.unsupported),
      TargetPlatform.android => await _readAndroid(),
      TargetPlatform.iOS => await _readIos(),
      _ => throw const AltitudeException(AltitudeFailure.unsupported),
    };
    if (reading == null || reading.accuracy > maxAccuracyMeters) {
      throw const AltitudeException(AltitudeFailure.noFix);
    }
    return reading;
  }

  static Future<AltitudeReading?> _readAndroid() async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>(
          'read', {'timeoutMs': _timeout.inMilliseconds});
      return map == null ? null : readingFromAndroid(map);
    } on PlatformException catch (e) {
      throw AltitudeException(switch (e.code) {
        'no_precise' => AltitudeFailure.needsPrecise,
        'disabled' => AltitudeFailure.gpsOff,
        'unsupported' => AltitudeFailure.unsupported,
        _ => AltitudeFailure.noFix,
      });
    } on MissingPluginException {
      throw const AltitudeException(AltitudeFailure.unsupported);
    }
  }

  static Future<AltitudeReading?> _readIos() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best, timeLimit: _timeout),
      );
      if (p.altitudeAccuracy <= 0) return null; // CoreLocation: ارتفاع غير صالح
      return AltitudeReading(
          meters: p.altitude,
          accuracy: p.altitudeAccuracy,
          latitude: p.latitude,
          longitude: p.longitude);
    } catch (_) {
      return null;
    }
  }
}

/// يحوّل ردّ `AltitudeReader.kt` إلى ارتفاع فوق سطح البحر: من جيوئيد النظام إن توفّر،
/// وإلا الإهليلجي ناقص ارتفاع الجيوئيد في جملة GGA. null إن تعذّر الاثنان — لا
/// نستخدم الإهليلجي وحده.
@visibleForTesting
AltitudeReading? readingFromAndroid(Map<String, Object?> map) {
  double? number(String key) => (map[key] as num?)?.toDouble();
  final ellipsoid = number('ellipsoidAltitude');
  final separation = geoidSeparationFromGga(map['gga'] as String?);
  final meters = number('mslAltitude') ??
      (ellipsoid != null && separation != null ? ellipsoid - separation : null);
  final latitude = number('latitude');
  final longitude = number('longitude');
  final accuracy = number('accuracy');
  if (meters == null ||
      latitude == null ||
      longitude == null ||
      accuracy == null) {
    return null;
  }
  return AltitudeReading(
      meters: meters,
      accuracy: accuracy,
      latitude: latitude,
      longitude: longitude);
}

/// ارتفاع الجيوئيد فوق الإهليلج (متر) من جملة NMEA `GGA`، الحقل 11 ووحدته في 12:
/// `$GPGGA,وقت,عرض,N,طول,E,جودة,أقمار,HDOP,ارتفاع,M,جيوئيد,M,…`
@visibleForTesting
double? geoidSeparationFromGga(String? sentence) {
  if (sentence == null) return null;
  final fields = sentence.split(',');
  if (fields.length < 13 || !fields[0].endsWith('GGA')) return null;
  if (fields[6].isEmpty || fields[6] == '0') return null; // بلا التقاط
  if (fields[12] != 'M') return null;
  return double.tryParse(fields[11]);
}
