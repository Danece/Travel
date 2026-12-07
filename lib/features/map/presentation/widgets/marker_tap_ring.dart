import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import 'map_marker_icons.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 地圖標記點擊：擴散光環
// ══════════════════════════════════════════════════════════════════════════════
//
// 前一版用覆蓋層代替原生標記「跳一下」，但結束時原生標記的顯示是非同步的，
// 交接瞬間會出現短暫空白（看起來像複製品在跳）。改成：
//
//   點擊 → 原生更新一次：上一個選取的還原為一般、被點的直接換成選取圖示
//        → Flutter 覆蓋層在圖釘周圍畫一圈光環，向外擴散並淡出（一次）
//
// 光環只畫在原生標記「周圍」，從不隱藏或取代原生標記，所以沒有交接問題。
// 動畫期間傳給 GoogleMap 的標記集合不變，MapPage 也不 setState：
// 動畫只存在於 [MarkerTapRingOverlay] 自己的 AnimationController。
// 每次點擊的原生更新最多一次。

/// 光環總長
const Duration kMarkerRingDuration = Duration(milliseconds: 600);

/// 光環從圖釘邊緣向外擴散的距離（邏輯像素）
const double kMarkerRingSpread = 24.0;

/// 光環起始的不透明度與線寬（結束時淡出為 0、線寬變細）
const double kMarkerRingStartOpacity = 0.6;
const double kMarkerRingStartStroke = 3.0;
const double kMarkerRingEndStroke = 1.0;

// ── 座標換算（純函式）────────────────────────────────────────────────────────

/// GoogleMapController.getScreenCoordinate 的結果轉成邏輯像素。
///
/// Android 回傳實體像素，需除以 [devicePixelRatio]；iOS / Web 已是邏輯點
/// （[isPhysicalPixels] = false）。回傳 (0, 0) 視為取得失敗，回傳 null。
Offset? screenCoordinateToLogical(
  ScreenCoordinate coordinate, {
  required double devicePixelRatio,
  required bool isPhysicalPixels,
}) {
  if (coordinate.x == 0 && coordinate.y == 0) return null;
  if (devicePixelRatio <= 0) return null;
  final ratio = isPhysicalPixels ? devicePixelRatio : 1.0;
  return Offset(coordinate.x / ratio, coordinate.y / ratio);
}

/// 標記錨點（尖端）是否已在地圖正中央（[tolerance] 邏輯像素內）。
///
/// 點擊標記時會把鏡頭移到標記上；已在中央時不移動鏡頭、直接播放光環，
/// 否則等鏡頭移動結束（onCameraIdle）後才在新位置播放。
bool isAtMapCenter(Offset anchor, Size mapSize, {double tolerance = 2}) =>
    (anchor - mapSize.center(Offset.zero)).distance <= tolerance;

/// 光環的幾何：圓心（圖釘中心）與起始半徑（圖釘邊緣外一點）
@immutable
class MarkerRingGeometry {
  const MarkerRingGeometry({required this.center, required this.startRadius});

  final Offset center;
  final double startRadius;

  double get endRadius => startRadius + kMarkerRingSpread;

  /// 覆蓋層的範圍：以圓心為中心、可容納最大光環（含線寬）的正方形
  Rect get bounds => Rect.fromCircle(
      center: center, radius: endRadius + kMarkerRingStartStroke);
}

/// 依標記錨點（尖端）在畫面上的位置，算出光環的圓心與起始半徑。
/// 圓心 = 圖釘中心（錨點往上「尾端 + 圖釘半徑」），選取樣式為 1.3 倍。
MarkerRingGeometry ringGeometryForAnchor(Offset anchorPoint,
    {bool selected = true}) {
  final pin = markerPinGeometry(selected: selected);
  return MarkerRingGeometry(
    center: anchorPoint + pin.centerFromAnchor,
    // 從圖釘外緣（含描邊）稍外開始，避免一開始就壓在圖釘上
    startRadius: pin.radius + 2,
  );
}

/// 進度 [t]（0–1）時的光環外觀：半徑以 easeOutCubic 擴散，
/// 不透明度與線寬線性遞減（結束時完全透明）。
({double radius, double opacity, double stroke}) ringFrameAt(
  double t,
  MarkerRingGeometry g,
) {
  final p = t.clamp(0.0, 1.0);
  final eased = Curves.easeOutCubic.transform(p);
  return (
    radius: g.startRadius + (g.endRadius - g.startRadius) * eased,
    opacity: kMarkerRingStartOpacity * (1 - p),
    stroke: kMarkerRingStartStroke +
        (kMarkerRingEndStroke - kMarkerRingStartStroke) * p,
  );
}

// ── 選取狀態（純邏輯）────────────────────────────────────────────────────────

/// 一個事件的處理結果
class MarkerTapResult {
  const MarkerTapResult({
    this.patch = const {},
    this.startRing = false,
    this.stopRing = false,
  });

  /// 要「一次」送給原生端的變更（標記 id → 是否為選取樣式）；空的代表不需要更新
  final Map<String, bool> patch;

  /// 是否要播放光環
  final bool startRing;

  /// 是否要移除目前的光環
  final bool stopRing;

  bool get needsNativeUpdate => patch.isNotEmpty;
}

/// 點擊 / 取消選取 的狀態。
///
/// 保證：每次點擊最多一次原生更新；原生標記從不被隱藏。
class MarkerTapMachine {
  String? _selected;

