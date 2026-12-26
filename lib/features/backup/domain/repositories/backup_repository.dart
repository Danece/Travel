import '../backup_progress.dart';
import '../entities/backup_file_entity.dart';
import '../entities/restore_entities.dart';

abstract interface class BackupRepository {
  /// 壓縮 DB + photos/ 並上傳至 Google Drive，回傳備份檔資訊。
  /// [onProgress] 回報「打包 → 上傳 → 驗證」進度；
  /// [cancelToken] 取消時拋出 BackupCancelledException，不留下半成品。
  Future<BackupFileEntity> createBackup({
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  });

  /// 還原第一階段：下載 [fileId] 的 ZIP、解壓到暫存並驗證，不動正式資料。
  /// 驗證不通過時拋出 RestoreRejectedException。
  Future<PreparedRestore> prepareRestore(String fileId);

  /// 還原第二階段：使用者確認後，以 [prepared] 取代目前的資料庫並補上照片。
  /// 替換後失敗時會回復到還原前並拋出 RestoreFailedException。
  Future<RestoreResult> applyRestore(PreparedRestore prepared);

  /// 使用者取消還原：清理暫存，資料不動
  Future<void> cancelRestore(PreparedRestore prepared);

  /// 取得 Drive 上的備份檔案清單（依建立時間降冪排列）
  Future<List<BackupFileEntity>> getBackupList();

  /// 刪除 Drive 上指定 [fileId] 的備份
  Future<void> deleteBackup(String fileId);
}
