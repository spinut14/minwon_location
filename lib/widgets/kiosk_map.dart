import 'package:flutter/foundation.dart';
import 'package:flutter_naver_map/flutter_naver_map.dart';
import 'package:material_ui/material_ui.dart';

import '../models/kiosk.dart';

/// 지도를 옮길 위치. 같은 좌표라도 새로 만들면 다시 이동한다.
class MapTarget {
  MapTarget(this.position, {this.zoom = 15});

  final Coordinate position;
  final double zoom;
}

/// 발급기를 핀으로 보여 주는 네이버 지도. 가까운 핀은 하나로 묶는다.
class KioskMap extends StatefulWidget {
  const KioskMap({
    super.key,
    required this.kiosks,
    required this.target,
    required this.myPosition,
    required this.bottomPadding,
    required this.onKioskTap,
  });

  final List<({Kiosk kiosk, Coordinate position})> kiosks;
  final MapTarget target;
  final Coordinate? myPosition;

  /// 하단 시트에 가려지는 높이
  final double bottomPadding;
  final ValueChanged<Kiosk> onKioskTap;

  @override
  State<KioskMap> createState() => _KioskMapState();
}

class _KioskMapState extends State<KioskMap> {
  NaverMapController? _controller;

  /// 핀 갱신이 겹쳐 섞이지 않도록 차례로 실행한다.
  Future<void> _markerUpdate = Future.value();

  static NLatLng _latLng(Coordinate c) => NLatLng(c.latitude, c.longitude);

  @override
  void didUpdateWidget(KioskMap old) {
    super.didUpdateWidget(old);
    if (!listEquals(
      [for (final k in old.kiosks) k.kiosk.id],
      [for (final k in widget.kiosks) k.kiosk.id],
    )) {
      _showKiosks();
    }
    if (old.target != widget.target) _moveCamera();
    if (old.myPosition != widget.myPosition) _showMyPosition();
  }

  void _onMapReady(NaverMapController controller) {
    _controller = controller;
    _showKiosks();
    _showMyPosition();
    _moveCamera();
  }

  void _showKiosks() {
    final controller = _controller;
    if (controller == null) return;
    final markers = {
      for (final (kiosk: k, :position) in widget.kiosks)
        NClusterableMarker(
          id: k.id,
          position: _latLng(position),
          caption: NOverlayCaption(text: k.name),
        )..setOnTapListener((_) => widget.onKioskTap(k)),
    };
    _markerUpdate = _markerUpdate
        .then((_) async {
          if (!mounted) return;
          await controller.clearOverlays(type: NOverlayType.clusterableMarker);
          if (markers.isNotEmpty) await controller.addOverlayAll(markers);
        })
        .catchError((Object e) => debugPrint('핀 표시 실패: $e'));
  }

  void _showMyPosition() {
    final position = widget.myPosition;
    final overlay = _controller?.getLocationOverlay();
    if (position != null) overlay?.setPosition(_latLng(position));
    overlay?.setIsVisible(position != null);
  }

  void _moveCamera() => _controller?.updateCamera(
    NCameraUpdate.scrollAndZoomTo(
      target: _latLng(widget.target.position),
      zoom: widget.target.zoom,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return NaverMap(
      options: NaverMapViewOptions(
        initialCameraPosition: NCameraPosition(
          target: _latLng(widget.target.position),
          zoom: widget.target.zoom,
        ),
        // 야간 모드는 내비게이션 지도에서만 지원된다.
        mapType: isDark ? NMapType.navi : NMapType.basic,
        nightModeEnable: isDark,
        contentPadding: EdgeInsets.only(bottom: widget.bottomPadding),
      ),
      onMapReady: _onMapReady,
    );
  }
}
