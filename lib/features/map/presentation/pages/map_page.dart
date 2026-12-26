import 'dart:async';
import 'dart:io';
import 'dart:math' show min;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/utils/country_capitals.dart';
import '../../../../core/utils/country_flag.dart';
import '../../../../core/utils/country_normalizer.dart';
import '../../../../core/widgets/rating_stamps.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../../../marker/presentation/pages/marker_detail_page.dart';
import '../../domain/map_marker_style.dart';
import '../providers/map_marker_style_provider.dart';
import '../providers/map_provider.dart';
import '../widgets/overlay/map_projection.dart';
import '../widgets/overlay/marker_overlay_layer.dart';
import '../widgets/marker_info_panel.dart';
import '../../../../core/widgets/loading/app_loading.dart';
import '../widgets/map_loading_card.dart';
import '../widgets/map_marker_icons.dart';
import '../widgets/marker_tap_ring.dart';

// ── 地圖總覽頁 ────────────────────────────────────────────────────────────────
//
// 功能摘要：
//   1. 全螢幕 Google Map，初始鏡頭對準台灣中心
//   2. 原生 ClusterManager（google_maps_flutter 2.6+）聚合所有地標
//      · 個別標記 → 縮圖圓形 icon（有照片）或藍色預設 icon
//      · 聚合標記 → 平台原生樣式（藍圈 + 數字）
//   3. 點擊聚合圓圈 → 縮放到群組 LatLngBounds
//   4. 點擊個別標記 → 底部卡片（縮圖 + 標題 + 評分），點卡片進詳情頁
//   5. 右上角篩選按鈕 → BottomSheet（國家多選 + 最低評分）

class MapPage extends ConsumerStatefulWidget {
  const MapPage({super.key});

  @override
  ConsumerState<MapPage> createState() => _MapPageState();
}

class _MapPageState extends ConsumerState<MapPage> {
  static final _capitalCountries = kCountryCapitals.keys.toList();

  // ── 地圖控制器 ─────────────────────────────────────────────────────────────
  GoogleMapController? _mapController;

  // ── 原生聚合管理器（google_maps_flutter 2.6+）──────────────────────────────
  static const _clusterManagerId = ClusterManagerId('travel_markers');
  late ClusterManager _clusterManager;

  /// Google Map 目前顯示的 Marker 集合（以 entity.id 為 key，O(1) 更新）
  Map<String, Marker> _markerMap = {};

  // 初次載入的圖示建立進度（地圖頂部「n / 總數」卡片）
  bool _iconLoading = false;
  int _iconsDone = 0;
  int _iconsTotal = 0;

  // ── 資料快取 ───────────────────────────────────────────────────────────────
  List<MarkerEntity> _allMarkers = [];

  // 已繪製的標記圖示（一般 / 選取中兩種樣式）
  final _icons = MapMarkerIconCache();

  // 防止多次 _refreshMarkers 並發時舊的結果覆蓋新的
  int _refreshToken = 0;

  // 防止連續快速點擊時，較早那次點擊的準備工作晚到而覆蓋較新的選取
  int _selectToken = 0;

  // ── 點擊光環 ───────────────────────────────────────────────────────────────
  // 狀態機決定每次點擊要送給原生端的「一次」變更；光環只在覆蓋層播放，
  // 動畫期間不 setState、不改標記集合。
  final _tapMachine = MarkerTapMachine();
  final _ringRequest = ValueNotifier<MarkerRingRequest?>(null);
  int _ringToken = 0;

  // 點擊後鏡頭正移到這個標記上，等 onCameraIdle 再播光環
  String? _ringPendingId;

  // 取得地圖的實際大小（判斷標記是否已在畫面中央）
  final _mapKey = GlobalKey();

  // ── 疊加標記（pin／scroll 樣式）────────────────────────────────────────────
  // standard 走原生 Marker；其餘樣式改由 MarkerOverlayLayer 疊在地圖上繪製
  MapMarkerStyle _style = MapMarkerStyle.standard;
  bool _styleReady = false;

