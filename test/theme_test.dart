import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_finder/main.dart';
import 'package:kiosk_finder/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance() + 0.05;
  final y = b.computeLuminance() + 0.05;
  return x > y ? x / y : y / x;
}

void main() {
  test('운영 상태 색은 배경과 WCAG AA(4.5:1) 대비를 만족한다', () {
    for (final theme in [AppTheme.light, AppTheme.dark]) {
      final status = theme.extension<StatusColors>()!;
      final scheme = theme.colorScheme;
      for (final background in [scheme.surface, scheme.surfaceContainerLow]) {
        expect(contrast(status.open, background), greaterThanOrEqualTo(4.5));
        expect(contrast(status.closed, background), greaterThanOrEqualTo(4.5));
      }
    }
  });

  testWidgets('앱이 실행된다', (tester) async {
    await tester.pumpWidget(const KioskFinderApp());
    expect(find.text('무인민원발급기 찾기'), findsOneWidget);
  });
}