  /// 目前選取（資訊卡顯示中）的標記
  String? get selectedId => _selected;

  /// 某標記是否應使用選取樣式（重建標記集合時使用）
  bool isSelected(String id) => id == _selected;

  /// 點擊標記 [id]。[canAnimate] 為 false（例如取不到螢幕座標）時不播光環。
  MarkerTapResult tap(String id, {required bool canAnimate}) {
    if (id == _selected) return const MarkerTapResult(); // 已選取：不重播、不更新
    final patch = <String, bool>{
      if (_selected != null) _selected!: false,
      id: true,
    };
    _selected = id;
    // 不能播時也要停掉上一個標記的光環（它已不是選取中的標記）
    return MarkerTapResult(
        patch: patch, startRing: canAnimate, stopRing: !canAnimate);
  }

  /// 取消選取（點地圖空白處、關閉資訊卡）：還原為一般樣式、移除光環
  MarkerTapResult clear() {
    final id = _selected;
    _selected = null;
    if (id == null) return const MarkerTapResult(stopRing: true);
    return MarkerTapResult(patch: {id: false}, stopRing: true);
  }
}

/// 把 [patch] 套用到標記集合：只替換 patch 內的標記，其餘維持原物件
/// （google_maps_flutter 比對後只會送出這幾個標記的更新）。
///
/// [iconOf] 必須能同步取得圖示（呼叫前先確保需要的圖示都已快取）。
Map<String, Marker> applyMarkerSelection(
  Map<String, Marker> markers,
  Map<String, bool> patch, {
  required BitmapDescriptor Function(String id, {required bool selected}) iconOf,
}) {
  if (patch.isEmpty) return markers;
  final next = Map.of(markers);
  patch.forEach((id, selected) {
    final marker = next[id];
    if (marker == null) return; // 已被篩選掉或刪除
    next[id] = marker.copyWith(
      iconParam: iconOf(id, selected: selected),
      // 選取中的標記疊在最上層，不被附近的標記遮住；還原時回到一般層級
      zIndexIntParam: markerZIndex(selected: selected),
    );
  });
  return next;
}

/// 標記的繪製層級：選取中 = 1（最上層），一般 = 0
int markerZIndex({required bool selected}) => selected ? 1 : 0;

// ── 覆蓋層 ────────────────────────────────────────────────────────────────────

/// 光環請求：在 [geometry]（地圖上的邏輯座標）以 [color] 播放一次
@immutable
class MarkerRingRequest {
  const MarkerRingRequest({
    required this.token,
    required this.geometry,
    required this.color,
  });

  /// 每次點擊遞增；同一個 token 不重播
  final int token;
  final MarkerRingGeometry geometry;
  final Color color;
}

/// 疊在 GoogleMap 上的光環覆蓋層（放在與 GoogleMap 相同的 Stack 中）。
///
/// 只監聽 [request]，用自己的 AnimationController 播放；MapPage 不會因動畫重建。
/// 播完後自行隱藏；請求被清除（null）時立即停止。
class MarkerTapRingOverlay extends StatefulWidget {
  const MarkerTapRingOverlay({super.key, required this.request});

  final ValueNotifier<MarkerRingRequest?> request;

  @override
  State<MarkerTapRingOverlay> createState() => _MarkerTapRingOverlayState();
}

class _MarkerTapRingOverlayState extends State<MarkerTapRingOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: kMarkerRingDuration)
        ..addStatusListener(_onStatus);

  MarkerRingRequest? _current;

  @override
  void initState() {
    super.initState();
    widget.request.addListener(_onRequest);
    _onRequest();
  }

  @override
  void didUpdateWidget(MarkerTapRingOverlay old) {
    super.didUpdateWidget(old);
    if (!identical(old.request, widget.request)) {
      old.request.removeListener(_onRequest);
      widget.request.addListener(_onRequest);
      _onRequest();
    }
  }

  @override
  void dispose() {
    widget.request.removeListener(_onRequest);
    _controller.dispose(); // 頁面卸載時取消動畫
    super.dispose();
  }

  void _onRequest() {
    final next = widget.request.value;
    if (next == null) {
      _controller.stop();
      if (_current != null) setState(() => _current = null);
      return;
    }
    if (next.token == _current?.token) return;
    setState(() => _current = next); // 只重建覆蓋層本身
    _controller.forward(from: 0); // 新點擊：上一個光環直接被取代
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _current != null) {
      setState(() => _current = null); // 播完一次即隱藏
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    if (current == null) return const SizedBox.shrink();
    final bounds = current.geometry.bounds;
    return Positioned.fromRect(
      rect: bounds,
      child: IgnorePointer(
        // 不攔截手勢：地圖拖曳、縮放照常
        child: RepaintBoundary(
          child: CustomPaint(
            size: bounds.size,
            painter: _RingPainter(
              animation: _controller,
              geometry: current.geometry,
              origin: bounds.topLeft,
              color: current.color,
            ),
          ),
        ),
      ),
    );
  }
}

/// 只重畫光環本身（repaint 綁定動畫，不經過 build）
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.animation,
    required this.geometry,
    required this.origin,
    required this.color,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final MarkerRingGeometry geometry;
  final Offset origin;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final f = ringFrameAt(animation.value, geometry);
    if (f.opacity <= 0) return;
    canvas.drawCircle(
      geometry.center - origin,
      f.radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = f.stroke
        ..color = color.withValues(alpha: f.opacity)
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.geometry != geometry || old.color != color || old.origin != origin;
}