  /// 疊加圖層要畫的標記（已套用篩選）
  List<MarkerEntity> _overlayMarkers = const [];

  /// 疊加圖層中選取的標記
  String? _overlaySelectedId;

  /// 改變時重播開場動畫（切換樣式）
  int _introToken = 0;

  /// 目前鏡頭（同步算出疊加標記位置用）
  CameraPosition _camera = _initCamera;
  Size? _mapSize;
  final _viewport = ValueNotifier<MapViewport?>(null);

  // ── 選取標記（底部資訊卡）──────────────────────────────────────────────────
  MarkerEntity? _selectedMarker;
  MarkerEntity? _lastSelectedMarker; // 保留以讓滑出動畫可顯示內容

  // ── 篩選狀態 ───────────────────────────────────────────────────────────────
  Set<String> _filterCountries = {};
  int? _filterMinRating;

  // ── 位置權限 ───────────────────────────────────────────────────────────────
  bool _locationEnabled = false;

  // ── 預設鏡頭位置：台灣中心 ────────────────────────────────────────────────
  static const _initCamera = CameraPosition(
    target: LatLng(23.5, 121.0),
    zoom: 7,
  );

  // ── 生命週期 ───────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _clusterManager = ClusterManager(
      clusterManagerId: _clusterManagerId,
      onClusterTap: _onClusterTap,
    );
    _checkLocation();
  }

  @override
  void dispose() {
    // 覆蓋層的 AnimationController 由它自己的 dispose 取消；這裡清掉通知來源
    _ringRequest.dispose();
    _viewport.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  // ── 位置權限檢查 ──────────────────────────────────────────────────────────

  Future<void> _checkLocation() async {
    final status = await Permission.location.status;
    if (mounted) {
      setState(() => _locationEnabled = status.isGranted);
    }
    if (!status.isGranted) {
      final result = await Permission.location.request();
      if (mounted) {
        setState(() => _locationEnabled = result.isGranted);
        if (result.isPermanentlyDenied) {
          _showLocationDeniedDialog();
        }
      }
    }
  }

  void _showLocationDeniedDialog() {
    final l10n = AppLocalizations.of(context);
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(l10n.locationPermission),
        content: Text(l10n.locationPermissionContent),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              openAppSettings();
            },
            child: Text(l10n.goToSettings),
          ),
        ],
      ),
    );
  }

  // ── 地圖事件 ──────────────────────────────────────────────────────────────

  void _onMapCreated(GoogleMapController controller) {
    _mapController = controller;
    if (_allMarkers.isNotEmpty) _refreshMarkers();
  }

  // ── 聚合點擊：縮放到群組範圍 ──────────────────────────────────────────────

  void _onClusterTap(Cluster cluster) {
    final bounds = cluster.bounds;
    if (bounds.southwest.latitude == bounds.northeast.latitude &&
        bounds.southwest.longitude == bounds.northeast.longitude) {
      _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(cluster.position, 16),
      );
      return;
    }
    _mapController?.animateCamera(
      CameraUpdate.newLatLngBounds(bounds, 64),
    );
  }

  // ── 標記刷新 ──────────────────────────────────────────────────────────────

  /// 套用篩選條件，非同步建立所有 Marker（含縮圖）並更新地圖
  Future<void> _refreshMarkers() async {
    final token = ++_refreshToken;
    // 樣式設定尚未讀到：先不畫，避免先出現原生標記又換成疊加標記
    if (!_styleReady) return;

    final filtered = _allMarkers.where((m) {
      // 選中的國家為英文鍵；標記的 country 正規化後比對，不同寫法都算同一國
      if (_filterCountries.isNotEmpty &&
          !CountryNormalizer.matchesAny(m.country, _filterCountries)) {
        return false;
      }
      if (_filterMinRating != null && m.rating < _filterMinRating!) {
        return false;
      }
      return true;
    }).toList();

    // 疊加樣式：不需要建立原生圖示，直接交給圖層
    if (_style.usesOverlay) {
      if (mounted) {
        setState(() {
          _overlayMarkers = filtered;
          _markerMap = {};
          _iconLoading = false;
        });
      }
      return;
    }

    // 初次載入（地圖上還沒有標記）：每批建好就先放上地圖，並更新「n / 總數」；
    // 之後的重新整理（篩選、資料變動）維持整批替換，不逐批閃動
    final initial = _markerMap.isEmpty && filtered.isNotEmpty;
    if (mounted) {
      setState(() {
        _iconLoading = initial;
        _iconsDone = 0;
        _iconsTotal = initial ? filtered.length : 0;
      });
    }

    // 分批建立，每批 20 個，避免大量並發 Canvas 操作
    const batchSize = 20;
    final markers = <Marker>[];
    for (var i = 0; i < filtered.length; i += batchSize) {
      if (token != _refreshToken) return;
      final batch =
          filtered.sublist(i, min(i + batchSize, filtered.length));
      markers.addAll(await Future.wait(batch.map(_buildSingleMarker)));
      if (initial && mounted && token == _refreshToken) {
        setState(() {
          _iconsDone = markers.length;
          _markerMap = {for (final m in markers) m.markerId.value: m};
        });
      }
    }

    if (mounted && token == _refreshToken) {
      setState(() {
        _markerMap = { for (final m in markers) m.markerId.value: m };
        _iconLoading = false;
      });
    }
  }

  /// 建立單一 Marker（含自訂標籤圖示），並關聯至原生 ClusterManager。
  /// 一般 / 選取樣式由 [_tapMachine] 決定；anchor 固定。
  Future<Marker> _buildSingleMarker(MarkerEntity entity) async {
    final selected = _tapMachine.isSelected(entity.id);
    final icon = await _icons.iconFor(entity, selected: selected);
    return Marker(
      markerId: MarkerId(entity.id),
      position: LatLng(entity.latitude, entity.longitude),
      icon: icon,
      // 選取中的標記在最上層（重新整理標記後也維持）
      zIndexInt: markerZIndex(selected: selected),
      anchor: kMapMarkerAnchor,
      clusterManagerId: _clusterManagerId,
      // 自行處理點擊：鏡頭由 _onMarkerTap 移到標記上（置中），
      // 才能掌握移動結束的時機，在正確位置播放光環
      consumeTapEvents: true,
      onTap: () => _onMarkerTap(entity),
    );
  }

  // ── 選取標記與點擊光環 ────────────────────────────────────────────────────
  //
  // 點擊：原生更新一次（被點的換成選取圖示、上一個還原）＋ 覆蓋層播放光環
  // 光環播完自行消失，不需要再更新原生標記。
  // 動畫期間 MapPage 不 setState，標記集合不變。

  /// 依 id 找到目前資料中的標記
  MarkerEntity? _entityById(String id) {
    for (final m in _allMarkers) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// 同步取得已快取的圖示（呼叫前已確保快取）
  BitmapDescriptor _cachedIcon(String id, {required bool selected}) {
    final entity = _entityById(id);
    return (entity == null
            ? null
            : _icons.cached(entity, selected: selected)) ??
        BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue);
  }

  /// 套用狀態機的結果：最多一次 setState（＝一次原生更新），
  /// 並在同一個 frame 內更新覆蓋層
  void _applyTapResult(
    MarkerTapResult result, {
    MarkerRingRequest? ring,
    bool updateCard = false,
    MarkerEntity? card,
  }) {
    if (result.needsNativeUpdate || updateCard) {
      setState(() {
        _markerMap = applyMarkerSelection(_markerMap, result.patch,
            iconOf: _cachedIcon);
        if (updateCard) {
          _selectedMarker = card;
          if (card != null) _lastSelectedMarker = card;
        }
      });
    }
    if (ring != null) {
      _ringRequest.value = ring;
    } else if (result.stopRing) {
      _ringRequest.value = null;
    }
  }

  /// 取得標記尖端在畫面上的邏輯座標；失敗或座標為 (0, 0) 時回傳 null（略過光環）
  Future<Offset?> _anchorPointFor(MarkerEntity entity) async {
    final controller = _mapController;
    if (controller == null || !mounted) return null;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    try {
      final coordinate = await controller
          .getScreenCoordinate(LatLng(entity.latitude, entity.longitude));
      final point = screenCoordinateToLogical(
        coordinate,
        devicePixelRatio: ratio,
        isPhysicalPixels: Platform.isAndroid, // Android 回傳實體像素
      );
      return point;
    } catch (_) {
      return null;
    }
  }

  Future<void> _onMarkerTap(MarkerEntity entity) async {
    if (_tapMachine.selectedId == entity.id) return; // 已選取：資訊卡已顯示，不重播
    final token = ++_selectToken;

    // 換圖前先把會用到的圖示都準備好（之後同步套用，只送一次原生更新）：
    //   - 選取圖示第一次需要繪製
    //   - 上一個選取的標記會還原為一般圖示（建立標記時已快取）
    await _icons.entryFor(entity, selected: true);
    final previousId = _tapMachine.selectedId;
    final previous = previousId == null ? null : _entityById(previousId);
    if (previous != null) await _icons.entryFor(previous, selected: false);

    final anchor = await _anchorPointFor(entity);
    if (!mounted || token != _selectToken) return; // 期間又點了別的標記

    // 標記已在畫面正中央 → 直接播光環；否則先把鏡頭移到標記上，
    // 移動結束（onCameraIdle）後才在新位置播放，光環不會跟著鏡頭漂移
    final mapBox = _mapKey.currentContext?.findRenderObject() as RenderBox?;
    final centered = anchor != null &&
        mapBox != null &&
        mapBox.hasSize &&
        isAtMapCenter(anchor, mapBox.size);

    final result = _tapMachine.tap(entity.id, canAnimate: centered);
    _ringPendingId = centered ? null : entity.id;
    _applyTapResult(
      result,
      updateCard: true,
      card: entity,
      ring: result.startRing ? _ringRequestFor(entity, anchor!) : null,
    );
    if (!centered) {
      // 只平移、不改縮放：選中的標記移到畫面中央
      _mapController?.animateCamera(
        CameraUpdate.newLatLng(LatLng(entity.latitude, entity.longitude)),
      );
    }
  }

  MarkerRingRequest _ringRequestFor(MarkerEntity entity, Offset anchor) =>
      MarkerRingRequest(
        token: ++_ringToken,
        geometry: ringGeometryForAnchor(anchor),
        // 光環與選取中的標記同色（橙色）
        color: markerPinColor(entity, selected: true),
      );

  /// 使用者開始拖曳或縮放地圖：光環位置會失準，立即移除（不需更新原生標記）
  void _onCameraMoveStarted() {
    if (_ringRequest.value != null) _ringRequest.value = null;
  }

  /// 鏡頭停止：若剛點擊的標記正等著播光環（鏡頭移到它上面之後），在目前位置播放
  Future<void> _onCameraIdle() async {
    final id = _ringPendingId;
    if (id == null) return;
    _ringPendingId = null;
    final entity = _entityById(id);
    if (entity == null || _tapMachine.selectedId != id) return;
    final anchor = await _anchorPointFor(entity);
    // 取座標期間又點了別的標記或取消選取：不播
    if (!mounted || anchor == null || _tapMachine.selectedId != id) return;
    _ringRequest.value = _ringRequestFor(entity, anchor);
  }

  void _dismissMarkerCard() {
    if (_style.usesOverlay) {
      if (_selectedMarker == null && _overlaySelectedId == null) return;
      setState(() {
        _overlaySelectedId = null;
        _selectedMarker = null;
      });
      return;
    }
    _ringPendingId = null; // 鏡頭移動中取消選取：移動結束後不播光環
    if (_tapMachine.selectedId == null && _selectedMarker == null) return;
    ++_selectToken; // 取消尚在準備中的點擊
    _applyTapResult(_tapMachine.clear(), updateCard: true, card: null);
  }

  // ── 疊加標記：鏡頭、點擊、叢集、切換樣式 ──────────────────────────────────

  void _onCameraMove(CameraPosition position) {
    _camera = position;
    _updateViewport();
  }

  void _updateViewport() {
    final size = _mapSize;
    if (size == null || !_style.usesOverlay) return;
    _viewport.value = MapViewport(
      latitude: _camera.target.latitude,
      longitude: _camera.target.longitude,
      zoom: _camera.zoom,
      size: size,
    );
  }

  void _onOverlayMarkerTap(MarkerEntity entity) {
    if (_overlaySelectedId == entity.id) return; // 已選取：資訊卡已顯示
    setState(() {
      _overlaySelectedId = entity.id;
      _selectedMarker = entity;
      _lastSelectedMarker = entity;
    });
    // 只平移、不改縮放：選中的標記移到畫面中央
    _mapController?.animateCamera(
      CameraUpdate.newLatLng(LatLng(entity.latitude, entity.longitude)),
    );
  }

  /// 叢集徽章：放大到能分開這些標記
  void _onOverlayClusterTap(List<MarkerEntity> members) {
    if (members.isEmpty) return;
    var south = members.first.latitude, north = south;
    var west = members.first.longitude, east = west;
    for (final m in members) {
      south = min(south, m.latitude);
      north = m.latitude > north ? m.latitude : north;
      west = min(west, m.longitude);
      east = m.longitude > east ? m.longitude : east;
    }
    if (south == north && west == east) {
      _mapController?.animateCamera(CameraUpdate.newLatLngZoom(
          LatLng(south, west), (_camera.zoom + 3).clamp(2, 19)));
      return;
    }
    _mapController?.animateCamera(CameraUpdate.newLatLngBounds(
      LatLngBounds(
        southwest: LatLng(south, west),
        northeast: LatLng(north, east),
      ),
      80,
    ));
  }

  /// 樣式設定讀到或改變：清掉選取、換成對應的呈現方式並重播開場動畫
  void _applyStyle(MapMarkerStyle style) {
    final firstLoad = !_styleReady;
    if (!firstLoad && style == _style) return;
    if (!firstLoad) _dismissMarkerCard();
    _ringRequest.value = null;
    _tapMachine.clear();
    setState(() {
      _styleReady = true;
      _style = style;
      _introToken++;
      _overlaySelectedId = null;
      _selectedMarker = null;
      _markerMap = {};
      _overlayMarkers = const [];
    });
    _updateViewport();
    if (style.usesOverlay && _mapController != null) {
      // 切換到疊加樣式時鏡頭可能是旋轉／傾斜的：轉回正北、平視，投影才準
      _mapController!.moveCamera(CameraUpdate.newCameraPosition(
        CameraPosition(target: _camera.target, zoom: _camera.zoom),
      ));
    }
    if (_allMarkers.isNotEmpty) _refreshMarkers();
  }

  // ── 前往首都 ──────────────────────────────────────────────────────────────

  void _showGoToCapitalSheet() {
    final l10n = AppLocalizations.of(context);
    final isZh = !l10n.isEn;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) {
        return DraggableScrollableSheet(
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          expand: false,
          builder: (_, scrollController) => Column(
            children: [
              const _DragHandle(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Text(
                  l10n.selectCountryCapital,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: ListView.builder(
                  controller: scrollController,
                  itemCount: _capitalCountries.length,
                  itemBuilder: (_, i) {
                    final en = _capitalCountries[i];
                    final display = countryDisplayName(en, isZh: isZh);
                    final flag = countryFlag(en);
                    return ListTile(
                      leading: Text(flag,
                          style: const TextStyle(fontSize: 22)),
                      title: Text(display),
                      onTap: () {
                        Navigator.pop(context);
                        final target = kCountryCapitals[en]!;
                        _mapController?.animateCamera(
                          CameraUpdate.newCameraPosition(
                            CameraPosition(target: target, zoom: 6),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ── 篩選 BottomSheet ──────────────────────────────────────────────────────

  void _showFilterSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => _FilterSheet(
        allMarkers: _allMarkers,
        selectedCountries: _filterCountries,
        minRating: _filterMinRating,
        onApply: (countries, rating) {
          Navigator.pop(context);
          setState(() {
            _filterCountries = countries;
            _filterMinRating = rating;
          });
          _refreshMarkers();
        },
      ),
    );
  }

  // ── 建構 UI ────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<List<MarkerEntity>>>(
      mapMarkersProvider,
      (_, next) => next.whenData((markers) {
        _allMarkers = markers;
        _refreshMarkers();
      }),
    );

    ref.watch(mapMarkersProvider).whenData((markers) {
      if (_allMarkers.isEmpty && markers.isNotEmpty) {
        _allMarkers = markers;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _refreshMarkers();
        });
      }
    });

    // 地圖標記樣式：第一次讀到或設定頁切換時套用
    final styleValue = ref.watch(mapMarkerStyleProvider).valueOrNull;
    if (styleValue != null && (!_styleReady || styleValue != _style)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _applyStyle(styleValue);
      });
    }
    final overlay = _style.usesOverlay;
    final markersLoading = ref.watch(mapMarkersProvider).isLoading;
    final shownEmpty = overlay ? _overlayMarkers.isEmpty : _markerMap.isEmpty;

    final hasFilter =
        _filterCountries.isNotEmpty || _filterMinRating != null;

    final l10n = AppLocalizations.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.mapPageTitle),
        actions: [
          IconButton(
            tooltip: l10n.goToCapital,
            icon: const Icon(Icons.travel_explore_rounded),
            onPressed: _showGoToCapitalSheet,
          ),
          Stack(
            alignment: Alignment.center,
            children: [
              IconButton(
                tooltip: l10n.mapFilterTooltip,
                icon: const Icon(Icons.filter_list),
                onPressed: _showFilterSheet,
              ),
              if (hasFilter)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.error,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
      body: LayoutBuilder(builder: (context, constraints) {
        // 地圖大小改變（第一次版面、旋轉螢幕）→ 重新計算疊加標記的位置
        final size = constraints.biggest;
        if (size != _mapSize) {
          _mapSize = size;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _updateViewport();
          });
        }
        return Stack(
        children: [
          GoogleMap(
            key: _mapKey,
            initialCameraPosition: _initCamera,
            mapType: MapType.normal,
            myLocationEnabled: _locationEnabled,
            myLocationButtonEnabled: _locationEnabled,
            zoomControlsEnabled: false,
            clusterManagers: overlay ? const {} : {_clusterManager},
            markers: overlay ? const {} : _markerMap.values.toSet(),
            // 疊加樣式的位置換算假設地圖不旋轉、不傾斜
            rotateGesturesEnabled: !overlay,
            tiltGesturesEnabled: !overlay,
            onCameraMove: _onCameraMove,
            onMapCreated: _onMapCreated,
            onTap: (_) => _dismissMarkerCard(),
            // 拖曳 / 縮放開始：立即移除光環（含叢集點擊後的縮放展開）
            onCameraMoveStarted: _onCameraMoveStarted,
            // 點擊標記後鏡頭移到標記上，停止時播放光環
            onCameraIdle: _onCameraIdle,
          ),

          // 標記跳動覆蓋層：與 GoogleMap 同一個座標系（同一個 Stack、左上角對齊）；
          // 只有它自己隨動畫重建，MapPage 不重建
          if (!overlay)
            MarkerTapRingOverlay(
              request: _ringRequest,
            ),

          // 圖釘／卷軸疊加圖層（空白處不攔截手勢，拖曳縮放仍由地圖處理）
          if (overlay)
            Positioned.fill(
              child: MarkerOverlayLayer(
                style: _style,
                markers: _overlayMarkers,
                viewport: _viewport,
                selectedId: _overlaySelectedId,
                loading: markersLoading || !_styleReady,
                introToken: _introToken,
                onMarkerTap: _onOverlayMarkerTap,
                onClusterTap: _onOverlayClusterTap,
              ),
            ),

          // 初次載入：頂部浮出「正在載入標記… n / 總數」卡片，載入完成後收起
          Positioned(
            top: 12,
            left: 16,
            right: 16,
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 260),
              transitionBuilder: (child, anim) => FadeTransition(
                opacity: anim,
                child: SlideTransition(
                  position: Tween(
                    begin: const Offset(0, -0.4),
                    end: Offset.zero,
                  ).animate(anim),
                  child: child,
                ),
              ),
              child: (markersLoading && shownEmpty) || _iconLoading
                  ? MapLoadingCard(loaded: _iconsDone, total: _iconsTotal)
                  : const SizedBox.shrink(),
            ),
          ),

          // 重新整理（已有標記）→ 頂部細進度線
          if (markersLoading && !shownEmpty)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: TopLoadingLine(trackColor: Colors.transparent),
            ),

          if (hasFilter)
            Positioned(
              top: 12,
              left: 0,
              right: 0,
              child: Center(
                child: _FilterBadge(
                  countries: _filterCountries,
                  minRating: _filterMinRating,
                  onClear: () {
                    setState(() {
                      _filterCountries = {};
                      _filterMinRating = null;
                    });
                    _refreshMarkers();
                  },
                ),
              ),
            ),

          // ── 非鎖定底部資訊卡（不擋地圖互動）──────────────────────────────
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: IgnorePointer(
              ignoring: _selectedMarker == null,
              child: AnimatedSlide(
                offset: _selectedMarker != null
                    ? Offset.zero
                    : const Offset(0, 1.0),
                duration: const Duration(milliseconds: 220),
                curve: _selectedMarker != null
                    ? Curves.easeOut
                    : Curves.easeIn,
                child: _lastSelectedMarker != null
                    ? MarkerInfoPanel(
                        entity: _lastSelectedMarker!,
                        onClose: _dismissMarkerCard,
                        onNavigate: () {
                          _dismissMarkerCard();
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) => MarkerDetailPage(
                                  marker: _lastSelectedMarker!),
                            ),
                          );
                        },
                      )
                    : const SizedBox.shrink(),
              ),
            ),
          ),
        ],
      );
      }),
    );
  }
}

