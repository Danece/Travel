import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ── PreferencesService ────────────────────────────────────────────────────────
//
// 封裝 SharedPreferences 的讀寫，對外提供強型別的 get / set 方法。
// 採用單例模式，確保整個 App 共用同一個 SharedPreferences 實例。
//
// 管理的鍵值：
//   settings_theme_mode          → ThemeMode（int index）
//   settings_locale              → String（例：'zh-TW'）
//   settings_default_country     → String（countryNameMap 英文鍵；空字串表示未設定）
//   backup_last_backup_at        → String（ISO8601，上次成功備份時間；null 表示從未備份）
//   backup_has_unbacked_changes  → bool（是否有新增/修改但尚未備份的資料）
//   db_country_migration_v5_summary → String（v5 國家名稱遷移摘要 JSON；首頁顯示後清除）
//   trip_auto_arrival_enabled    → bool（新增標記時自動判定到達；預設 true）
//   trip_arrival_threshold_meters → int（判定距離 50/100/150/300/500；預設 150）
//   trip_status_prompt_dismissed_ids → List<String>（已選「不再提醒」的旅程 id）
//   startup_dialog_last_shown    → String（上次啟動顯示的對話框種類，佇列輪替用）
//   expense_last_trip_id         → String（最近一次記帳的旅程 id；首頁「記一筆」預設選取用）

class PreferencesService {
  PreferencesService._();

  /// 全域單例
  static final PreferencesService instance = PreferencesService._();

  // ── SharedPreferences 鍵名常數 ─────────────────────────────────────────────

  static const _keyThemeMode = 'settings_theme_mode';
  static const _keyLocale = 'settings_locale';
  static const _keyColorVariant = 'settings_color_variant';
  static const _keyDefaultCountry = 'settings_default_country';
  static const _keyLastBackupAt = 'backup_last_backup_at';
  static const _keyHasUnbackedChanges = 'backup_has_unbacked_changes';
  static const _keyCountryMigrationSummary = 'db_country_migration_v5_summary';
  static const _keyAutoArrivalEnabled = 'trip_auto_arrival_enabled';
  static const _keyArrivalThreshold = 'trip_arrival_threshold_meters';
  static const _keyTripPromptDismissed = 'trip_status_prompt_dismissed_ids';
  static const _keyLastStartupDialog = 'startup_dialog_last_shown';
  static const _keyLastExpenseTripId = 'expense_last_trip_id';

  // ── 取得快取的 SharedPreferences 實例 ─────────────────────────────────────

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  // ══════════════════════════════════════════════════════════════════════════
  // ThemeMode
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取使用者選擇的主題模式；預設為 [ThemeMode.system]
  Future<ThemeMode> getThemeMode() async {
    final prefs = await _prefs;
    final index = prefs.getInt(_keyThemeMode) ?? ThemeMode.system.index;
    // 防止 index 超出範圍（例如將來 ThemeMode 新增值）
    return ThemeMode.values[index.clamp(0, ThemeMode.values.length - 1)];
  }

