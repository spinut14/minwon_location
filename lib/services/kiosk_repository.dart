import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/kiosk.dart';

/// 앱에 포함된 발급기 데이터를 읽는다. 네트워크가 없어도 동작한다.
class KioskRepository {
  const KioskRepository();

  Future<List<Kiosk>> load() async {
    final text = await rootBundle.loadString('assets/data/kiosks.json');
    return [
      for (final item in jsonDecode(text) as List)
        Kiosk.fromJson(item as Map<String, dynamic>),
    ];
  }
}
