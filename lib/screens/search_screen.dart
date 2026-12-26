import 'package:material_ui/material_ui.dart';

import '../models/kiosk.dart';
import '../services/search.dart';

/// 지역명이나 장소명으로 찾는 화면. 고른 발급기를 이전 화면에 돌려준다.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.kiosks});

  final List<Kiosk> kiosks;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final results = searchKiosks(widget.kiosks, _query);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: '지역명 또는 장소명 (예: 강남구)',
            border: InputBorder.none,
          ),
          onChanged: (value) => setState(() => _query = value),
        ),
      ),
      body: results.isEmpty
          ? Center(
              child: Text(
                _query.trim().isEmpty ? '지역명이나 장소명을 입력하세요.' : '검색 결과가 없습니다.',
              ),
            )
          : ListView.builder(
              itemCount: results.length,
              itemBuilder: (context, i) => ListTile(
                title: Text(results[i].name),
                subtitle: Text(results[i].address),
                onTap: () => Navigator.pop(context, results[i]),
              ),
            ),
    );
  }
}