// ── 篩選 BottomSheet ────────────────────────────────────────────────────────────

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({
    required this.allMarkers,
    required this.selectedCountries,
    required this.minRating,
    required this.onApply,
  });

  final List<MarkerEntity> allMarkers;
  final Set<String> selectedCountries;
  final int? minRating;
  final void Function(Set<String> countries, int? minRating) onApply;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late Set<String> _countries;
  late int? _minRating;

  @override
  void initState() {
    super.initState();
    _countries = Set<String>.from(widget.selectedCountries);
    _minRating = widget.minRating;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    // 選項為正規化後去重的英文鍵（與標記列表的國家篩選同一套邏輯）
    final allCountries =
        CountryNormalizer.distinctKeys(widget.allMarkers.map((m) => m.country));

    return DraggableScrollableSheet(
      initialChildSize: 0.6,
      minChildSize: 0.4,
      maxChildSize: 0.9,
      expand: false,
      builder: (_, scrollController) => Column(
        children: [
          const _DragHandle(),

          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                Text(
                  l10n.mapFilterTitle,
                  style: Theme.of(context)
                      .textTheme
                      .titleMedium
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() {
                    _countries = {};
                    _minRating = null;
                  }),
                  child: Text(l10n.resetFilter),
                ),
              ],
            ),
          ),
          const Divider(height: 1),

          Expanded(
            child: ListView(
              controller: scrollController,
              children: [
                _SheetSection(
                  title: l10n.filterMinRating,
                  child: Wrap(
                    spacing: 8,
                    children: List.generate(5, (i) {
                      final v = i + 1;
                      final isSelected = _minRating == v;
                      return ChoiceChip(
                        label: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // 單枚印章（取代星號）
                            const SizedBox.square(
                              dimension: 14,
                              child: CustomPaint(
                                painter: StampPainter(stamped: true),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Text(l10n.starsAbove(v)),
                          ],
                        ),
                        selected: isSelected,
                        selectedColor: Theme.of(context)
                            .colorScheme
                            .secondaryContainer,
                        onSelected: (_) => setState(
                          () => _minRating = isSelected ? null : v,
                        ),
                      );
                    }),
                  ),
                ),

                if (allCountries.isNotEmpty)
                  _SheetSection(
                    title: l10n.mapCountryMultiSelect,
                    child: Column(
                      children: allCountries.map((c) {
                        return CheckboxListTile(
                          title: Text(
                              '${countryFlag(c)} ${CountryNormalizer.displayName(c, isEn: l10n.isEn)}'),
                          value: _countries.contains(c),
                          dense: true,
                          controlAffinity: ListTileControlAffinity.leading,
                          onChanged: (checked) => setState(() {
                            if (checked == true) {
                              _countries.add(c);
                            } else {
                              _countries.remove(c);
                            }
                          }),
                        );
                      }).toList(),
                    ),
                  ),
              ],
            ),
          ),

          Padding(
            padding: EdgeInsets.fromLTRB(
              16,
              8,
              16,
              8 + MediaQuery.of(context).padding.bottom,
            ),
            child: FilledButton(
              onPressed: () => widget.onApply(_countries, _minRating),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: Text(l10n.applyFilter),
            ),
          ),
        ],
      ),
    );
  }
}

