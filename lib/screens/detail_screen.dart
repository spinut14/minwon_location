import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../models/kiosk.dart';
import '../services/directions.dart';
import '../services/geocoder.dart';
import '../services/operating_status.dart';
import '../theme/app_theme.dart';

/// 발급기 상세: 설치 위치, 운영 시간, 발급 가능 서류, 길찾기
class DetailScreen extends StatelessWidget {
  const DetailScreen({
    super.key,
    required this.kiosk,
    required this.geocoder,
    this.directions = const DirectionsService(),
    this.now = DateTime.now,
  });

  final Kiosk kiosk;
  final Geocoder geocoder;
  final DirectionsService directions;
  final DateTime Function() now;

  void _showMessage(BuildContext context, String text) =>
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _copyAddress(BuildContext context) async {
    await Clipboard.setData(ClipboardData(text: kiosk.address));
    if (context.mounted) _showMessage(context, '주소를 복사했습니다.');
  }

  Future<void> _startDirections(BuildContext context) async {
    final apps = await directions.installedApps();
    if (!context.mounted) return;
    if (apps.isEmpty) {
      _showMessage(context, '카카오맵이나 네이버 지도를 설치하면 길찾기를 쓸 수 있습니다.');
      return;
    }
    final app = apps.length == 1
        ? apps.single
        : await showModalBottomSheet<MapApp>(
            context: context,
            builder: (context) => SafeArea(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final app in apps)
                    ListTile(
                      title: Text(app.label),
                      onTap: () => Navigator.pop(context, app),
                    ),
                ],
              ),
            ),
          );
    if (app == null) return;
    var opened = false;
    try {
      final position = await geocoder.locate(kiosk);
      if (position == null) {
        if (context.mounted) _showMessage(context, '이 주소의 좌표를 찾지 못했습니다.');
        return;
      }
      opened = await directions.open(app, kiosk.name, position);
    } on GeocodeException catch (e) {
      if (context.mounted) _showMessage(context, e.message);
      return;
    } on PlatformException catch (e) {
      debugPrint('길찾기 실패: $e');
    }
    if (!opened && context.mounted) {
      _showMessage(context, '${app.label}을(를) 열지 못했습니다.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = theme.textTheme;
    final scheme = theme.colorScheme;
    final colors = theme.extension<StatusColors>()!;
    final status = operatingStatusAt(kiosk, now());

    final byCategory = <String, List<String>>{};
    for (final d in kiosk.documents) {
      byCategory.putIfAbsent(d.category, () => []).add(d.name);
    }

    return Scaffold(
      appBar: AppBar(title: Text(kiosk.name)),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.all(16),
        child: FilledButton.icon(
          onPressed: () => _startDirections(context),
          icon: const Icon(Icons.directions),
          label: const Text('길찾기'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            status.label,
            style: text.titleMedium?.copyWith(
              color: status == OperatingStatus.open
                  ? colors.open
                  : colors.closed,
            ),
          ),
          if (kiosk.locationDetail.isNotEmpty) ...[
            const SizedBox(height: 12),
            Card.filled(
              color: scheme.primaryContainer,
              margin: EdgeInsets.zero,
              child: ListTile(
                leading: Icon(Icons.place, color: scheme.onPrimaryContainer),
                title: Text(
                  kiosk.locationDetail,
                  style: text.titleMedium?.copyWith(
                    color: scheme.onPrimaryContainer,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: Text(kiosk.address, style: text.bodyLarge)),
              IconButton(
                tooltip: '주소 복사',
                onPressed: () => _copyAddress(context),
                icon: const Icon(Icons.copy),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Text('운영 시간', style: text.titleMedium),
          const SizedBox(height: 4),
          Text('평일  ${kiosk.weekday ?? '정보 없음'}'),
          if (kiosk.sundayClosed) ...[
            Text('토요일  ${kiosk.weekend ?? '정보 없음'}'),
            const Text('일요일  휴무'),
          ] else
            Text(
              '주말·공휴일  '
              '${kiosk.weekendClosed ? '휴무' : kiosk.weekend ?? '정보 없음'}',
            ),
          if (kiosk.note.isNotEmpty) Text('참고: ${kiosk.note}'),
          const SizedBox(height: 16),
          Text('발급 가능 서류', style: text.titleMedium),
          if (byCategory.isEmpty)
            const Text('정보 없음')
          else
            for (final MapEntry(key: category, value: names)
                in byCategory.entries)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('$category (${names.length})'),
                children: [
                  for (final name in names)
                    ListTile(dense: true, title: Text(name)),
                ],
              ),
          const SizedBox(height: 16),
          Text('자료: 행정안전부 무인민원발급기 정보', style: text.bodySmall),
        ],
      ),
    );
  }
}