  /// 儲存主題模式
  Future<void> setThemeMode(ThemeMode mode) async {
    final prefs = await _prefs;
    await prefs.setInt(_keyThemeMode, mode.index);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 語系 Locale
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取 locale 代碼；預設 'zh-TW'
  Future<String> getLocale() async {
    final prefs = await _prefs;
    return prefs.getString(_keyLocale) ?? 'zh-TW';
  }

  /// 儲存 locale 代碼
  Future<void> setLocale(String locale) async {
    final prefs = await _prefs;
    await prefs.setString(_keyLocale, locale);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 色彩方案 colorVariant
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取色彩方案代碼；預設 'default'，可用值：'default' | 'colorful'
  Future<String> getColorVariant() async {
    final prefs = await _prefs;
    return prefs.getString(_keyColorVariant) ?? 'default';
  }

  /// 儲存色彩方案代碼
  Future<void> setColorVariant(String variant) async {
    final prefs = await _prefs;
    await prefs.setString(_keyColorVariant, variant);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 預設國家 defaultCountry
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取預設國家（countryNameMap 英文鍵）；預設空字串表示未設定
  Future<String> getDefaultCountry() async {
    final prefs = await _prefs;
    return prefs.getString(_keyDefaultCountry) ?? '';
  }

  /// 儲存預設國家
  Future<void> setDefaultCountry(String country) async {
    final prefs = await _prefs;
    await prefs.setString(_keyDefaultCountry, country);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 最近記帳的旅程 lastExpenseTripId
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取最近一次記帳的旅程 id；沒有記錄時回傳 null。
  /// 旅程可能已被刪除或已結束，由呼叫端判斷是否沿用。
  Future<String?> getLastExpenseTripId() async {
    final prefs = await _prefs;
    return prefs.getString(_keyLastExpenseTripId);
  }

  /// 記錄最近一次記帳的旅程 id
  Future<void> setLastExpenseTripId(String tripId) async {
    final prefs = await _prefs;
    await prefs.setString(_keyLastExpenseTripId, tripId);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 上次備份時間 lastBackupAt
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取上次成功備份的時間；從未備份過時回傳 null
  Future<DateTime?> getLastBackupAt() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyLastBackupAt);
    if (raw == null) return null;
    return DateTime.tryParse(raw);
  }

  /// 儲存上次成功備份的時間
  Future<void> setLastBackupAt(DateTime time) async {
    final prefs = await _prefs;
    await prefs.setString(_keyLastBackupAt, time.toIso8601String());
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 是否有尚未備份的新增/修改資料 hasUnbackedChanges
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取是否有新增/修改但尚未備份的資料；預設 false
  Future<bool> getHasUnbackedChanges() async {
    final prefs = await _prefs;
    return prefs.getBool(_keyHasUnbackedChanges) ?? false;
  }

  /// 標記／清除「有尚未備份的資料」狀態
  Future<void> setHasUnbackedChanges(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_keyHasUnbackedChanges, value);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // v5 國家名稱遷移摘要（一次性；首頁顯示後清除）
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取尚未顯示的遷移摘要（JSON 字串）；沒有時為 null
  Future<String?> getCountryMigrationSummary() async {
    final prefs = await _prefs;
    return prefs.getString(_keyCountryMigrationSummary);
  }

  /// 寫入遷移摘要（後一次遷移會取代尚未顯示的前一次）
  Future<void> setCountryMigrationSummary(String json) async {
    final prefs = await _prefs;
    await prefs.setString(_keyCountryMigrationSummary, json);
  }

  /// 使用者按「知道了」後清除，之後不再顯示
  Future<void> clearCountryMigrationSummary() async {
    final prefs = await _prefs;
    await prefs.remove(_keyCountryMigrationSummary);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 旅程：自動判定到達
  // ══════════════════════════════════════════════════════════════════════════

  /// 判定距離可選值（公尺）
  static const arrivalThresholdOptions = [50, 100, 150, 300, 500];

  /// 判定距離預設值（公尺）
  static const defaultArrivalThreshold = 150;

  // ══════════════════════════════════════════════════════════════════════════
  // 旅程狀態提示：「不再提醒此旅程」
  // ══════════════════════════════════════════════════════════════════════════

  /// 已選「不再提醒」的旅程 id
  Future<Set<String>> getTripPromptDismissedIds() async {
    final prefs = await _prefs;
    return (prefs.getStringList(_keyTripPromptDismissed) ?? const []).toSet();
  }

  /// 把旅程加入「不再提醒」
  Future<void> addTripPromptDismissed(String tripId) async {
    final prefs = await _prefs;
    final ids = (prefs.getStringList(_keyTripPromptDismissed) ?? const [])
        .toSet()
      ..add(tripId);
    await prefs.setStringList(_keyTripPromptDismissed, ids.toList()..sort());
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 啟動對話框佇列：上次啟動顯示的是哪一種（下次從它的下一種開始輪）
  // ══════════════════════════════════════════════════════════════════════════

  Future<String?> getLastStartupDialog() async {
    final prefs = await _prefs;
    return prefs.getString(_keyLastStartupDialog);
  }

  Future<void> setLastStartupDialog(String kind) async {
    final prefs = await _prefs;
    await prefs.setString(_keyLastStartupDialog, kind);
  }

  /// 新增標記時是否自動判定到達；預設開啟
  Future<bool> getAutoArrivalEnabled() async {
    final prefs = await _prefs;
    return prefs.getBool(_keyAutoArrivalEnabled) ?? true;
  }

  Future<void> setAutoArrivalEnabled(bool value) async {
    final prefs = await _prefs;
    await prefs.setBool(_keyAutoArrivalEnabled, value);
  }

  /// 判定距離（公尺）；未設定或不在可選值內時回傳預設 150
  Future<int> getArrivalThresholdMeters() async {
    final prefs = await _prefs;
    final v = prefs.getInt(_keyArrivalThreshold);
    return arrivalThresholdOptions.contains(v) ? v! : defaultArrivalThreshold;
  }

  /// 儲存判定距離；不在可選值內時拋出 ArgumentError
  Future<void> setArrivalThresholdMeters(int meters) async {
    if (!arrivalThresholdOptions.contains(meters)) {
      throw ArgumentError.value(meters, 'meters', '判定距離只能是 $arrivalThresholdOptions');
    }
    final prefs = await _prefs;
    await prefs.setInt(_keyArrivalThreshold, meters);
  }
}
