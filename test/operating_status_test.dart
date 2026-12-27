import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_finder/models/kiosk.dart';
import 'package:kiosk_finder/models/operating_hours.dart';
import 'package:kiosk_finder/services/operating_status.dart';

/// 한국 시간으로 시각을 만든다. 2026-12-21은 월요일.
DateTime kst(int day, int hour, [int minute = 0]) =>
    DateTime.utc(2026, 12, day, hour - 9, minute);

Kiosk kiosk({
  List<String>? weekday,
  List<String>? weekend,
  bool weekendClosed = false,
  bool sundayClosed = false,
}) => Kiosk.fromJson({
  'id': '1',
  'name': '시험용',
  'address': '',
  'query': '',
  'area': [37.5, 127],
  'weekday': weekday,
  'weekend': weekend,
  'weekendClosed': weekendClosed,
  'sundayClosed': sundayClosed,
});

void main() {
  test('평일 시작 시각은 포함하고 종료 시각은 제외한다', () {
    final k = kiosk(weekday: ['09:00', '18:00']);
    expect(operatingStatusAt(k, kst(21, 8, 59)), OperatingStatus.closed);
    expect(operatingStatusAt(k, kst(21, 9)), OperatingStatus.open);
    expect(operatingStatusAt(k, kst(21, 17, 59)), OperatingStatus.open);
    expect(operatingStatusAt(k, kst(21, 18)), OperatingStatus.closed);
  });

  test('주말은 주말 시간을 쓰고 휴무와 정보 없음을 구분한다', () {
    final hours = ['09:00', '18:00'];
    expect(
      operatingStatusAt(
        kiosk(weekday: hours, weekend: ['10:00', '12:00']),
        kst(26, 13),
      ),
      OperatingStatus.closed,
    );
    expect(
      operatingStatusAt(
        kiosk(weekday: hours, weekendClosed: true),
        kst(26, 11),
      ),
      OperatingStatus.closed,
    );
    expect(
      operatingStatusAt(kiosk(weekday: hours), kst(26, 11)),
      OperatingStatus.unknown,
    );
  });

  test('자정을 넘기면 다음 날 새벽까지 운영 중이다', () {
    final k = kiosk(weekday: ['06:00', '01:00'], weekendClosed: true);
    expect(operatingStatusAt(k, kst(21, 23, 30)), OperatingStatus.open);
    expect(operatingStatusAt(k, kst(26, 0, 30)), OperatingStatus.open);
    expect(operatingStatusAt(k, kst(26, 1)), OperatingStatus.closed);
    // 월요일 새벽은 휴무인 일요일의 연장이 아니다.
    expect(operatingStatusAt(k, kst(21, 0, 30)), OperatingStatus.closed);
  });

  test('일요일만 쉬는 곳은 토요일에 운영한다', () {
    final k = kiosk(weekend: ['09:00', '13:00'], sundayClosed: true);
    expect(operatingStatusAt(k, kst(26, 10)), OperatingStatus.open);
    expect(operatingStatusAt(k, kst(27, 10)), OperatingStatus.closed);
  });

  test('24시간 운영', () {
    final k = kiosk(weekday: ['00:00', '24:00']);
    expect(k.weekday, OperatingHours.allDay);
    expect('${k.weekday}', '24시간');
    expect(operatingStatusAt(k, kst(21, 0)), OperatingStatus.open);
    expect(operatingStatusAt(k, kst(21, 23, 59)), OperatingStatus.open);
  });

  test('잘못된 시간은 정보 없음으로 처리한다', () {
    for (final (open, close) in [
      (null, '18:00'),
      ('', ''),
      ('9시', '18시'),
      ('09:60', '18:00'),
      ('09:00', '24:30'),
      ('00:00', '00:00'),
    ]) {
      expect(OperatingHours.tryParse(open, close), isNull);
    }
  });
}
