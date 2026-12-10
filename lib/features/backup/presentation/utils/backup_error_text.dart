// 備份頁的錯誤訊息（友善文案）
//
// 備份、還原、刪除失敗時以 SnackBar 顯示，不蓋掉備份歷史列表。
// 還原與刪除一律不顯示原始例外文字與網址（原始例外只寫 log）；
// 備份沿用 v1.7.1 的規則（401 / 403 等授權錯誤維持原本的顯示）。

import '../../../../core/database/database_snapshot.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../data/upload/drive_resumable_uploader.dart'
    show isRetryableUploadError;
import '../../domain/backup_upload_errors.dart';
import '../../domain/entities/restore_entities.dart';

/// 發生錯誤的操作
enum BackupOperation {
  /// 建立備份
  backup,

  /// 還原第一階段：下載、解壓、驗證（不動任何資料）
  restorePrepare,

  /// 還原第二階段：替換資料
  restoreApply,

  /// 刪除 Drive 上的備份
  delete,

  /// 載入備份清單
  list,
}

/// 依操作與錯誤類型回傳要顯示的訊息
String backupErrorText(
  Object? error,
  AppLocalizations l10n, {
  required BackupOperation operation,
}) {
  // 各操作共用的已知錯誤
  final known = switch (error) {
    DatabaseMissingException() => l10n.backupDatabaseMissing,
    BackupUploadFailedException() => l10n.backupUploadFailed,
    // 網路類錯誤（斷線、逾時、5xx）：不顯示原始例外與網址
    final Object e when isRetryableUploadError(e) => l10n.backupNetworkFailed,
    // 未登入：訊息本身就是給使用者看的文案
    LocalFailure(:final message) => message,
    RestoreRejectedException(:final reason) => switch (reason) {
        RestoreRejectReason.databaseMissing =>
          l10n.restoreRejectDatabaseMissing,
        RestoreRejectReason.newerVersion => l10n.restoreRejectNewerVersion,
        RestoreRejectReason.integrityFailed => l10n.restoreRejectIntegrity,
        RestoreRejectReason.notTravelMarkBackup =>
          l10n.restoreRejectNotTravelMark,
        RestoreRejectReason.unsafePath => l10n.restoreRejectUnsafePath,
      },
    // 已用保險副本換回原本的資料
    RestoreFailedException(rolledBack: true, rollbackError: null) =>
      l10n.restoreFailedRolledBackSafe,
    // 沒有保險副本（全新安裝）或回復本身失敗
    RestoreFailedException() => l10n.restoreIncomplete,
    _ => null,
  };
  if (known != null) return known;

  // 其他錯誤：依操作給通用文案（不含例外文字）；
  // 建立備份與載入清單維持原本的顯示（含 401 / 403 等授權錯誤）
  return switch (operation) {
    BackupOperation.restorePrepare => l10n.restorePrepareFailed,
    BackupOperation.restoreApply => l10n.restoreFailedGeneric,
    BackupOperation.delete => l10n.deleteFailed,
    BackupOperation.backup || BackupOperation.list => error.toString(),
  };
}
