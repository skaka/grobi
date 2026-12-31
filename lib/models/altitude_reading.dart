import 'dart:math' as math;

import 'package:geolocator/geolocator.dart';

import 'location_data.dart';

/// قراءة ارتفاع الجوال فوق سطح البحر، ومكان قياسها.
class AltitudeReading {
  final double meters;
  final double accuracy; // ± متر
  final double latitude;
  final double longitude;

  const AltitudeReading({
    required this.meters,
    required this.accuracy,
    required this.latitude,
    required this.longitude,
  });

  bool _isNear(double lat, double lon) =>
      Geolocator.distanceBetween(latitude, longitude, lat, lon) <=
      kRefreshDistanceMeters;

  /// هل تصلح لموقع [loc]؟ الموقع اليدوي أو الافتراضي ليس مكان الجوال، والأبعد من
  /// [kRefreshDistanceMeters] قد يختلف ارتفاعه كثيراً (من أبها إلى جدة 2270 م).
  bool appliesTo(LocationData loc) =>
      loc.source == LocationSource.gps && _isNear(loc.latitude, loc.longitude);

  /// ما يُعتمد بعد القراءة [previous]: فرقٌ أصغر من خطأ القياس قرب المكان نفسه تذبذبُ
  /// GPS لا ارتفاعٌ جديد، فيبقى الرقم السابق ولا ينقلب المغرب دقيقة بين فتحة وأخرى.
  AltitudeReading settledFrom(AltitudeReading? previous) {
    if (previous == null ||
        !previous._isNear(latitude, longitude) ||
        (meters - previous.meters).abs() >
            math.min(accuracy, previous.accuracy)) {
      return this;
    }
    return AltitudeReading(
        meters: previous.meters,
        accuracy: previous.accuracy,
        latitude: latitude,
        longitude: longitude);
  }

  Map<String, dynamic> toJson() => {
        'meters': meters,
        'accuracy': accuracy,
        'latitude': latitude,
        'longitude': longitude,
      };

  factory AltitudeReading.fromJson(Map<String, dynamic> json) =>
      AltitudeReading(
        meters: (json['meters'] as num).toDouble(),
        accuracy: (json['accuracy'] as num).toDouble(),
        latitude: (json['latitude'] as num).toDouble(),
        longitude: (json['longitude'] as num).toDouble(),
      );
}
