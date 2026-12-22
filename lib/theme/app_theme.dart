import 'package:material_ui/material_ui.dart';

/// 앱의 모든 색을 정의하는 곳. 화면 코드에는 색 값을 직접 쓰지 않는다.
abstract final class AppTheme {
  static const _seed = Color(0xFF1E5EFF);

  static final light = _build(
    Brightness.light,
    const StatusColors(open: Color(0xFF1B7A35), closed: Color(0xFF5F6368)),
  );

  static final dark = _build(
    Brightness.dark,
    const StatusColors(open: Color(0xFF7DDA94), closed: Color(0xFFB0B4BA)),
  );

  static ThemeData _build(Brightness brightness, StatusColors status) =>
      ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: _seed,
          brightness: brightness,
        ),
        extensions: [status],
      );
}

/// 운영 상태 표시 색 (운영 중: 초록, 운영 종료·정보 없음: 회색)
class StatusColors extends ThemeExtension<StatusColors> {
  const StatusColors({required this.open, required this.closed});

  final Color open;
  final Color closed;

  @override
  StatusColors copyWith({Color? open, Color? closed}) =>
      StatusColors(open: open ?? this.open, closed: closed ?? this.closed);

  @override
  StatusColors lerp(StatusColors? other, double t) => other == null
      ? this
      : StatusColors(
          open: Color.lerp(open, other.open, t)!,
          closed: Color.lerp(closed, other.closed, t)!,
        );
}
