import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_finder/services/distance.dart';

void main() {
  test('위도 1도는 약 111km', () {
    expect(
      distanceMeters(
        (latitude: 37, longitude: 127),
        (latitude: 38, longitude: 127),
      ),
      closeTo(111195, 10),
    );
  });

  test('거리 표시', () {
    expect(formatDistance(349.6), '350m');
    expect(formatDistance(999.7), '1.0km');
    expect(formatDistance(1234), '1.2km');
  });
}
