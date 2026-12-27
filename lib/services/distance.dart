import 'dart:math';

import '../models/kiosk.dart';

/// 두 좌표 사이의 직선 거리(미터). 기기 안에서만 계산한다.
double distanceMeters(Coordinate a, Coordinate b) {
  const earthRadius = 6371000.0;
  double rad(double degree) => degree * pi / 180;
  final dLat = rad(b.latitude - a.latitude);
  final dLng = rad(b.longitude - a.longitude);
  final h =
      pow(sin(dLat / 2), 2) +
      cos(rad(a.latitude)) * cos(rad(b.latitude)) * pow(sin(dLng / 2), 2);
  return 2 * earthRadius * asin(min(1, sqrt(h)));
}

/// 예: 350 → "350m", 1234 → "1.2km"
String formatDistance(double meters) => meters.round() < 1000
    ? '${meters.round()}m'
    : '${(meters / 1000).toStringAsFixed(1)}km';
