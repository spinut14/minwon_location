import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_finder/models/kiosk.dart';
import 'package:kiosk_finder/models/operating_hours.dart';
import 'package:kiosk_finder/screens/detail_screen.dart';
import 'package:kiosk_finder/screens/home_screen.dart';
import 'package:kiosk_finder/screens/search_screen.dart';
import 'package:kiosk_finder/services/geocoder.dart';
import 'package:kiosk_finder/services/kiosk_repository.dart';
import 'package:kiosk_finder/services/location_service.dart';
import 'package:kiosk_finder/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

class FakeRepository extends KioskRepository {
  const FakeRepository(this.kiosks);
  final List<Kiosk>? kiosks;

  @override
  Future<List<Kiosk>> load() async => kiosks ?? (throw Exception('시험용 오류'));
}

class FakeLocation extends LocationService {
  FakeLocation({this.position, this.failure});
  Coordinate? position;
  LocationFailure? failure;

  @override
  Future<({Coordinate? position, LocationFailure? failure})> locate() async =>
      (position: position, failure: failure);
}

class FakeGeocoder extends Geocoder {
  FakeGeocoder({this.error});
  String? error;
  final requested = <String>[];

  @override
  Future<Coordinate?> locate(Kiosk kiosk) async {
    requested.add(kiosk.id);
    if (error case final message?) throw GeocodeException(message);
    return kiosk.area;
  }
}

const seoul = Kiosk(
  id: 's',
  name: '서울 시험용',
  address: '',
  geocodeQuery: '서울',
  area: (latitude: 37.57, longitude: 126.98),
  weekday: OperatingHours(openMinute: 540, closeMinute: 1080),
);
const busan = Kiosk(
  id: 'b',
  name: '부산 시험용',
  address: '',
  geocodeQuery: '부산',
  area: (latitude: 35.18, longitude: 129.08),
  weekday: OperatingHours.allDay,
);

