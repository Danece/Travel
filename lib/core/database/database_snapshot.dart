// ── 資料庫快照 ────────────────────────────────────────────────────────────────
//
// DatabaseHelper.createSnapshot 的回傳結果與錯誤型別。
// 備份流程會把這裡的資訊寫入 ZIP 內的 manifest.json。

/// 快照時各表的筆數；表不存在時記 0
class SnapshotTableCounts {
  const SnapshotTableCounts({
    required this.markers,
    required this.trips,
    required this.tripStops,
    required this.tripExpenses,
  });

  /// 由「資料表名稱 → 筆數」建立；缺少的表視為 0
  factory SnapshotTableCounts.fromTableMap(Map<String, int> counts) =>
      SnapshotTableCounts(
        markers: counts['markers'] ?? 0,
        trips: counts['trips'] ?? 0,
        tripStops: counts['trip_stops'] ?? 0,
        tripExpenses: counts['trip_expenses'] ?? 0,
      );

  /// 快照要計數的資料表（SQLite 實際表名）
  static const tableNames = ['markers', 'trips', 'trip_stops', 'trip_expenses'];

  final int markers;
  final int trips;
  final int tripStops;
  final int tripExpenses;

  /// manifest.json 的 counts 物件（camelCase 鍵）
  Map<String, int> toJson() => {
        'markers': markers,
        'trips': trips,
        'tripStops': tripStops,
        'tripExpenses': tripExpenses,
      };

  @override
  bool operator ==(Object other) =>
      other is SnapshotTableCounts &&
      other.markers == markers &&
      other.trips == trips &&
      other.tripStops == tripStops &&
      other.tripExpenses == tripExpenses;

  @override
  int get hashCode => Object.hash(markers, trips, tripStops, tripExpenses);

  @override
  String toString() => 'SnapshotTableCounts(${toJson()})';
}

/// 一次成功快照的結果
class DatabaseSnapshot {
  const DatabaseSnapshot({
    required this.path,
    required this.schemaVersion,
    required this.journalMode,
    required this.counts,
  });

  /// 快照檔路徑（已通過驗證）
  final String path;

  /// 來源資料庫的 user_version（即 schema 版本）
  final int schemaVersion;

  /// 來源資料庫 PRAGMA journal_mode 的實際結果（小寫，例如 'delete'、'wal'）
  final String journalMode;

  /// 快照時讀到、且已在快照檔中驗證過的各表筆數
  final SnapshotTableCounts counts;
}

/// 資料庫檔案不存在：備份必須中止，不可建立空資料庫取代
///
/// UI 層會依語系顯示對應訊息；這裡的 toString 是預設（繁體中文）訊息。
class DatabaseMissingException implements Exception {
  const DatabaseMissingException();

  static const defaultMessage = '找不到資料庫，無法備份';

  @override
  String toString() => defaultMessage;
}

/// 快照驗證失敗：快照檔已刪除，備份必須中止
class SnapshotVerificationException implements Exception {
  const SnapshotVerificationException(this.message);

  final String message;

  @override
  String toString() => 'SnapshotVerificationException: $message';
}
