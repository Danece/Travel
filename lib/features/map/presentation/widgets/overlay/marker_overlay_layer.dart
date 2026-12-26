import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../marker/domain/entities/marker_entity.dart';
import '../../../domain/map_marker_style.dart';
import 'map_projection.dart';
import 'overlay_clustering.dart';
import 'overlay_markers.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 疊加標記圖層（pin／scroll 樣式）
// ══════════════════════════════════════════════════════════════════════════════
//
// 疊在 GoogleMap 上方，與地圖同一個座標系：
//   - 鏡頭變動（onCameraMove）→ [viewport] 更新 → 重新投影、篩選可視範圍、必要時叢集
//   - 動畫（落下／展開、浮動、波紋、發光、剪影呼吸）共用一個 Ticker＋碼表，
//     只在有動畫要播時才跑；「減少動態效果」時完全不跑，直接顯示最終樣子
//   - 落下／展開只在第一次載入或切換樣式（[introToken] 改變）時播放：
//     可視範圍內前 [kIntroMaxAnimated] 顆依序延遲 [kIntroStagger]，其餘直接出現；
//     之後平移／縮放新進入畫面的標記不播

/// 開場動畫最多幾顆
const int kIntroMaxAnimated = 20;

/// 開場動畫每顆延遲
const Duration kIntroStagger = Duration(milliseconds: 160);

/// 圖釘落下、卷軸展開的長度
const Duration kPinDropDuration = Duration(milliseconds: 700);
const Duration kScrollUnfoldDuration = Duration(milliseconds: 900);

class MarkerOverlayLayer extends StatefulWidget {
  const MarkerOverlayLayer({
    super.key,
    required this.style,
    required this.markers,
    required this.viewport,
    required this.onMarkerTap,
    required this.onClusterTap,
    this.selectedId,
    this.loading = false,
    this.introToken = 0,
  });

  /// pin 或 scroll（standard 不使用這個圖層）
  final MapMarkerStyle style;
  final List<MarkerEntity> markers;
  final ValueListenable<MapViewport?> viewport;
  final String? selectedId;

  /// 資料載入中：顯示灰色剪影
  final bool loading;

  /// 改變時重播開場動畫（切換樣式、重新載入資料）
  final int introToken;

  final ValueChanged<MarkerEntity> onMarkerTap;
  final ValueChanged<List<MarkerEntity>> onClusterTap;

  @override
  State<MarkerOverlayLayer> createState() => _MarkerOverlayLayerState();
}

