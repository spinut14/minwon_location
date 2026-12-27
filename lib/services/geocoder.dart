import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../models/kiosk.dart';

/// 좌표를 조회하지 못한 이유. [message]는 화면에 그대로 보여 준다.
class GeocodeException implements Exception {
  const GeocodeException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 국토교통부(브이월드) 지오코더로 주소의 좌표를 조회한다.
///
/// 이용 조건에 따라 결과를 파일이나 DB에 저장하지 않는다. 같은 화면을 다시 그릴
/// 때 반복 호출하지 않도록 앱이 켜져 있는 동안 메모리에만 둔다.
class Geocoder {
  Geocoder({
    http.Client? client,
    this.apiKey = const String.fromEnvironment('VWORLD_API_KEY'),
    this.domain = const String.fromEnvironment('VWORLD_DOMAIN'),
  }) : _client = client ?? http.Client();

  static const _timeout = Duration(seconds: 10);

  final http.Client _client;
  final String apiKey;

  /// 인증키를 발급받을 때 등록한 서비스 URL. 등록하지 않았으면 빈 값.
  final String domain;

  final _session = <String, Future<Coordinate?>>{};

  /// 좌표를 돌려준다. 주소를 찾지 못하면 null, 조회에 실패하면
  /// [GeocodeException]을 던진다.
  Future<Coordinate?> locate(Kiosk kiosk) {
    final query = kiosk.geocodeQuery;
    return _session[query] ??= _request(query)
        .onError<GeocodeException>((e, _) {
          // 실패는 기억하지 않아 다시 시도할 수 있다.
          _session.remove(query);
          throw e;
        });
  }

  Future<Coordinate?> _request(String address) async {
    if (apiKey.isEmpty) {
      throw const GeocodeException('좌표 조회 키가 설정되지 않았습니다.');
    }
    final uri = Uri.https('api.vworld.kr', '/req/address', {
      'service': 'address',
      'request': 'getcoord',
      'version': '2.0',
      'crs': 'epsg:4326',
      'type': 'road',
      'format': 'json',
      'refine': 'false',
      'simple': 'true',
      'address': address,
      'key': apiKey,
      if (domain.isNotEmpty) 'domain': domain,
    });
    final Map<String, dynamic> response;
    try {
      final reply = await _client.get(uri).timeout(_timeout);
      if (reply.statusCode != 200) {
        throw GeocodeException('좌표 조회 서버 오류입니다. (${reply.statusCode})');
      }
      final body = jsonDecode(utf8.decode(reply.bodyBytes));
      response = (body as Map<String, dynamic>)['response'];
      switch (response['status']) {
        case 'OK':
          final point = response['result']['point'];
          return (
            latitude: double.parse('${point['y']}'),
            longitude: double.parse('${point['x']}'),
          );
        case 'NOT_FOUND':
          return null;
      }
    } on GeocodeException {
      rethrow;
    } on TimeoutException {
      throw const GeocodeException('좌표 조회 시간이 초과되었습니다.');
    } on http.ClientException {
      throw const GeocodeException('인터넷에 연결되어 있지 않아 좌표를 조회하지 못했습니다.');
    } catch (e) {
      // 주소에 인증키가 들어 있으므로 uri는 남기지 않는다.
      debugPrint('좌표 응답 해석 실패: ${e.runtimeType}');
      throw const GeocodeException('좌표 조회 응답을 읽지 못했습니다.');
    }
    final error = response['error'];
    final code = error is Map ? '${error['code']}' : '';
    throw GeocodeException(switch (code) {
      'OVER_REQUEST_LIMIT' => '오늘 사용할 수 있는 좌표 조회 횟수를 넘었습니다.',
      _ => '좌표를 조회하지 못했습니다. ($code)',
    });
  }
}
