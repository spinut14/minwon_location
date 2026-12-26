import '../models/kiosk.dart';

/// 띄어쓰기로 나눈 모든 낱말이 장소명이나 주소에 들어 있는 발급기를 찾는다.
///
/// 장소명에 모두 들어 있는 결과를 앞에 둔다. 검색어가 비면 빈 목록.
List<Kiosk> searchKiosks(Iterable<Kiosk> kiosks, String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  if (words.isEmpty) return const [];

  final byName = <Kiosk>[];
  final byAddress = <Kiosk>[];
  for (final k in kiosks) {
    final name = k.name.toLowerCase();
    if (words.every(name.contains)) {
      byName.add(k);
    } else if (words.every('$name ${k.address.toLowerCase()}'.contains)) {
      byAddress.add(k);
    }
  }
  return [...byName, ...byAddress];
}
