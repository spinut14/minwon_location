/// 하루의 운영 시간. 자정부터 지난 분(0~1440)으로 저장한다.
///
/// 종료가 시작보다 이르면 자정을 넘겨 다음 날까지 운영하는 것으로 본다.
class OperatingHours {
  const OperatingHours({required this.openMinute, required this.closeMinute})
    : assert(openMinute >= 0 && openMinute < 1440),
      assert(closeMinute >= 0 && closeMinute <= 1440);

  static const allDay = OperatingHours(openMinute: 0, closeMinute: 1440);

  final int openMinute;
  final int closeMinute;

  bool get isAllDay => openMinute == 0 && closeMinute == 1440;
  bool get crossesMidnight => closeMinute < openMinute;

  /// "HH:mm" 두 개로 만든다. 값이 없거나 형식이 틀리면 null(정보 없음).
  static OperatingHours? tryParse(String? open, String? close) {
    final o = _parseMinute(open);
    final c = _parseMinute(close);
    if (o == null || c == null || o == 1440 || o == c) return null;
    return OperatingHours(openMinute: o, closeMinute: c);
  }

  static int? _parseMinute(String? text) {
    final match = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text?.trim() ?? '');
    if (match == null) return null;
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    if (minute > 59 || hour > 24 || (hour == 24 && minute > 0)) return null;
    return hour * 60 + minute;
  }

  static String _format(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:'
      '${(minute % 60).toString().padLeft(2, '0')}';

  String get openText => _format(openMinute);
  String get closeText => _format(closeMinute);

  @override
  String toString() => isAllDay ? '24시간' : '$openText~$closeText';

  @override
  bool operator ==(Object other) =>
      other is OperatingHours &&
      other.openMinute == openMinute &&
      other.closeMinute == closeMinute;

  @override
  int get hashCode => Object.hash(openMinute, closeMinute);
}
