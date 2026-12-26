import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/kiosk.dart';
import '../services/distance.dart';
import '../services/kiosk_repository.dart';
import '../services/location_service.dart';
import '../services/map_config.dart';
import '../services/operating_status.dart';
import '../widgets/kiosk_map.dart';
import '../widgets/kiosk_tile.dart';
import 'detail_screen.dart';
import 'search_screen.dart';

/// 메인 화면: 지도와 가까운 순 목록
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.repository = const KioskRepository(),
    this.locationService = const LocationService(),
    this.now = DateTime.now,
  });

  final KioskRepository repository;
  final LocationService locationService;
  final DateTime Function() now;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _sheetSize = 0.4;

  /// 거리순으로 정렬된 전체 목록. null이면 불러오는 중.
  List<({Kiosk kiosk, double meters})>? _sorted;
  String? _loadError;

  Coordinate? _myPosition;
  LocationFailure? _locationFailure;
  bool _locating = false;
  bool _openOnly = false;
  MapTarget _target = MapTarget(seoulCityHall);
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _load();
    _locate();
    // 화면을 켜 둔 동안에도 운영 여부가 바뀌도록 1분마다 다시 계산한다.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  List<({Kiosk kiosk, double meters})> _sort(Iterable<Kiosk> kiosks) {
    final origin = _myPosition ?? seoulCityHall;
    return sortByDistance(kiosks, origin.latitude, origin.longitude);
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final kiosks = await widget.repository.load();
      if (mounted) setState(() => _sorted = _sort(kiosks));
    } catch (e) {
      debugPrint('데이터 읽기 실패: $e');
      if (mounted) setState(() => _loadError = '발급기 정보를 불러오지 못했습니다.');
    }
  }

  Future<void> _locate() async {
    if (_locating) return;
    setState(() => _locating = true);
    final result = await widget.locationService.locate();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _locationFailure = result.failure;
      _myPosition = result.position;
      _target = MapTarget(result.position ?? seoulCityHall);
      final sorted = _sorted;
      if (sorted != null) _sorted = _sort(sorted.map((e) => e.kiosk));
    });
  }

  void _moveTo(Kiosk kiosk) => setState(
    () => _target = MapTarget((
      latitude: kiosk.latitude,
      longitude: kiosk.longitude,
    ), zoom: 17),
  );

  Future<void> _openSearch() async {
    final selected = await Navigator.of(context).push(
      MaterialPageRoute<Kiosk>(
        builder: (_) => SearchScreen(
          kiosks: [for (final e in _sorted ?? const []) e.kiosk],
        ),
      ),
    );
    if (selected != null && mounted) _moveTo(selected);
  }

  /// 상세 화면을 열고, 돌아왔을 때 보이도록 지도를 그 위치로 옮겨 둔다.
  void _openDetail(Kiosk kiosk) {
    _moveTo(kiosk);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DetailScreen(kiosk: kiosk, now: widget.now),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.now();
    final visible = [
      for (final e in _sorted ?? const <({Kiosk kiosk, double meters})>[])
        if (operatingStatusAt(e.kiosk, now) case final status
            when !_openOnly || status == OperatingStatus.open)
          (kiosk: e.kiosk, meters: e.meters, status: status),
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('무인민원발급기 찾기'),
        actions: [
          IconButton(
            tooltip: '검색',
            onPressed: _openSearch,
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final sheetHeight = constraints.maxHeight * _sheetSize;
          return Stack(
            children: [
              Positioned.fill(
                child: ValueListenableBuilder(
                  valueListenable: MapConfig.error,
                  builder: (context, error, _) => error != null
                      ? Align(
                          alignment: const Alignment(0, -0.5),
                          child: Text(error),
                        )
                      : KioskMap(
                          kiosks: [for (final e in visible) e.kiosk],
                          target: _target,
                          myPosition: _myPosition,
                          bottomPadding: sheetHeight,
                          onKioskTap: _openDetail,
                        ),
                ),
              ),
              if (_locationFailure case final failure?)
                Positioned(
                  top: 8,
                  left: 16,
                  right: 16,
                  child: Card(
                    child: ListTile(
                      title: Text(failure.message),
                      trailing: TextButton(
                        onPressed: _openSearch,
                        child: const Text('지역 검색'),
                      ),
                    ),
                  ),
                ),
              Positioned(
                right: 16,
                bottom: sheetHeight + 16,
                child: FloatingActionButton.small(
                  tooltip: '내 위치로 돌아가기',
                  onPressed: _locating ? null : _locate,
                  child: const Icon(Icons.my_location),
                ),
              ),
              DraggableScrollableSheet(
                initialChildSize: _sheetSize,
                minChildSize: 0.15,
                maxChildSize: 0.9,
                snap: true,
                snapSizes: const [_sheetSize],
                builder: (context, scrollController) => Material(
                  elevation: 4,
                  color: Theme.of(context).colorScheme.surfaceContainerLow,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(20),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: CustomScrollView(
                    controller: scrollController,
                    slivers: [
                      SliverToBoxAdapter(
                        child: SwitchListTile(
                          title: const Text('지금 운영 중인 곳만 보기'),
                          value: _openOnly,
                          onChanged: (v) => setState(() => _openOnly = v),
                        ),
                      ),
                      if (visible.isEmpty)
                        SliverToBoxAdapter(child: _emptyMessage())
                      else
                        SliverList.builder(
                          itemCount: visible.length,
                          itemBuilder: (context, i) {
                            final (:kiosk, :meters, :status) = visible[i];
                            return KioskTile(
                              kiosk: kiosk,
                              meters: meters,
                              status: status,
                              onTap: () => _openDetail(kiosk),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _emptyMessage() {
    final Widget child;
    if (_loadError case final error?) {
      child = Column(
        children: [
          Text(error),
          TextButton(onPressed: _load, child: const Text('다시 시도')),
        ],
      );
    } else if (_sorted == null) {
      child = const CircularProgressIndicator();
    } else {
      child = Text(
        _openOnly && _sorted!.isNotEmpty
            ? '지금 운영 중인 발급기가 없습니다.'
            : '표시할 발급기 정보가 없습니다.',
      );
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Center(child: child),
    );
  }
}
