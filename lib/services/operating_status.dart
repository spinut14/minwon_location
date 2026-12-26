import '../models/kiosk.dart';
import '../models/operating_hours.dart';

enum OperatingStatus {
  open('운영 중'),
  closed('운영 종료'),
  unknown('운영 시간 정보 없음');

  const OperatingStatus(this.label);
  final String label;
}

/// [now] 시점의 운영 여부를 한국 시간 기준으로 계산한다.
///
/// 토·일을 주말로 본다. 공휴일은 아직 구분하지 않는다.
OperatingStatus operatingStatusAt(Kiosk kiosk, DateTime now) {
  // 기기 시간대와 상관없이 한국 시간(UTC+9)으로 맞춘다.
  final kst = now.toUtc().add(const Duration(hours: 9));
  final minute = kst.hour * 60 + kst.minute;

  // 자정을 넘겨 운영하는 전날 영업분을 먼저 확인한다.
  final yesterday = _hoursOn(kiosk, _previousWeekday(kst.weekday));
  if (yesterday != null &&
      yesterday.crossesMidnight &&
      minute < yesterday.closeMinute) {
    return OperatingStatus.open;
  }

  final today = _hoursOn(kiosk, kst.weekday);
  if (today == null) {
    return _isClosedDay(kiosk, kst.weekday)
        ? OperatingStatus.closed
        : OperatingStatus.unknown;
  }
  final isOpen =
      minute >= today.openMinute &&
      (today.crossesMidnight || minute < today.closeMinute);
  return isOpen ? OperatingStatus.open : OperatingStatus.closed;
}

bool _isClosedDay(Kiosk kiosk, int weekday) =>
    (_isWeekend(weekday) && kiosk.weekendClosed) ||
    (weekday == DateTime.sunday && kiosk.sundayClosed);

bool _isWeekend(int weekday) => weekday >= DateTime.saturday;

int _previousWeekday(int weekday) =>
    weekday == DateTime.monday ? DateTime.sunday : weekday - 1;

OperatingHours? _hoursOn(Kiosk kiosk, int weekday) {
  if (_isClosedDay(kiosk, weekday)) return null;
  return _isWeekend(weekday) ? kiosk.weekend : kiosk.weekday;
}
