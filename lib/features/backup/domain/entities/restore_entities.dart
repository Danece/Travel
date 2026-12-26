// ── 還原流程的資料型別 ────────────────────────────────────────────────────────
//
// 還原分成兩階段，中間由 UI 顯示確認對話框：
//   prepareRestore → （使用者確認）→ applyRestore
//                  → （使用者取消）→ cancelRestore
// PreparedRestore 帶著第一階段的結果與暫存檔位置，第二階段只依它執行。

/// 已下載、解壓並驗證完成，等待使用者確認的還原
class PreparedRestore {
  PreparedRestore({
    required this.backupMarkerCount,
    required this.backupTripCount,
    required this.currentMarkerCount,
    required this.currentTripCount,
    required this.backupSchemaVersion,
    required this.hasManifest,
    required this.workDirPath,
    required this.zipPath,
    this.settings = const {},
  });

  /// 備份內的標記 / 旅程筆數（表不存在為 0）
  final int backupMarkerCount;
  final int backupTripCount;

  /// 目前裝置上的標記 / 旅程筆數（資料庫不存在為 0）
  final int currentMarkerCount;
  final int currentTripCount;

  /// 備份資料庫本身的 user_version（不依賴 manifest）
  final int backupSchemaVersion;

  /// 備份 ZIP 是否含 manifest.json（舊備份沒有）
  final bool hasManifest;

  /// manifest.json 的 settings（1.9.0 起：地圖標記樣式）；舊備份為空
  final Map<String, Object?> settings;

  /// 解壓用的暫存資料夾（restore_tmp/）與下載的暫存 ZIP；由還原流程負責清理
  final String workDirPath;
  final String zipPath;

  /// 備份的標記比目前少：確認對話框要用警示色提醒
  bool get backupHasFewerMarkers => backupMarkerCount < currentMarkerCount;

  /// 已套用或已取消；同一份 PreparedRestore 只能用一次
  bool consumed = false;
}

/// 還原成功的結果
class RestoreResult {
  const RestoreResult({
    required this.restoredMarkerCount,
    required this.missingPhotoCount,
    required this.safetyCopyPath,
    this.upgradeChangedData = false,
  });

  /// 還原後資料庫中的標記筆數
  final int restoredMarkerCount;

  /// 還原的是舊版備份，重新開啟時的升級（v5 國家名稱整合）改動了資料。
  /// 為 true 時還原後的資料已與雲端備份不同，應維持「有尚未備份的資料」。
  final bool upgradeChangedData;

  /// 還原完成後「有尚未備份的資料」旗標應有的值
  bool get hasUnbackedChangesAfterRestore => upgradeChangedData;

  /// 標記引用的照片中，經 PhotoPathResolver 解析後仍找不到檔案的張數（僅統計）
  final int missingPhotoCount;

  /// 還原前建立的保險副本路徑；全新安裝（原本沒有資料庫）時為 null
  final String? safetyCopyPath;
}

/// 備份被拒絕的原因（驗證階段，現有資料完全未動）
enum RestoreRejectReason {
  /// 備份 ZIP 中沒有 travel_mark.db
  databaseMissing('備份檔中找不到資料庫'),

  /// 備份資料庫 user_version 比目前 App 支援的新
  newerVersion('此備份來自較新版本，請先更新 App'),

  /// integrity_check 不是 ok，或根本無法以 SQLite 開啟
  integrityFailed('備份資料庫已損毀，無法還原'),

  /// 沒有 markers 表
  notTravelMarkBackup('這不是有效的 TravelMark 備份'),

  /// ZIP 內含路徑穿越或絕對路徑的項目
  unsafePath('備份檔包含不安全的檔案路徑，已拒絕還原');

  const RestoreRejectReason(this.defaultMessage);

  /// 預設（繁體中文）訊息；UI 依語系另行顯示
  final String defaultMessage;
}

/// 備份驗證未通過：還原中止，現有資料與檔案完全未變更
class RestoreRejectedException implements Exception {
  const RestoreRejectedException(this.reason, [this.detail]);

  final RestoreRejectReason reason;

  /// 除錯用的補充資訊（例如 integrity_check 的結果），不顯示給使用者
  final String? detail;

  @override
  String toString() => reason.defaultMessage;
}

/// 替換資料庫之後失敗：已嘗試回復到還原前的狀態
class RestoreFailedException implements Exception {
  const RestoreFailedException({
    required this.cause,
    required this.rolledBack,
    this.rollbackError,
  });

  /// 原始失敗原因
  final Object cause;

  /// true：已用保險副本換回原本的資料；
  /// false：沒有保險副本（全新安裝），已刪除未完成的檔案；或回復本身失敗
  final bool rolledBack;

  /// 回復過程本身的錯誤（null 表示回復流程正常完成）
  final Object? rollbackError;

  @override
  String toString() {
    if (rollbackError != null) {
      return '還原失敗，且回復失敗（$cause；回復錯誤：$rollbackError）';
    }
    return rolledBack
        ? '還原失敗，已回復到還原前的資料（$cause）'
        : '還原失敗（$cause）';
  }
}
