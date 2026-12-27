import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_finder/models/kiosk.dart';
import 'package:kiosk_finder/services/search.dart';

void main() {
  Kiosk at(String name, String address) => Kiosk(
    id: name,
    name: name,
    address: address,
    geocodeQuery: address,
    area: (latitude: 37.5, longitude: 127),
  );
  final kiosks = [
    at('역삼역', '서울특별시 강남구 역삼로 1'),
    at('강남구청', '서울특별시 강남구 학동로 426'),
    at('경복궁역', '서울특별시 종로구 사직로 130'),
  ];
  List<String> names(String query) => [
    for (final k in searchKiosks(kiosks, query)) k.name,
  ];

  test('장소명과 지역명으로 찾고 장소명 일치를 앞에 둔다', () {
    expect(names('강남구'), ['강남구청', '역삼역']);
    expect(names(' 강남구  역삼 '), ['역삼역']);
    expect(names('종로'), ['경복궁역']);
  });

  test('빈 검색어와 없는 곳은 결과가 없다', () {
    expect(names('  '), isEmpty);
    expect(names('제주'), isEmpty);
  });
}
