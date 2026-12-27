import 'package:flutter/foundation.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/kiosk.dart';
import 'location_service.dart';

/// 길찾기를 넘길 외부 지도 앱. 출발지는 각 앱이 현재 위치로 정한다.
enum MapApp {
  kakao('카카오맵'),
  naver('네이버 지도'),
  apple('애플 지도');

  const MapApp(this.label);
  final String label;

  Uri directionsTo(String name, Coordinate position) {
    final (:latitude, :longitude) = position;
    return switch (this) {
      kakao => Uri.parse('kakaomap://route?ep=$latitude,$longitude&by=FOOT'),
      naver => Uri.parse(
        'nmap://route/walk?dlat=$latitude&dlng=$longitude'
        '&dname=${Uri.encodeComponent(name)}'
        '&appname=kr.kioskfinder.kioskFinder',
      ),
      apple => Uri.parse(
        'https://maps.apple.com/?daddr=$latitude,$longitude&dirflg=w',
      ),
    };
  }
}

class DirectionsService {
  const DirectionsService();

  /// 이 기기에 설치된 지도 앱
  Future<List<MapApp>> installedApps() async {
    final apps = <MapApp>[];
    for (final app in MapApp.values) {
      final available = app == MapApp.apple
          ? defaultTargetPlatform == TargetPlatform.iOS
          : await canLaunchUrl(app.directionsTo('', seoulCityHall));
      if (available) apps.add(app);
    }
    return apps;
  }

  Future<bool> open(MapApp app, String name, Coordinate position) => launchUrl(
    app.directionsTo(name, position),
    mode: LaunchMode.externalApplication,
  );
}
