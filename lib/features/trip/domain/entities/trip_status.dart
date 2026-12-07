// ── 旅程相關狀態 ──────────────────────────────────────────────────────────────
//
// 資料庫中以 enum 的 name 字串儲存（'planning'、'pending'…）。
// 從資料庫讀到未知字串（例如未來版本新增的狀態、手動改過的資料）時
// 一律退回預設值，絕不拋出例外，避免一筆異常資料讓整個清單無法顯示。

/// 旅程狀態
enum TripStatus {
  planning, // 規劃中（預設）
  ongoing, // 進行中
  done; // 已結束

  static const defaultValue = TripStatus.planning;

  /// 資料庫字串 → enum；未知或 null 時回傳 [defaultValue]
  static TripStatus fromDb(Object? value) => values.firstWhere(
        (s) => s.name == value,
        orElse: () => defaultValue,
      );
}

/// 旅程地點狀態
enum StopStatus {
  pending, // 尚未抵達（預設）
  arrived, // 已抵達
  skipped; // 略過

  static const defaultValue = StopStatus.pending;

  /// 資料庫字串 → enum；未知或 null 時回傳 [defaultValue]
  static StopStatus fromDb(Object? value) => values.firstWhere(
        (s) => s.name == value,
        orElse: () => defaultValue,
      );
}

/// 抵達紀錄的來源
enum ArrivalSource {
  auto, // 依定位自動判定
  manual; // 使用者手動標記（未知值的預設）

  static const defaultValue = ArrivalSource.manual;

  /// 資料庫字串 → enum。
  /// 欄位為 NULL（尚未抵達）時回傳 null；有值但無法辨識時回傳 [defaultValue]。
  static ArrivalSource? fromDb(Object? value) {
    if (value == null) return null;
    return values.firstWhere(
      (s) => s.name == value,
      orElse: () => defaultValue,
    );
  }
}
