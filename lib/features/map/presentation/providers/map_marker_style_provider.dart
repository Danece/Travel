import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/services/preferences_service.dart';
import '../../domain/map_marker_style.dart';

// ── 地圖標記樣式 ─────────────────────────────────────────────────────────────
//
// 從 SharedPreferences 的 `map_marker_style` 讀取；缺值＝standard。
// 設定頁切換、還原備份都透過 [MapMarkerStyleNotifier.set] 寫入並通知地圖頁。

class MapMarkerStyleNotifier extends AsyncNotifier<MapMarkerStyle> {
  @override
  Future<MapMarkerStyle> build() async {
    try {
      return MapMarkerStyle.fromStorage(
          await PreferencesService.instance.getMapMarkerStyle());
    } catch (_) {
      // 設定讀不到（例如測試環境沒有 SharedPreferences）→ 預設樣式
      return MapMarkerStyle.standard;
    }
  }

  Future<void> set(MapMarkerStyle style) async {
    await PreferencesService.instance.setMapMarkerStyle(style.storageKey);
    state = AsyncData(style);
  }
}

final mapMarkerStyleProvider =
    AsyncNotifierProvider<MapMarkerStyleNotifier, MapMarkerStyle>(
  MapMarkerStyleNotifier.new,
);