/// 篩選面板中的小節標題包裝
class _SheetSection extends StatelessWidget {
  const _SheetSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            title,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                  color: Theme.of(context).colorScheme.primary,
                  fontWeight: FontWeight.bold,
                ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: child,
        ),
      ],
    );
  }
}

// ── 篩選狀態浮動 Badge ─────────────────────────────────────────────────────────

class _FilterBadge extends StatelessWidget {
  const _FilterBadge({
    required this.countries,
    required this.minRating,
    required this.onClear,
  });

  final Set<String> countries;
  final int? minRating;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final parts = <String>[];
    if (countries.isNotEmpty) parts.add(l10n.mapCountriesCount(countries.length));
    if (minRating != null) parts.add(l10n.starsAbove(minRating!));
    final separator = l10n.isEn ? ', ' : '、';

    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(blurRadius: 6, color: Colors.black26)
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.filter_list,
              size: 14,
              color: Theme.of(context).colorScheme.onPrimaryContainer,
            ),
            const SizedBox(width: 6),
            Text(
              l10n.mapFilterActive(parts.join(separator)),
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 8),
            GestureDetector(
              onTap: onClear,
              child: Icon(
                Icons.close,
                size: 14,
                color: Theme.of(context).colorScheme.onPrimaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DragHandle extends StatelessWidget {
  const _DragHandle();

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        height: 4,
        margin: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: Colors.grey[300],
          borderRadius: BorderRadius.circular(2),
        ),
      );
}
