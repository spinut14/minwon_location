import 'package:material_ui/material_ui.dart';

/// 지도 SDK가 정해지면 3단계에서 메인 지도 화면으로 바꾼다.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('무인민원발급기 찾기')),
    body: const Center(child: Text('지도 화면을 준비하고 있습니다.')),
  );
}
