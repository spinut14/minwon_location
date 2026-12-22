import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_finder/models/kiosk.dart';
import 'package:kiosk_finder/services/distance.dart';

void main() {
  Kiosk at(String id, double lat, double lng) =>
      Kiosk(id: id, name: id, address: '', latitude: lat, longitude: lng);

  test('위도 1도는 약 111km', () {
    expect(distanceMeters(37, 127, 38, 127), closeTo(111195, 10));
  });

  test('가까운 순서로 정렬한다', () {
    final sorted = sortByDistance(
      [
        at('부산', 35.1796, 129.0756),
        at('강남', 37.5172, 127.0473),
        at('시청', 37.5666, 126.9784),
      ],
      37.5663,
      126.9779,
    );
    expect(sorted.map((e) => e.kiosk.id), ['시청', '강남', '부산']);
  });

  test('거리 표시', () {
    expect(formatDistance(349.6), '350m');
    expect(formatDistance(999.7), '1.0km');
    expect(formatDistance(1234), '1.2km');
  });
}
