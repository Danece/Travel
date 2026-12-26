// ══════════════════════════════════════════════════════════════════════════════
// 備份進度與取消
// ══════════════════════════════════════════════════════════════════════════════
//
// 建立備份分三步，對應實際流程：
//   ① 打包資料：快照資料庫＋逐張加入照片（done/total = 照片張數）
//   ② 上傳到雲端：分段續傳（done/total = 已上傳位元組 / ZIP 大小）
//   ③ 驗證並清理：確認 Drive 檔案大小、刪除超過保留份數的舊備份
//
// 取消：UI 呼叫 [BackupCancelToken.cancel]，流程在下一個檢查點拋出
// [BackupCancelledException]，並清掉暫存 ZIP、本機 Downloads 副本；
// 上傳中途取消時 Drive 尚未建立檔案（續傳工作階段未完成不會產生檔案）。
// 第 ③ 步開始後新備份已完整上傳，不再接受取消（UI 停用取消鍵）。

/// 備份步驟
enum BackupStep { pack, upload, verify }

/// 單一時間點的備份進度
class BackupProgress {
  const BackupProgress(this.step, {this.done = 0, this.total = 0});

  final BackupStep step;

  /// 本步驟已完成量（照片張數或位元組）
  final int done;

  /// 本步驟總量；0 表示無法得知（顯示為不定進度）
  final int total;

  /// 本步驟完成比例 0–1；總量未知時為 null
  double? get stepFraction =>
      total <= 0 ? null : (done / total).clamp(0.0, 1.0);

  // 各步驟在整體進度中的區間：打包 0–30%、上傳 30–90%、驗證 90–100%
  static const _ranges = {
    BackupStep.pack: (0.0, 0.30),
    BackupStep.upload: (0.30, 0.90),
    BackupStep.verify: (0.90, 1.0),
  };

  /// 整體完成比例 0–1（總量未知時取該步驟起點）
  double get overall {
    final (start, end) = _ranges[step]!;
    return start + (end - start) * (stepFraction ?? 0);
  }

  /// 這一步之後是否還能取消
  bool get cancellable => step != BackupStep.verify;

  @override
  String toString() => 'BackupProgress($step, $done/$total)';
}

/// 進度回呼
typedef BackupProgressCallback = void Function(BackupProgress progress);

/// 使用者取消備份
class BackupCancelledException implements Exception {
  const BackupCancelledException();

  @override
  String toString() => 'BackupCancelledException';
}

/// 取消權杖：UI 持有並呼叫 [cancel]；流程在各檢查點呼叫 [throwIfCancelled]
class BackupCancelToken {
  bool _cancelled = false;

  bool get isCancelled => _cancelled;

  void cancel() => _cancelled = true;

  void throwIfCancelled() {
    if (_cancelled) throw const BackupCancelledException();
  }
}
