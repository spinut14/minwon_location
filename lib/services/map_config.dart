import 'package:flutter/foundation.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';

/// 네이버 지도 인증 설정. 값은 env.json에서 읽는다.
abstract final class MapConfig {
  static const _clientId = String.fromEnvironment('NAVER_MAP_CLIENT_ID');

  static bool get hasKey => _clientId.isNotEmpty;

  /// 지도를 띄울 수 없는 이유. 문제가 없으면 null.
  static final error = ValueNotifier<String?>(
    hasKey ? null : '지도 키가 설정되지 않았습니다.',
  );

  static Future<void> initialize() async {
    if (!hasKey) return;
    try {
      await FlutterNaverMap().init(
        clientId: _clientId,
        onAuthFailed: (e) {
          debugPrint('네이버 지도 인증 실패: $e');
          error.value = '지도를 불러오지 못했습니다.';
        },
      );
    } catch (e) {
      debugPrint('네이버 지도 초기화 실패: $e');
      error.value = '지도를 불러오지 못했습니다.';
    }
  }
}
