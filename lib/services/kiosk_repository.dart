import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/kiosk.dart';

/// 앱에 포함된 발급기 데이터를 읽는다. 네트워크가 없어도 동작한다.
class KioskRepository {
  const KioskRepository();

  Future<List<Kiosk>> load() async {
    final text = await rootBundle.loadString('assets/data/kiosks.json');
    return parseKiosks(jsonDecode(text) as Map<String, dynamic>);
  }
}

/// tool/build_data.py가 만든 데이터를 읽는다.
///
/// 서류 구성이 같은 발급기는 같은 목록을 공유한다.
List<Kiosk> parseKiosks(Map<String, dynamic> json) {
  final documents = [
    for (final d in (json['documents'] as List).cast<Map<String, dynamic>>())
      (name: d['name'] as String, category: d['category'] as String),
  ];
  final sets = [
    for (final numbers in json['documentSets'] as List)
      [for (final n in numbers as List) documents[n as int]],
  ];
  return [
    for (final item in (json['kiosks'] as List).cast<Map<String, dynamic>>())
      Kiosk.fromJson(
        item,
        documents: switch (item['documentSet']) {
          final int n => sets[n],
          _ => const [],
        },
      ),
  ];
}
