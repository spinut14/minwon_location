import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_finder/models/kiosk.dart';
import 'package:kiosk_finder/models/operating_hours.dart';
import 'package:kiosk_finder/screens/detail_screen.dart';
import 'package:kiosk_finder/services/directions.dart';
import 'package:kiosk_finder/services/geocoder.dart';
import 'package:kiosk_finder/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

class FakeDirections extends DirectionsService {
  FakeDirections(this.apps, {this.succeeds = true});
  final List<MapApp> apps;
  final bool succeeds;
  final opened = <(MapApp, Coordinate)>[];

  @override
  Future<List<MapApp>> installedApps() async => apps;

  @override
  Future<bool> open(MapApp app, String name, Coordinate position) async {
    opened.add((app, position));
    return succeeds;
  }
}

const position = (latitude: 37.5, longitude: 127.1);

class FakeGeocoder extends Geocoder {
  FakeGeocoder(this.result);
  final Coordinate? result;

  @override
  Future<Coordinate?> locate(Kiosk kiosk) async => result;
}

const kiosk = Kiosk(
  id: '1',
  name: '시험용 역',
  address: '서울 시험로 1',
  geocodeQuery: '서울 시험로 1',
  area: (latitude: 0, longitude: 0),
  locationDetail: '3번 출구 방향 대합실',
  weekday: OperatingHours(openMinute: 540, closeMinute: 1080),
  weekend: OperatingHours(openMinute: 540, closeMinute: 780),
  sundayClosed: true,
  note: '일,공휴일 운영 안함',
  documents: [(name: '병적증명서', category: '병무')],
);

void main() {
  Future<void> open(
    WidgetTester tester,
    FakeDirections directions, {
    Coordinate? found = position,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: DetailScreen(
        kiosk: kiosk,
        directions: directions,
        geocoder: FakeGeocoder(found),
        // 한국 시간 월요일 10시
        now: () => DateTime.utc(2026, 12, 21, 1),
      ),
    ),
  );

  testWidgets('설치 위치, 운영 시간, 서류를 보여 준다', (tester) async {
    await open(tester, FakeDirections([]));
    expect(find.text('운영 중'), findsOneWidget);
    expect(find.text('3번 출구 방향 대합실'), findsOneWidget);
    expect(find.text('평일  09:00~18:00'), findsOneWidget);
    expect(find.text('토요일  09:00~13:00'), findsOneWidget);
    expect(find.text('일요일  휴무'), findsOneWidget);
    await tester.ensureVisible(find.text('병무 (1)'));
    await tester.tap(find.text('병무 (1)'));
    await tester.pumpAndSettle();
    expect(find.text('병적증명서'), findsOneWidget);
  });

  testWidgets('주소를 복사한다', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    await open(tester, FakeDirections([]));
    await tester.tap(find.byTooltip('주소 복사'));
    await tester.pump();
    expect(copied, '서울 시험로 1');
    expect(find.text('주소를 복사했습니다.'), findsOneWidget);
  });

  testWidgets('지도 앱이 여러 개면 고르게 한다', (tester) async {
    final directions = FakeDirections([MapApp.kakao, MapApp.apple]);
    await open(tester, directions);
    await tester.tap(find.text('길찾기'));
    await tester.pumpAndSettle();
    expect(find.text('네이버 지도'), findsNothing);
    await tester.tap(find.text('카카오맵'));
    await tester.pumpAndSettle();
    expect(directions.opened, [(MapApp.kakao, position)]);
  });

  testWidgets('지도 앱이 없거나 열지 못하면 알려 준다', (tester) async {
    await open(tester, FakeDirections([]));
    await tester.tap(find.text('길찾기'));
    await tester.pump();
    expect(find.textContaining('설치하면'), findsOneWidget);

    await open(tester, FakeDirections([MapApp.naver], succeeds: false));
    await tester.tap(find.text('길찾기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('열지 못했습니다'), findsOneWidget);
  });

  testWidgets('좌표를 찾지 못하면 길찾기 대신 알려 준다', (tester) async {
    final directions = FakeDirections([MapApp.naver]);
    await open(tester, directions, found: null);
    await tester.tap(find.text('길찾기'));
    await tester.pumpAndSettle();
    expect(find.textContaining('좌표를 찾지 못했습니다'), findsOneWidget);
    expect(directions.opened, isEmpty);
  });

  test('길찾기 주소', () {
    expect(
      MapApp.kakao.directionsTo(kiosk.name, position).toString(),
      'kakaomap://route?ep=37.5,127.1&by=FOOT',
    );
    final naver = MapApp.naver.directionsTo(kiosk.name, position);
    expect(naver.scheme, 'nmap');
    expect(naver.queryParameters['dname'], '시험용 역');
  });
}
