// ── 備份保留規則（純函式，方便單元測試）──────────────────────────────────────

/// 決定保留規則時需要的備份資訊：Drive 檔案 id 與建立時間
typedef BackupRecord = ({String id, DateTime? createdTime});

/// 從 [backups] 中挑出超過保留數量、應刪除的備份 id。
///
/// 規則：
///   - 依建立時間由新到舊排序（不依賴輸入順序），保留最新 [keep] 份，其餘刪除
///   - 時間相同時以輸入順序決定先後（排序穩定，結果可預期）
///   - 沒有建立時間的備份無法判斷新舊，一律不刪除，也不佔保留名額
///   - 份數 ≤ [keep] 時不刪除任何備份
///
/// 回傳順序為由新到舊（第 keep+1 新的排在最前面）。
List<String> selectBackupsToPrune(
  List<BackupRecord> backups, {
  required int keep,
}) {
  if (keep < 0) {
    throw ArgumentError.value(keep, 'keep', '保留數量不可為負數');
  }

  // 帶上原始索引，讓排序在時間相同時保持輸入順序（Dart 的 sort 不保證穩定）
  final dated = [
    for (final (index, backup) in backups.indexed)
      if (backup.createdTime != null) (index: index, backup: backup),
  ];
  if (dated.length <= keep) return const [];

  dated.sort((a, b) {
    final byTime = b.backup.createdTime!.compareTo(a.backup.createdTime!);
    return byTime != 0 ? byTime : a.index.compareTo(b.index);
  });

  return [for (final e in dated.skip(keep)) e.backup.id];
}
