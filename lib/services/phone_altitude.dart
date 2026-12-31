import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';

/// ارتفاع الجوال فوق سطح البحر، وخطؤه المتوقّع (متر).
typedef Altitude = ({double meters, double accuracy});

/// ارتفاع الجوال من GPS، دون إنترنت. لا يدخل في المواقيت بنفسه: يُطرح منه ارتفاع
/// الأرض في خرائط التضاريس ليُعرف هل المستخدم في مبنى مرتفع (`HorizonNotifier`).
///
/// أندرويد: قناة `AltitudeReader.kt` (إضافة geolocator لا تُميّز بين الإهليلجي وسطح
/// البحر). iOS: ارتفاع CoreLocation فوق سطح البحر أصلاً.
class PhoneAltitude {
  static const MethodChannel _channel =
      MethodChannel('com.misoor.grobi/altitude');

  /// تُستدعى بعد تحديد المكان، فالأقمار ملتقطة؛ والأطول من هذا يعني أننا داخل مبنى.
  static const _timeout = Duration(seconds: 12);

  /// الارتفاع، أو null إن تعذّر لأي سبب: القياس يكمل بدونه.
  static Future<Altitude?> read() async {
    try {
      return switch (defaultTargetPlatform) {
        _ when kIsWeb => null,
        TargetPlatform.android => altitudeFromAndroid(
            await _channel.invokeMapMethod<String, Object?>(
                    'read', {'timeoutMs': _timeout.inMilliseconds}) ??
                const {}),
        TargetPlatform.iOS => await _readIos(),
        _ => null,
      };
    } catch (_) {
      return null;
    }
  }

  static Future<Altitude?> _readIos() async {
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best, timeLimit: _timeout),
    );
    if (p.altitudeAccuracy <= 0) return null; // CoreLocation: ارتفاع غير صالح
    return (meters: p.altitude, accuracy: p.altitudeAccuracy);
  }
}

/// يحوّل ردّ `AltitudeReader.kt` إلى ارتفاع فوق سطح البحر: من جيوئيد النظام إن توفّر،
/// وإلا الإهليلجي ناقص ارتفاع الجيوئيد في جملة GGA. null إن تعذّر الاثنان — لا
/// نستخدم الإهليلجي وحده.
@visibleForTesting
Altitude? altitudeFromAndroid(Map<String, Object?> map) {
  double? number(String key) => (map[key] as num?)?.toDouble();
  final ellipsoid = number('ellipsoidAltitude');
  final separation = geoidSeparationFromGga(map['gga'] as String?);
  final meters = number('mslAltitude') ??
      (ellipsoid != null && separation != null ? ellipsoid - separation : null);
  final accuracy = number('accuracy');
  return meters == null || accuracy == null
      ? null
      : (meters: meters, accuracy: accuracy);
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
