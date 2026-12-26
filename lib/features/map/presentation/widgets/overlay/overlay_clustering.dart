import 'dart:ui' show Offset;

import 'map_projection.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 疊加標記的可視範圍篩選與叢集
// ══════════════════════════════════════════════════════════════════════════════
//
// 規則（使用者已同意的提案）：
//   1. 只處理可視範圍＋外擴一圈的標記
//   2. 範圍內 ≤ [kOverlayMaxSingles] 個：每個都完整呈現
//   3. 超過：以世界座標切成 [kOverlayClusterCell] dp 的方格，
//      同一格 ≥ 2 個合併成數字徽章，只有 1 個的仍完整呈現。
//      方格以世界座標對齊，平移地圖時分組不變，只有縮放時才重新分組。

/// 範圍內超過這個數量才開始合併
const int kOverlayMaxSingles = 60;

/// 叢集方格大小（dp）
const double kOverlayClusterCell = 64;

/// 可視範圍外擴（dp）：標記移入畫面前就先建好，不會突然冒出來
const double kOverlayViewportMargin = 80;

/// 要呈現的一個項目：單一標記或叢集
sealed class OverlayItem {
  const OverlayItem();

  /// 穩定的 key（讓 Widget 狀態在平移時保留）
  String get key;

  /// 在畫面上的錨點（單一標記＝座標，叢集＝成員平均）
  Offset get screen;
}

class OverlaySingle extends OverlayItem {
  const OverlaySingle({required this.id, required this.screen});

  final String id;
  @override
  final Offset screen;

  @override
  String get key => 'm:$id';
}

class OverlayCluster extends OverlayItem {
  const OverlayCluster({
    required this.cellKey,
    required this.ids,
    required this.screen,
  });

  final String cellKey;
  final List<String> ids;
  @override
  final Offset screen;

  int get count => ids.length;

  @override
  String get key => 'c:$cellKey';
}

/// 需要的最小資料（不依賴 MarkerEntity，方便測試）
class OverlayPoint {
  const OverlayPoint(this.id, this.latitude, this.longitude);
  final String id;
  final double latitude;
  final double longitude;
}

/// 依目前鏡頭算出要呈現的項目。
/// [selectedId] 的標記一律單獨呈現（不會被併進叢集），選取效果才看得到。
List<OverlayItem> layoutOverlay(
  List<OverlayPoint> points,
  MapViewport viewport, {
  String? selectedId,
  int maxSingles = kOverlayMaxSingles,
  double cell = kOverlayClusterCell,
  double margin = kOverlayViewportMargin,
}) {
  final visible = <(OverlayPoint, Offset)>[];
  for (final pt in points) {
    final s = viewport.project(pt.latitude, pt.longitude);
    if (viewport.isVisible(s, margin: margin)) visible.add((pt, s));
  }

  if (visible.length <= maxSingles) {
    return [
      for (final (pt, s) in visible) OverlaySingle(id: pt.id, screen: s),
    ];
  }

  // 以世界座標分格（同一縮放等級下平移不會改變分組）
  final cells = <String, List<(OverlayPoint, Offset)>>{};
  final items = <OverlayItem>[];
  for (final entry in visible) {
    final (pt, s) = entry;
    if (pt.id == selectedId) {
      items.add(OverlaySingle(id: pt.id, screen: s));
      continue;
    }
    final w = viewport.worldPoint(pt.latitude, pt.longitude);
    final key = '${(w.dx / cell).floor()}:${(w.dy / cell).floor()}';
    (cells[key] ??= []).add(entry);
  }
  for (final MapEntry(key: key, value: members) in cells.entries) {
    if (members.length == 1) {
      final (pt, s) = members.single;
      items.add(OverlaySingle(id: pt.id, screen: s));
    } else {
      var sum = Offset.zero;
      for (final (_, s) in members) {
        sum += s;
      }
      items.add(OverlayCluster(
        cellKey: key,
        ids: [for (final (pt, _) in members) pt.id],
        screen: sum / members.length.toDouble(),
      ));
    }
  }
  return items;
}
