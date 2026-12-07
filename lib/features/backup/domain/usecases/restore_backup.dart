import '../entities/restore_entities.dart';
import '../repositories/backup_repository.dart';

/// 還原第一階段：下載並驗證備份（不動正式資料）
class PrepareRestore {
  const PrepareRestore(this._repository);
  final BackupRepository _repository;

  Future<PreparedRestore> call(String fileId) =>
      _repository.prepareRestore(fileId);
}

/// 還原第二階段：使用者確認後套用
class ApplyRestore {
  const ApplyRestore(this._repository);
  final BackupRepository _repository;

  Future<RestoreResult> call(PreparedRestore prepared) =>
      _repository.applyRestore(prepared);
}

/// 使用者取消還原：清理暫存
class CancelRestore {
  const CancelRestore(this._repository);
  final BackupRepository _repository;

  Future<void> call(PreparedRestore prepared) =>
      _repository.cancelRestore(prepared);
}
