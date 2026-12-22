import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'theme/app_theme.dart';

void main() => runApp(const KioskFinderApp());

class KioskFinderApp extends StatelessWidget {
  const KioskFinderApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: '무인민원발급기 찾기',
    theme: AppTheme.light,
    darkTheme: AppTheme.dark,
    home: const HomeScreen(),
  );
}
