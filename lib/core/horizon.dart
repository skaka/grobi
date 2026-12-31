import 'dart:math' as math;

import 'astronomy.dart';

/// انخفاض مركز الشمس (درجة) لحظة الشروق/الغروب على أفق مستوٍ: نصف القطر + الانكسار.
const double standardHorizonAngle = 0.833;

/// معامل انكسار الشعاع قرب الأرض: يجعل شخصاً على ارتفاع h فوق البحر يرى الشمس حتى
/// `0.0347·√h` درجة تحت الأفق المستوي (القيمة المدقَّقة لارتفاع الشمس الحقيقي).
const double terrestrialRefraction = 0.144;

/// ارتفاع المستخدم فوق الأرض المحيطة كما أدخله: طوابق أو أمتار.
class ObserverHeight {
  static const double floorMeters = 3;
  static const ground = ObserverHeight.floors(0);

  final int value;
  final bool inFloors;

  const ObserverHeight.floors(this.value) : inFloors = true;
  const ObserverHeight.meters(this.value) : inFloors = false;

  double get meters => inFloors ? value * floorMeters : value.toDouble();

  @override
  bool operator ==(Object other) =>
      other is ObserverHeight &&
      other.value == value &&
      other.inFloors == inFloors;

  @override
  int get hashCode => Object.hash(value, inFloors);
}

/// أفق مكان واحد في جهتي الشروق والغروب، لكل أيام السنة.
///
/// ما يؤخّر الغروب ليس الارتفاع عن سطح البحر بل أن يكون **الأفق أخفض من الراصد**:
/// حافة جبل أو برج. في أرض مستوية يرتفع الأفق مع الأرض فلا تصحيح مهما علت.
///
/// تُقاس الاتجاهات من الشمال: شروقُ يومٍ عند الزاوية A وغروبه عند 360−A تقريباً، فشبكة
/// زوايا واحدة تكفي الجهتين. القيم انخفاضُ الشمس الحقيقي (درجة) الذي تُرى عنده بعد
/// الأفق المستوي؛ 0 حيث الأفق بمستوى الراصد أو أعلى (الاختفاء خلف جبل ليس غروباً).
class HorizonProfile {
  static const double bearingStep = 0.5;

  final double latitude;
  final double longitude;
  final ObserverHeight height;
  final bool steady; // false = قرب حافة: خطأ أمتار في الموقع يغيّر النتيجة
  final double firstBearing;
  final List<double> sunriseDips;
  final List<double> sunsetDips;

  const HorizonProfile({
    required this.latitude,
    required this.longitude,
    required this.firstBearing,
    required this.sunriseDips,
    required this.sunsetDips,
    this.height = ObserverHeight.ground,
    this.steady = true,
  });

  /// كم يتأخّر الغروب يوم [date] عن أفق مستوٍ.
  Duration sunsetDelay(DateTime date) => _shift(date, sunsetDips, 6);

  /// كم يتقدّم الشروق يوم [date] عن أفق مستوٍ.
  Duration sunriseAdvance(DateTime date) => _shift(date, sunriseDips, -6);

  Duration _shift(DateTime date, List<double> dips, int hoursFromNoon) {
    final noon = DateTime.utc(date.year, date.month, date.day, 12)
        .subtract(Duration(seconds: (longitude * 240).round()));
    final minutes = shiftMinutes(
        dips, solarDeclination(noon.add(Duration(hours: hoursFromNoon))));
    return Duration(milliseconds: (minutes * 60000).round());
  }

  /// الفرق بالدقائق عند ميل الشمس [declination]، عبر فرق الزاوية الساعية. 0 إن كانت
  /// الشمس لا تبلغ الأفق (مناطق قطبية).
  double shiftMinutes(List<double> dips, double declination) {
    final dip = _deepestVisible(dips, declination);
    if (dip == 0) return 0;
    final flat = hourAngle(standardHorizonAngle, latitude, declination);
    final low = hourAngle(standardHorizonAngle + dip, latitude, declination);
    return flat.isNaN || low.isNaN ? 0 : (low - flat) * 4;
  }

  /// أبعد انخفاض تُرى عنده الشمس. اتجاهها يتغيّر وهي تنزل، فنتتبّعها على مسارها.
  double _deepestVisible(List<double> dips, double declination) {
    for (var dip = dips.fold(0.0, math.max); dip > 0; dip -= 0.01) {
      final bearing =
          sunBearing(latitude, declination, standardHorizonAngle + dip);
      if (_dipAt(dips, bearing) >= dip) return dip;
    }
    return 0;
  }

  double _dipAt(List<double> dips, double bearing) {
    final position = ((bearing - firstBearing) / bearingStep)
        .clamp(0.0, (dips.length - 1).toDouble());
    final i = position.floor();
    if (i == dips.length - 1) return dips[i];
    return dips[i] + (dips[i + 1] - dips[i]) * (position - i);
  }

  Map<String, dynamic> toJson() {
    List<double> rounded(List<double> dips) =>
        [for (final d in dips) (d * 1000).round() / 1000];
    return {
      'latitude': latitude,
      'longitude': longitude,
      'height': height.value,
      'inFloors': height.inFloors,
      'steady': steady,
      'firstBearing': firstBearing,
      'sunrise': rounded(sunriseDips),
      'sunset': rounded(sunsetDips),
    };
  }

  factory HorizonProfile.fromJson(Map<String, dynamic> json) {
    List<double> dips(String key) =>
        [for (final d in json[key] as List) (d as num).toDouble()];
    final sunrise = dips('sunrise'), sunset = dips('sunset');
    final height = json['height'] as int;
    if (sunrise.isEmpty || sunset.length != sunrise.length) {
      throw const FormatException('horizon profile');
    }
    return HorizonProfile(
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      height: json['inFloors'] as bool
          ? ObserverHeight.floors(height)
          : ObserverHeight.meters(height),
      steady: json['steady'] as bool,
      firstBearing: (json['firstBearing'] as num).toDouble(),
      sunriseDips: sunrise,
      sunsetDips: sunset,
    );
  }
}

/// زاوية الشمس من الشمال (0..180) حين تكون منخفضة [depression] درجة: جهة الشرق
/// شروقاً، وجهة الغرب غروباً.
double sunBearing(double latitude, double declination, double depression) {
  const rad = math.pi / 180;
  final cosine = (math.sin(declination * rad) +
          math.sin(latitude * rad) * math.sin(depression * rad)) /
      (math.cos(latitude * rad) * math.cos(depression * rad));
  return math.acos(cosine.clamp(-1.0, 1.0)) / rad;
}

/// كل الاتجاهات التي تشرق منها الشمس (وتغرب في نظيرها) على مدار السنة عند [latitude].
List<double> yearBearings(double latitude) {
  final extremes = [
    for (final declination in const [-23.45, 23.45])
      for (final depression in const [0.0, 5.0])
        sunBearing(latitude, declination, depression),
  ];
  const step = HorizonProfile.bearingStep;
  final first = (extremes.reduce(math.min) / step).floor();
  final last = (extremes.reduce(math.max) / step).ceil();
  return [for (var i = first; i <= last; i++) i * step];
}
