// ══════════════════════════════════════════════════════════════════════════════
// 地圖標記樣式（設定頁可切換）
// ══════════════════════════════════════════════════════════════════════════════
//
// - standard：原本的紅色地圖針（原生 Marker＋原生叢集），預設值
// - pin：圖釘（疊加 Widget，針尖對準座標，落下彈跳）
// - scroll：橫向卷軸（疊加 Widget，紅色小點對準座標，卷軸懸浮展開）
//
// 存在 SharedPreferences 的 `map_marker_style`（字串）；缺值或不認得＝standard。
// 會寫進備份 manifest.json 的 settings；舊版備份沒有這個欄位時還原為 standard。

enum MapMarkerStyle {
  standard('standard'),
  pin('pin'),
  scroll('scroll');

  const MapMarkerStyle(this.storageKey);

  /// 寫入 SharedPreferences／備份 manifest 的字串
  final String storageKey;

  /// 疊加 Widget 呈現（pin／scroll）；standard 走原生 Marker
  bool get usesOverlay => this != MapMarkerStyle.standard;

  static MapMarkerStyle fromStorage(String? value) =>
      MapMarkerStyle.values.firstWhere(
        (s) => s.storageKey == value,
        orElse: () => MapMarkerStyle.standard,
      );
}

/// 備份 manifest.json 中 settings 的鍵名
const kBackupSettingMapMarkerStyle = 'map_marker_style';

/// 從備份的 settings 取出標記樣式；沒有這個欄位（舊版備份）或值不認得＝standard
MapMarkerStyle restoredMapMarkerStyle(Map<String, Object?> settings) {
  final v = settings[kBackupSettingMapMarkerStyle];
  return MapMarkerStyle.fromStorage(v is String ? v : null);
}
