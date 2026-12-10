// 備份上傳的錯誤類型
//
// BackupUploadFailedException：網路類錯誤重試用完、或上傳完成後驗證失敗。
//   UI 只顯示友善文案（備份檔已保存在 Downloads），原始例外只寫 log，
//   不把例外內容與網址顯示給使用者。
// 401 / 403 等授權錯誤不會包成這個例外，維持原本的錯誤（DetailedApiRequestError）。

/// 備份上傳失敗（已重試或驗證不通過）
class BackupUploadFailedException implements Exception {
  const BackupUploadFailedException(this.reason, {this.cause});

  /// 給 log 用的簡短原因（不含網址）
  final String reason;

  /// 最後一次的原始例外，只寫 log、不顯示在 UI
  final Object? cause;

  @override
  String toString() => 'BackupUploadFailedException: $reason';
}
