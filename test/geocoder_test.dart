import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:kiosk_finder/models/kiosk.dart';
import 'package:kiosk_finder/services/geocoder.dart';

const kiosk = Kiosk(
  id: '1',
  name: '',
  address: '',
  geocodeQuery: '서울특별시 종로구 사직로8길 60',
  area: (latitude: 0, longitude: 0),
);

void main() {
  final requests = <Uri>[];
  setUp(requests.clear);

  Geocoder geocoder(
    List<Object> replies, {
    String key = 'k',
    String domain = '',
  }) {
    final queue = [...replies];
    return Geocoder(
      apiKey: key,
      domain: domain,
      client: MockClient((request) async {
        requests.add(request.url);
        final reply = queue.removeAt(0);
        if (reply is Exception) throw reply;
        if (reply is int) return http.Response('', reply);
        return http.Response(
          jsonEncode({'response': reply}),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }),
    );
  }

  const ok = {
    'status': 'OK',
    'result': {
      'crs': 'EPSG:4326',
      'point': {'x': '126.9738', 'y': '37.5735'},
    },
  };
  Matcher fails(String text) => throwsA(
    isA<GeocodeException>().having((e) => e.message, '문구', contains(text)),
  );

  test('도로명주소로 조회하고 같은 주소는 다시 호출하지 않는다', () async {
    final g = geocoder([ok]);
    expect(await g.locate(kiosk), (latitude: 37.5735, longitude: 126.9738));
    await g.locate(kiosk);
    expect(requests, hasLength(1));
    final query = requests.single.queryParameters;
    expect(requests.single.host, 'api.vworld.kr');
    expect(query['type'], 'road');
    expect(query['address'], kiosk.geocodeQuery);
    expect(query.containsKey('domain'), isFalse);
  });

  test('서비스 URL을 등록한 키는 domain을 함께 보낸다', () async {
    await geocoder([ok], domain: 'https://example.com').locate(kiosk);
    expect(requests.single.queryParameters['domain'], 'https://example.com');
  });

  test('없는 주소는 null', () async {
    expect(
      await geocoder([
        {'status': 'NOT_FOUND'},
      ]).locate(kiosk),
      isNull,
    );
  });

  test('실패는 기억하지 않고 다시 조회한다', () async {
    final g = geocoder([http.ClientException('끊김'), ok]);
    await expectLater(g.locate(kiosk), fails('인터넷'));
    expect(await g.locate(kiosk), isNotNull);
  });

  test('오류를 구분해 알려 준다', () async {
    Map<String, Object> error(String code) => {
      'status': 'ERROR',
      'error': {'code': code, 'text': ''},
    };
    await expectLater(
      geocoder([error('OVER_REQUEST_LIMIT')]).locate(kiosk),
      fails('횟수'),
    );
    await expectLater(
      geocoder([error('INCORRECT_KEY')]).locate(kiosk),
      fails('INCORRECT_KEY'),
    );
    await expectLater(geocoder([502]).locate(kiosk), fails('502'));
    await expectLater(
      geocoder([
        {'status': 'OK'},
      ]).locate(kiosk),
      fails('응답'),
    );
    await expectLater(geocoder([], key: '').locate(kiosk), fails('키가'));
    expect(requests, hasLength(4));
  });
}
