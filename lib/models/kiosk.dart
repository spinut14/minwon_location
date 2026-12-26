import 'operating_hours.dart';

/// 발급 가능 서류 한 종류
typedef IssuableDocument = ({String name, String category});

/// 무인민원발급기 한 대.
class Kiosk {
  const Kiosk({
    required this.id,
    required this.name,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.locationDetail = '',
    this.category = '',
    this.weekday,
    this.weekend,
    this.weekendClosed = false,
    this.sundayClosed = false,
    this.note = '',
    this.documents = const [],
  });

  final String id;

  /// 설치 장소명
  final String name;
  final String address;
  final double latitude;
  final double longitude;

  /// 건물 안 설치 위치 설명 (예: "1층 민원실 옆")
  final String locationDetail;

  /// 시설 구분
  final String category;

  /// 평일 운영 시간. null이면 정보 없음.
  final OperatingHours? weekday;

  /// 주말 운영 시간. null이면 정보 없음 또는 휴무([weekendClosed]로 구분).
  final OperatingHours? weekend;
  final bool weekendClosed;

  /// 토요일은 [weekend] 시간에 열고 일요일은 쉰다.
  final bool sundayClosed;

  /// 운영 시간 참고 문구 (원본 그대로)
  final String note;

  /// 발급 가능 서류
  final List<IssuableDocument> documents;

  factory Kiosk.fromJson(
    Map<String, dynamic> json, {
    List<IssuableDocument> documents = const [],
  }) {
    OperatingHours? hours(String key) {
      final value = json[key];
      if (value is! List || value.length != 2) return null;
      return OperatingHours.tryParse(value[0] as String?, value[1] as String?);
    }

    return Kiosk(
      id: json['id'] as String,
      name: json['name'] as String,
      address: json['address'] as String,
      latitude: (json['lat'] as num).toDouble(),
      longitude: (json['lng'] as num).toDouble(),
      locationDetail: json['locationDetail'] as String? ?? '',
      category: json['category'] as String? ?? '',
      weekday: hours('weekday'),
      weekend: hours('weekend'),
      weekendClosed: json['weekendClosed'] as bool? ?? false,
      sundayClosed: json['sundayClosed'] as bool? ?? false,
      note: json['note'] as String? ?? '',
      documents: documents,
    );
  }
}