class _MarkerOverlayLayerState extends State<MarkerOverlayLayer>
    with SingleTickerProviderStateMixin {
  // 全部動畫共用的時間來源：Ticker 的經過時間（依畫面幀時間，測試的假時間也適用）。
  // Ticker 停下時把已經過的時間累加到 _baseMs，重新啟動後接續計時。
  late final Ticker _ticker = createTicker((elapsed) {
    _nowMsValue = _baseMs + elapsed.inMilliseconds;
    _frame.value++;
  });
  final _frame = ValueNotifier<int>(0);
  int _baseMs = 0;
  int _nowMsValue = 0;

  bool _reduceMotion = false;

  // 開場動畫：id → 第幾顆；開始時間（碼表毫秒）
  Map<String, int> _introOrder = const {};
  int _introStartMs = 0;
  bool _introPending = true;

  // 叢集／投影結果快取：鏡頭、資料、選取沒變就沿用
  MapViewport? _cachedViewport;
  List<MarkerEntity>? _cachedMarkers;
  String? _cachedSelected;
  List<OverlayItem> _items = const [];
  Map<String, MarkerEntity> _byId = const {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _syncTicker();
  }

  @override
  void didUpdateWidget(MarkerOverlayLayer old) {
    super.didUpdateWidget(old);
    if (old.introToken != widget.introToken || old.style != widget.style) {
      _introPending = true;
      _introOrder = const {};
    }
    _syncTicker();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  // ── Ticker 開關 ────────────────────────────────────────────────────────────

  int get _nowMs => _nowMsValue;

  Duration get _introDuration => widget.style == MapMarkerStyle.scroll
      ? kScrollUnfoldDuration
      : kPinDropDuration;

  bool get _introRunning =>
      _introOrder.isNotEmpty &&
      _nowMs <
          _introStartMs +
              (_introOrder.length - 1) * kIntroStagger.inMilliseconds +
              _introDuration.inMilliseconds;

  bool get _needsTicker =>
      !_reduceMotion &&
      (widget.loading ||
          widget.selectedId != null ||
          widget.style == MapMarkerStyle.scroll || // 卷軸持續浮動
          (_introPending && widget.markers.isNotEmpty) ||
          _introRunning);

  void _syncTicker() {
    final need = _needsTicker;
    if (need && !_ticker.isActive) {
      _ticker.start();
    } else if (!need && _ticker.isActive) {
      _ticker.stop();
      _baseMs = _nowMsValue;
    }
  }

  // ── 版面 ──────────────────────────────────────────────────────────────────

  List<OverlayItem> _layout(MapViewport vp) {
    if (identical(vp, _cachedViewport) &&
        identical(widget.markers, _cachedMarkers) &&
        widget.selectedId == _cachedSelected) {
      return _items;
    }
    _cachedViewport = vp;
    _cachedSelected = widget.selectedId;
    if (!identical(widget.markers, _cachedMarkers)) {
      _cachedMarkers = widget.markers;
      _byId = {for (final m in widget.markers) m.id: m};
    }
    _items = layoutOverlay(
      [
        for (final m in widget.markers)
          OverlayPoint(m.id, m.latitude, m.longitude),
      ],
      vp,
      selectedId: widget.selectedId,
    );

    // 第一次有標記可顯示：決定開場動畫的順序（由上而下，看起來像依序落下）
    if (_introPending && _items.isNotEmpty) {
      _introPending = false;
      if (!_reduceMotion) {
        final singles = _items.whereType<OverlaySingle>().toList()
          ..sort((a, b) => a.screen.dy.compareTo(b.screen.dy));
        _introOrder = {
          for (final (i, s) in singles.take(kIntroMaxAnimated).indexed) s.id: i,
        };
        _introStartMs = _nowMs;
      }
      // Ticker 狀態在這一幀結束後再調整（建構中不可改）
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncTicker();
      });
    }
    return _items;
  }

  /// 開場動畫進度 0–1；null＝不播（直接顯示最終樣子）
  double? _introProgress(String id) {
    final i = _introOrder[id];
    if (i == null) return null;
    final start = _introStartMs + i * kIntroStagger.inMilliseconds;
    final u = (_nowMs - start) / _introDuration.inMilliseconds;
    if (u >= 1) return null;
    return u < 0 ? 0 : u;
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MapViewport?>(
      valueListenable: widget.viewport,
      builder: (context, vp, _) {
        if (vp == null) return const SizedBox.shrink();
        final items = _layout(vp);
        return ValueListenableBuilder<int>(
          valueListenable: _frame,
          builder: (context, _, __) {
            // 開場動畫全部播完：可以停掉 Ticker
            if (_ticker.isActive && !_needsTicker) {
              SchedulerBinding.instance.addPostFrameCallback((_) {
                if (mounted) _syncTicker();
              });
            }
            return Stack(
              clipBehavior: Clip.none,
              children: [
                if (widget.loading && widget.markers.isEmpty)
                  ..._ghosts(vp.size),
                for (final item in items) _positioned(item),
              ],
            );
          },
        );
      },
    );
  }

  // ── 單一項目 ──────────────────────────────────────────────────────────────

  Widget _positioned(OverlayItem item) {
    final (geometry, child) = switch (item) {
      OverlayCluster() => (
          clusterGeometry,
          ClusterBadge(
            count: item.count,
            onTap: () => widget.onClusterTap([
              for (final id in item.ids)
                if (_byId[id] case final m?) m,
            ]),
          ),
        ),
      OverlaySingle() => _single(item),
    };
    return Positioned(
      key: ValueKey(item.key),
      left: item.screen.dx - geometry.anchor.dx,
      top: item.screen.dy - geometry.anchor.dy,
      child: RepaintBoundary(child: child),
    );
  }

  (OverlayMarkerGeometry, Widget) _single(OverlaySingle item) {
    final entity = _byId[item.id]!;
    final selected = widget.selectedId == item.id;
    final t = _nowMs / 1000.0;
    final intro = _introProgress(item.id);
    void tap() => widget.onMarkerTap(entity);

    if (widget.style == MapMarkerStyle.scroll) {
      // 每顆浮動相位不同，避免整齊劃一地上下動
      final phase = (item.id.hashCode % 1000) / 1000 * 2 * math.pi;
      final float =
          _reduceMotion ? 0.0 : 3 * math.sin(2 * math.pi * t / 2.4 + phase);
      final unfold = intro == null
          ? 1.0
          : Curves.easeOutBack.transform(intro.clamp(0.0, 1.0));
      final glow = !selected
          ? null
          : _reduceMotion
              ? 1.0
              : 0.5 - 0.5 * math.cos(2 * math.pi * t / 1.6);
      Widget w = ScrollMarker(
        title: entity.title,
        float: float,
        unfold: unfold,
        glow: glow,
        onTap: tap,
      );
      if (intro != null) {
        w = Opacity(opacity: (intro * 4).clamp(0.0, 1.0), child: w);
      }
      return (scrollGeometry, w);
    }

    final ripple = selected && !_reduceMotion ? (t % 1.7) / 1.7 : null;
    Widget w = PinMarker(
      title: entity.title,
      selected: selected,
      ripple: ripple,
      onTap: tap,
    );
    if (intro != null) w = _drop(w, intro);
    return (pinGeometry, w);
  }

  /// 圖釘落下＋彈跳（標籤與圖釘一起動；縮放以針尖為基準）
  Widget _drop(Widget child, double u) {
    double lerp(double a, double b, double t) => a + (b - a) * t;
    double seg(double from, double to) =>
        ((u - from) / (to - from)).clamp(0.0, 1.0);

    double dy;
    double sy;
    if (u < 0.55) {
      dy = lerp(-420, 0, Curves.easeIn.transform(seg(0, 0.55)));
      sy = u < 0.5 ? 1 : lerp(1, 0.9, seg(0.5, 0.55));
    } else if (u < 0.72) {
      final k = Curves.easeOut.transform(seg(0.55, 0.72));
      dy = lerp(0, -14, k);
      sy = lerp(0.9, 1.03, k);
    } else if (u < 0.88) {
      final k = Curves.easeIn.transform(seg(0.72, 0.88));
      dy = lerp(-14, 0, k);
      sy = lerp(1.03, 0.98, k);
    } else {
      dy = 0;
      sy = lerp(0.98, 1, seg(0.88, 1));
    }
    final g = pinGeometry;
    return Opacity(
      opacity: (u / 0.12).clamp(0.0, 1.0),
      child: Transform(
        alignment: FractionalOffset(
            g.anchor.dx / g.size.width, g.anchor.dy / g.size.height),
        transform: Matrix4.translationValues(0, dy, 0)
          ..multiply(Matrix4.diagonal3Values(1, sy, 1)),
        child: child,
      ),
    );
  }

  // ── 載入中：灰色剪影 ──────────────────────────────────────────────────────

  static const _ghostSpots = [
    Offset(0.24, 0.34),
    Offset(0.62, 0.28),
    Offset(0.44, 0.52),
    Offset(0.76, 0.58),
    Offset(0.30, 0.70),
  ];

  List<Widget> _ghosts(Size size) {
    final t = _nowMs / 1000.0;
    return [
      for (final (i, f) in _ghostSpots.indexed)
        Positioned(
          left: f.dx * size.width - 13,
          top: f.dy * size.height - 33,
          child: GhostPin(
            opacity: _reduceMotion
                ? 0.5
                : 0.3 +
                    0.45 *
                        (0.5 -
                            0.5 * math.cos(2 * math.pi * (t / 1.2 - i * 0.15))),
          ),
        ),
    ];
  }
}
