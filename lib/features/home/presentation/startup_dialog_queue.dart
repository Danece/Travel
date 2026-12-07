import '../../../core/services/preferences_service.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 啟動對話框佇列：每次啟動最多顯示一個
// ══════════════════════════════════════════════════════════════════════════════
//
// 優先順序：國家整合摘要 → 旅程狀態提示 → 備份提醒。
// 每個項目的 tryShow 先自行檢查條件：不成立回傳 false（不顯示），
// 成立則顯示對話框、等使用者關閉後回傳 true。佇列在第一個回傳 true 的項目停下，
// 所以兩個對話框不會同時（或接連）出現。
//
// 輪替：記錄本次顯示的種類；下次啟動從「它的下一種」開始檢查（到尾端再回到開頭）。
// 這樣三個條件同時成立時，會依序在三次啟動各顯示一個，
// 不會因為使用者一直按「稍後」而讓後面的提醒永遠輪不到。

enum StartupDialogKind { countryMigration, tripStatus, backupReminder }

class StartupDialogEntry {
  const StartupDialogEntry(this.kind, this.tryShow);

  final StartupDialogKind kind;

  /// 條件成立時顯示並回傳 true；不成立回傳 false
  final Future<bool> Function() tryShow;
}

/// 依輪替後的順序檢查 [entries]（須依優先順序傳入），顯示第一個條件成立的對話框。
/// 回傳實際顯示的種類；都不成立時回傳 null。單一項目拋出例外時略過該項目。
Future<StartupDialogKind?> runStartupDialogQueue(
  List<StartupDialogEntry> entries, {
  PreferencesService? prefs,
}) async {
  final p = prefs ?? PreferencesService.instance;
  final last = await p.getLastStartupDialog();
  final lastIndex = entries.indexWhere((e) => e.kind.name == last);
  // 從上次顯示的下一個開始；沒有紀錄時從第一個（最高優先）開始
  final start = lastIndex < 0 ? 0 : (lastIndex + 1) % entries.length;

  for (var i = 0; i < entries.length; i++) {
    final entry = entries[(start + i) % entries.length];
    bool shown;
    try {
      shown = await entry.tryShow();
    } catch (_) {
      shown = false; // 單一提醒出錯不影響其他提醒
    }
    if (shown) {
      await p.setLastStartupDialog(entry.kind.name);
      return entry.kind;
    }
  }
  return null;
}
