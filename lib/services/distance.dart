import 'dart:math';

import '../models/kiosk.dart';

/// 두 좌표 사이의 직선 거리(미터). 기기 안에서만 계산한다.
double distanceMeters(double lat1, double lng1, double lat2, double lng2) {
  const earthRadius = 6371000.0;
  double rad(double degree) => degree * pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a =
      pow(sin(dLat / 2), 2) +
      cos(rad(lat1)) * cos(rad(lat2)) * pow(sin(dLng / 2), 2);
  return 2 * earthRadius * asin(min(1, sqrt(a)));
}

/// 예: 350 → "350m", 1234 → "1.2km"
String formatDistance(double meters) => meters.round() < 1000
    ? '${meters.round()}m'
    : '${(meters / 1000).toStringAsFixed(1)}km';

/// 기준 좌표에서 가까운 순서로 정렬한다.
List<({Kiosk kiosk, double meters})> sortByDistance(
  Iterable<Kiosk> kiosks,
  double latitude,
  double longitude,
) => [
  for (final k in kiosks)
    (
      kiosk: k,
      meters: distanceMeters(latitude, longitude, k.latitude, k.longitude),
    ),
]..sort((a, b) => a.meters.compareTo(b.meters));