void main() {
  Future<void> open(
    WidgetTester tester, {
    List<Kiosk>? kiosks = const [busan, seoul],
    required FakeLocation location,
    FakeGeocoder? geocoder,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light,
        home: HomeScreen(
          repository: FakeRepository(kiosks),
          locationService: location,
          geocoder: geocoder ?? FakeGeocoder(),
          // 한국 시간 월요일 20시
          now: () => DateTime.utc(2026, 12, 21, 11),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<String> names(WidgetTester tester) => [
    for (final tile in tester.widgetList<ListTile>(
      find.descendant(
        of: find.byType(SliverList),
        matching: find.byType(ListTile),
      ),
    ))
      (tile.title! as Text).data!,
  ];

  testWidgets('권한이 없으면 안내하고 서울시청 기준으로 정렬한다', (tester) async {
    await open(tester, location: FakeLocation(failure: LocationFailure.denied));
    expect(find.text(LocationFailure.denied.message), findsOneWidget);
    expect(names(tester), ['서울 시험용', '부산 시험용']);
    expect(find.text('운영 종료'), findsOneWidget);
    expect(find.text('운영 중'), findsOneWidget);
  });

  testWidgets('내 위치 버튼을 누르면 새 위치 기준으로 다시 정렬한다', (tester) async {
    final location = FakeLocation(failure: LocationFailure.unavailable);
    await open(tester, location: location);
    location
      ..position = (latitude: 35.18, longitude: 129.08)
      ..failure = null;
    await tester.tap(find.byTooltip('내 위치로 돌아가기'));
    await tester.pumpAndSettle();
    expect(names(tester), ['부산 시험용', '서울 시험용']);
    expect(find.text(LocationFailure.unavailable.message), findsNothing);
  });

  testWidgets('운영 중 필터', (tester) async {
    await open(tester, location: FakeLocation(position: seoulCityHall));
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(names(tester), ['부산 시험용']);
  });

  testWidgets('목록을 누르면 상세 화면이 열린다', (tester) async {
    await open(tester, location: FakeLocation(position: seoulCityHall));
    await tester.tap(find.text('서울 시험용'));
    await tester.pumpAndSettle();
    expect(find.byType(DetailScreen), findsOneWidget);
    expect(find.text('평일  09:00~18:00'), findsOneWidget);
  });

  testWidgets('권한이 없을 때 안내에서 검색으로 이동하고 고르면 돌아온다', (tester) async {
    await open(tester, location: FakeLocation(failure: LocationFailure.denied));
    await tester.tap(find.text('지역 검색'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '없는 곳');
    await tester.pump();
    expect(find.text('검색 결과가 없습니다.'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '부산');
    await tester.pump();
    expect(find.text('서울 시험용'), findsNothing);
    await tester.tap(find.text('부산 시험용'));
    await tester.pumpAndSettle();
    expect(find.byType(SearchScreen), findsNothing);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('부산 시험용 주변'), findsOneWidget);
    expect(names(tester), ['부산 시험용', '서울 시험용']);
  });

  testWidgets('가까운 30곳만 조회하고 더 보기를 누르면 이어서 조회한다', (tester) async {
    final geocoder = FakeGeocoder();
    await open(
      tester,
      kiosks: [
        for (var i = 69; i >= 0; i--)
          Kiosk(
            id: '$i',
            name: '발급기 $i',
            address: '',
            geocodeQuery: '$i',
            area: (latitude: 37.5666 + i * 0.001, longitude: 126.9784),
          ),
      ],
      location: FakeLocation(position: seoulCityHall),
      geocoder: geocoder,
    );
    expect(geocoder.requested, [for (var i = 0; i < 30; i++) '$i']);

    // 필터나 화면을 다시 그려도 이미 아는 좌표는 조회하지 않는다.
    await tester.tap(find.byTooltip('내 위치로 돌아가기'));
    await tester.pumpAndSettle();
    expect(geocoder.requested, hasLength(30));

    await tester.scrollUntilVisible(
      find.text('더 보기'),
      400,
      scrollable: find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ),
    );
    await tester.ensureVisible(find.text('더 보기'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('더 보기'));
    await tester.pumpAndSettle();
    expect(geocoder.requested, [for (var i = 0; i < 60; i++) '$i']);
  });

  testWidgets('좌표 조회에 실패해도 목록은 보여 주고 다시 시도할 수 있다', (tester) async {
    final geocoder = FakeGeocoder(error: '시험용 조회 오류');
    await open(
      tester,
      location: FakeLocation(position: seoulCityHall),
      geocoder: geocoder,
    );
    expect(find.text('시험용 조회 오류'), findsOneWidget);
    expect(names(tester), ['서울 시험용', '부산 시험용']);
    expect(find.textContaining('km'), findsNothing);

    geocoder.error = null;
    await tester.tap(find.text('다시 시도'));
    await tester.pumpAndSettle();
    expect(find.text('시험용 조회 오류'), findsNothing);
    expect(find.textContaining('km'), findsOneWidget);
  });

  testWidgets('데이터를 읽지 못하면 다시 시도할 수 있다', (tester) async {
    await open(
      tester,
      kiosks: null,
      location: FakeLocation(position: seoulCityHall),
    );
    expect(find.text('다시 시도'), findsOneWidget);
  });

  test('서류 묶음을 발급기에 연결한다', () {
    final kiosks = parseKiosks({
      'documents': [
        {'name': '토지대장', 'category': '토지'},
        {'name': '병적증명서', 'category': '병무'},
      ],
      'documentSets': [
        [1],
      ],
      'kiosks': [
        for (final set in [0, null])
          {
            'id': '$set',
            'name': '',
            'address': '',
            'query': '',
            'area': [37.5, 127],
            'documentSet': set,
          },
      ],
    });
    expect(kiosks.first.documents.single.name, '병적증명서');
    expect(kiosks.last.documents, isEmpty);
  });

  test('앱에 포함된 데이터를 읽을 수 있다', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final kiosks = await const KioskRepository().load();
    expect(kiosks, isNotEmpty);
    expect({for (final k in kiosks) k.id}, hasLength(kiosks.length));
    expect(kiosks.every((k) => k.documents.isNotEmpty), isTrue);
  });
}
