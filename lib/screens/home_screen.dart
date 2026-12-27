import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../models/kiosk.dart';
import '../services/distance.dart';
import '../services/geocoder.dart';
import '../services/kiosk_repository.dart';
import '../services/location_service.dart';
import '../services/map_config.dart';
import '../services/operating_status.dart';
import '../widgets/kiosk_map.dart';
import '../widgets/kiosk_tile.dart';
import 'detail_screen.dart';
import 'search_screen.dart';

typedef _Entry = ({Kiosk kiosk, OperatingStatus status, double? meters});

/// 메인 화면: 지도와 가까운 순 목록
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    this.repository = const KioskRepository(),
    this.locationService = const LocationService(),
    this.geocoder,
    this.now = DateTime.now,
  });

  final KioskRepository repository;
  final LocationService locationService;

  /// null이면 국토교통부 지오코더를 쓴다.
  final Geocoder? geocoder;
  final DateTime Function() now;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const _sheetSize = 0.4;

  /// 한 번에 좌표를 조회하는 발급기 수. 하루 호출 한도를 아끼려고 나눠 조회한다.
  static const _pageSize = 30;
  static const _concurrency = 5;

  late final Geocoder _geocoder = widget.geocoder ?? Geocoder();

  /// 전체 발급기. null이면 불러오는 중.
  List<Kiosk>? _kiosks;
  String? _loadError;

  /// 조회가 끝난 좌표. 주소를 찾지 못한 발급기는 null로 둔다.
  final _positions = <String, Coordinate?>{};
  bool _geocoding = false;
  String? _geocodeError;

  Coordinate? _myPosition;
  LocationFailure? _locationFailure;
  bool _locating = true;

  /// 목록과 거리의 기준 위치
  Coordinate _origin = seoulCityHall;
  String _originName = '서울시청';
  int _limit = _pageSize;
  bool _openOnly = false;
  MapTarget _target = MapTarget(seoulCityHall);
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _load();
    _locate();
    // 화면을 켜 둔 동안에도 운영 여부가 바뀌도록 1분마다 다시 계산한다.
    _clock = Timer.periodic(const Duration(minutes: 1), (_) {
      setState(() {});
      if (_openOnly && _geocodeError == null) _geocodeNearby();
    });
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loadError = null);
    try {
      final kiosks = await widget.repository.load();
      if (!mounted) return;
      setState(() => _kiosks = kiosks);
      _geocodeNearby();
    } catch (e) {
      debugPrint('데이터 읽기 실패: $e');
      if (mounted) setState(() => _loadError = '발급기 정보를 불러오지 못했습니다.');
    }
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final result = await widget.locationService.locate();
    if (!mounted) return;
    _locating = false;
    _locationFailure = result.failure;
    _myPosition = result.position;
    _moveOrigin(
      result.position ?? seoulCityHall,
      result.position == null ? '서울시청' : '내 위치',
    );
  }

  void _moveOrigin(Coordinate origin, String name, {double zoom = 15}) {
    setState(() {
      _origin = origin;
      _originName = name;
      _limit = _pageSize;
      _target = MapTarget(origin, zoom: zoom);
    });
    _geocodeNearby();
  }

  /// 필터에 맞는 발급기를 대략적인 위치로 추려 [_limit]개까지 고른다.
  List<({Kiosk kiosk, OperatingStatus status})> _nearby() {
    final now = widget.now();
    final all = [
      for (final k in _kiosks ?? const <Kiosk>[])
        if (operatingStatusAt(k, now) case final status
            when !_openOnly || status == OperatingStatus.open)
          (
            kiosk: k,
            status: status,
            meters: distanceMeters(_origin, _positions[k.id] ?? k.area),
          ),
    ]..sort((a, b) => a.meters.compareTo(b.meters));
    return [
      for (final e in all.take(_limit)) (kiosk: e.kiosk, status: e.status),
    ];
  }

  /// 좌표를 아는 곳을 가까운 순으로, 모르는 곳을 그 뒤에 둔다.
  List<_Entry> _visible() {
    final entries = <_Entry>[
      for (final (:kiosk, :status) in _nearby())
        (
          kiosk: kiosk,
          status: status,
          meters: switch (_positions[kiosk.id]) {
            final p? => distanceMeters(_origin, p),
            null => null,
          },
        ),
    ];
    return [
      ...entries.where((e) => e.meters != null).toList()
        ..sort((a, b) => a.meters!.compareTo(b.meters!)),
      ...entries.where((e) => e.meters == null),
    ];
  }

  /// 목록에 보이는 발급기 가운데 좌표를 모르는 것만 조회한다.
  Future<void> _geocodeNearby() async {
    // 위치를 확인하는 동안에는 기준이 바뀔 수 있어 기다린다.
    if (_geocoding || _locating || _kiosks == null) return;
    List<Kiosk> pending() => [
      for (final e in _nearby())
        if (!_positions.containsKey(e.kiosk.id)) e.kiosk,
    ];

    var queue = pending();
    if (queue.isEmpty) return;
    setState(() {
      _geocoding = true;
      _geocodeError = null;
    });
    String? error;
    final attempted = <String>{};
    // 조회하는 동안 기준 위치나 필터가 바뀌면 바뀐 목록으로 이어서 조회한다.
    // 좌표가 채워지며 순서가 바뀌어 끝없이 이어지지 않도록 한 묶음으로 제한한다.
    var origin = _origin;
    var limit = _limit;
    var openOnly = _openOnly;
    while (queue.isNotEmpty && error == null && mounted) {
      final batch = queue.take(_concurrency).toList();
      queue = queue.skip(_concurrency).toList();
      attempted.addAll(batch.map((k) => k.id));
      final found = <String, Coordinate?>{};
      await Future.wait([
        for (final k in batch)
          _geocoder
              .locate(k)
              .then<void>((p) => found[k.id] = p)
              .onError<GeocodeException>((e, _) => error = e.message),
      ]);
      if (!mounted) return;
      setState(() => _positions.addAll(found));
      if (origin != _origin || limit != _limit || openOnly != _openOnly) {
        origin = _origin;
        limit = _limit;
        openOnly = _openOnly;
        queue = pending().where((k) => !attempted.contains(k.id)).toList();
      }
    }
    if (!mounted) return;
    setState(() {
      _geocoding = false;
      _geocodeError = error;
    });
  }

  /// 고른 발급기를 새 기준 위치로 삼는다.
  Future<void> _openSearch() async {
    final selected = await Navigator.of(context).push(
      MaterialPageRoute<Kiosk>(
        builder: (_) => SearchScreen(kiosks: _kiosks ?? const []),
      ),
    );
    if (selected == null || !mounted) return;
    try {
      final position = await _geocoder.locate(selected);
      if (!mounted) return;
      if (position == null) {
        _showMessage('이 주소의 좌표를 찾지 못했습니다.');
        return;
      }
      _positions[selected.id] = position;
      _moveOrigin(position, selected.name, zoom: 17);
    } on GeocodeException catch (e) {
      if (mounted) _showMessage(e.message);
    }
  }

  void _showMessage(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  /// 상세 화면을 열고, 돌아왔을 때 보이도록 지도를 그 위치로 옮겨 둔다.
  void _openDetail(Kiosk kiosk) {
    if (_positions[kiosk.id] case final position?) {
      setState(() => _target = MapTarget(position, zoom: 17));
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) =>
            DetailScreen(kiosk: kiosk, geocoder: _geocoder, now: widget.now),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible();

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
                          kiosks: [
                            for (final e in visible)
                              if (_positions[e.kiosk.id] case final position?)
                                (kiosk: e.kiosk, position: position),
                          ],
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
                      SliverToBoxAdapter(child: _sheetHeader()),
                      if (visible.isEmpty)
                        SliverToBoxAdapter(child: _emptyMessage())
                      else ...[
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
                        if (visible.length == _limit)
                          SliverToBoxAdapter(
                            child: TextButton(
                              onPressed: _geocoding
                                  ? null
                                  : () {
                                      setState(() => _limit += _pageSize);
                                      _geocodeNearby();
                                    },
                              child: const Text('더 보기'),
                            ),
                          ),
                      ],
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

  Widget _sheetHeader() => Column(
    children: [
      SwitchListTile(
        title: const Text('지금 운영 중인 곳만 보기'),
        subtitle: Text('$_originName 주변'),
        value: _openOnly,
        onChanged: (v) {
          setState(() {
            _openOnly = v;
            _limit = _pageSize;
          });
          _geocodeNearby();
        },
      ),
      if (_geocoding) const LinearProgressIndicator(),
      if (_geocodeError case final error?)
        ListTile(
          title: Text(error),
          trailing: TextButton(
            onPressed: _geocodeNearby,
            child: const Text('다시 시도'),
          ),
        ),
    ],
  );

  Widget _emptyMessage() {
    final Widget child;
    if (_loadError case final error?) {
      child = Column(
        children: [
          Text(error),
          TextButton(onPressed: _load, child: const Text('다시 시도')),
        ],
      );
    } else if (_kiosks == null) {
      child = const CircularProgressIndicator();
    } else {
      child = Text(
        _openOnly && _kiosks!.isNotEmpty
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
