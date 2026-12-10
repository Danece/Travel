// ── 備份前的保護判斷（純函式，方便單元測試）──────────────────────────────────

/// 是否需要在備份前請使用者確認「目前沒有任何標記」。
///
/// 情境：本機 markers 為 0（例如剛重裝、資料遺失），但 Drive 上已有備份。
/// 這時直接備份會產生一份空備份，並在保留數量上限時擠掉較舊的有效備份，
/// 所以要先提示使用者確認。
///
/// Drive 上還沒有任何備份時，空備份不會取代任何東西，不需要提示。
bool shouldConfirmEmptyBackup({
  required int markerCount,
  required int existingBackupCount,
}) =>
    markerCount == 0 && existingBackupCount > 0;

/// 備份前的行動網路提示，回傳是否繼續備份。
///
/// - 不是行動網路（含偵測失敗）→ 直接繼續，不提示
/// - 行動網路 → 提示一次（[ask]），使用者選「仍要備份」才繼續；
///   選取消或關閉對話框（null）則不備份
Future<bool> confirmCellularBackup({
  required Future<bool> Function() isCellular,
  required Future<bool?> Function() ask,
}) async {
  bool cellular;
  try {
    cellular = await isCellular();
  } catch (_) {
    cellular = false; // 偵測失敗：視為非行動網路
  }
  if (!cellular) return true;
  return await ask() == true;
}
