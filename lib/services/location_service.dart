import 'package:geolocator/geolocator.dart';

typedef Coordinate = ({double latitude, double longitude});

/// 위치를 알 수 없을 때 쓰는 기본 위치(서울시청)
const Coordinate seoulCityHall = (latitude: 37.5666, longitude: 126.9784);

enum LocationFailure {
  denied('위치 권한이 없어 서울시청 주변을 보여 드립니다.'),
  unavailable('현재 위치를 찾지 못해 서울시청 주변을 보여 드립니다.');

  const LocationFailure(this.message);
  final String message;
}

/// 현재 위치를 조회 시점에만 읽는다. 저장하거나 전송하지 않는다.
class LocationService {
  const LocationService();

  Future<({Coordinate? position, LocationFailure? failure})> locate() async {
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return (position: null, failure: LocationFailure.denied);
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 10),
        ),
      );
      return (
        position: (latitude: p.latitude, longitude: p.longitude),
        failure: null,
      );
    } catch (_) {
      // 위치 서비스 꺼짐, 시간 초과 등
      return (position: null, failure: LocationFailure.unavailable);
    }
  }
}
