import 'package:material_ui/material_ui.dart';

import '../models/kiosk.dart';
import '../services/distance.dart';
import '../services/operating_status.dart';
import '../theme/app_theme.dart';

/// 목록의 발급기 한 줄: 장소명, 운영 여부, 거리
class KioskTile extends StatelessWidget {
  const KioskTile({
    super.key,
    required this.kiosk,
    required this.meters,
    required this.status,
    required this.onTap,
  });

  final Kiosk kiosk;

  /// 아직 좌표를 모르면 null
  final double? meters;
  final OperatingStatus status;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<StatusColors>()!;
    return ListTile(
      onTap: onTap,
      title: Text(kiosk.name),
      subtitle: Text(
        status.label,
        style: TextStyle(
          color: status == OperatingStatus.open ? colors.open : colors.closed,
        ),
      ),
      trailing: switch (meters) {
        final m? => Text(formatDistance(m), style: theme.textTheme.titleSmall),
        null => null,
      },
    );
  }
}
