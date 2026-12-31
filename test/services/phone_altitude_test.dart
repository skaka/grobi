import 'package:flutter_test/flutter_test.dart';
import 'package:timer_grobi/services/phone_altitude.dart';

void main() {
  const gga =
      r'$GNGGA,142530.00,2442.816,N,04640.518,E,1,12,0.7,612.4,M,-17.6,M,,*5A';

  Map<String, Object?> raw({double? msl, String? sentence}) => {
        'latitude': 24.7136,
        'longitude': 46.6753,
        'ellipsoidAltitude': 594.8,
        'accuracy': 4.0,
        'mslAltitude': msl,
        'gga': sentence,
      };

  test('ارتفاع الجيوئيد من جملة GGA', () {
    expect(geoidSeparationFromGga(gga), -17.6);
    expect(geoidSeparationFromGga(null), isNull);
    expect(geoidSeparationFromGga(r'$GPRMC,1,2'), isNull);
    expect(
        geoidSeparationFromGga(r'$GPGGA,142530.00,,,,,0,00,,,M,,M,,*00'), isNull,
        reason: 'بلا التقاط');
    expect(
        geoidSeparationFromGga(
            r'$GPGGA,142530.00,1,N,2,E,1,08,0.9,612.4,M,,M,,*00'),
        isNull,
        reason: 'الحقل فارغ في بعض الشرائح');
  });

  test('سطح البحر من جيوئيد النظام أولاً، ثم من GGA', () {
    expect(altitudeFromAndroid(raw(msl: 611.9, sentence: gga))!.meters, 611.9);
    expect(altitudeFromAndroid(raw(sentence: gga))!.meters, closeTo(612.4, 1e-9));
  });

  test('الإهليلجي وحده لا يُستخدم', () {
    expect(altitudeFromAndroid(raw()), isNull);
  });
}
