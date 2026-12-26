import 'package:flutter/material.dart';

import '../services/place_search_service.dart';

class AppLocalizations {
  AppLocalizations(this.locale);
  final Locale locale;

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        AppLocalizations(const Locale('zh', 'TW'));
  }

  static const delegate = _AppLocalizationsDelegate();

  bool get isEn => locale.languageCode == 'en';

  // ── Navigation ────────────────────────────────────────────────────────────
  String get navHome => isEn ? 'Home' : '首頁';
  String get navMarkers => isEn ? 'Markers' : '標記';
  String get navTimeline => isEn ? 'Timeline' : '時間軸';
  String get navMap => isEn ? 'Map' : '地圖';
  String get navSettings => isEn ? 'Settings' : '設定';

  // ── Common ────────────────────────────────────────────────────────────────
  String get cancel => isEn ? 'Cancel' : '取消';
  String get confirm => isEn ? 'Confirm' : '確認';
  String get delete => isEn ? 'Delete' : '刪除';
  String get save => isEn ? 'Save' : '儲存';
  String get retry => isEn ? 'Retry' : '重試';
  String get gotIt => isEn ? 'Got it' : '知道了';

  // ── 共用「⋮」選單（core/widgets/action_menu.dart）─────────────────────────
  String get actionMore => isEn ? 'More actions' : '更多操作';
  String get actionEdit => isEn ? 'Edit' : '編輯';
  String get actionShare => isEn ? 'Share' : '分享';

  // ── 共用刪除確認對話框（core/widgets/delete_confirm_dialog.dart）─────────
  // 標題、按鈕、結尾提醒全 App 統一；內文說明會一併刪除 / 保留的內容
  String get deleteTitleTrip => isEn ? 'Delete trip' : '刪除旅程';
  String get deleteTitleStop => isEn ? 'Delete stop' : '刪除地點';
  String get deleteTitleExpense => isEn ? 'Delete expense' : '刪除花費';
  String get deleteTitleMarker => isEn ? 'Delete marker' : '刪除標記';
  String get deleteTitlePhoto => isEn ? 'Delete photo' : '刪除照片';
  String deleteQuestion(String? name) => name == null || name.isEmpty
      ? (isEn ? 'Delete this item?' : '確定要刪除嗎？')
      : (isEn ? 'Delete "$name"?' : '確定要刪除「$name」嗎？');
  String get deleteEffectTrip => isEn
      ? 'All stops and expenses of this trip will be deleted too. No markers will be deleted.'
      : '會一併刪除此旅程的所有地點與花費，不會刪除任何標記。';
  String get deleteEffectStop => isEn
      ? 'Expenses linked to this stop are kept but will no longer be linked to any stop. No markers will be deleted.'
      : '關聯此地點的花費會保留，但不再關聯任何地點；不會刪除任何標記。';
  String get deleteEffectExpense =>
      isEn ? 'Only this expense will be deleted.' : '只會刪除這一筆花費。';
  String get deleteEffectMarker => isEn
      ? 'Only this marker will be deleted. Trip stops created from it are kept.'
      : '只會刪除這個標記；旅程中來自此標記的地點會保留。';
  String get deleteEffectPhoto => isEn
      ? 'Only this photo will be removed from the marker.'
      : '只會從這個標記移除這張照片。';
  String get deleteIrreversible =>
      isEn ? 'This cannot be undone.' : '此操作無法復原。';
  String get errorPrefix => isEn ? 'Error: ' : '錯誤：';
  String get loadFailed => isEn ? 'Load failed' : '載入失敗';
  String get signIn => isEn ? 'Sign In' : '登入';
  String get signOut => isEn ? 'Sign Out' : '登出';
  String get processing => isEn ? 'Processing...' : '處理中…';

  // ── Home page ─────────────────────────────────────────────────────────────
  String get homeSubtitle => isEn ? 'Record every precious journey' : '記錄每一段珍貴旅程';
  String get homeQuickActions => isEn ? 'Quick Actions' : '快速入口';
  String get homeAddMarker => isEn ? 'Add Marker' : '新增標記';
  String get homeSearchRecords => isEn ? 'Search Records' : '查詢紀錄';
  String get homeOpenMap => isEn ? 'Open Map' : '開啟地圖';
  String get homeStats => isEn ? 'Statistics' : '統計概覽';
  String get homeRecentAdded => isEn ? 'Recently Added' : '最近新增';
  String get homeViewAll => isEn ? 'View All' : '查看全部';
  String get homeNoRecords => isEn ? 'No travel records' : '尚無旅遊紀錄';
  String get homeStartRecord => isEn ? 'Tap "Add Marker" to start recording' : '點擊「新增標記」開始記錄旅程';
  String get homeTotalMarkers => isEn ? 'Travel Footprints' : '旅遊足跡';
  String get homeTotalCountries => isEn ? 'Countries Visited' : '造訪國家';
  String get homeAvgRating => isEn ? 'Average Rating' : '平均評分';
  String get homeTopCategory => isEn ? 'Top Category' : '熱門種類';
  String get footprintDistrib => isEn ? 'Footprint Distribution' : '旅遊足跡分佈';
  String countriesListTitle(int n) => isEn ? 'Countries Visited ($n)' : '造訪國家清單（$n 個）';
  String get ratingDistrib => isEn ? 'Rating Distribution' : '評分分佈';
  String get categoryDistrib => isEn ? 'Category Distribution' : '標記種類分佈';
  String recordCount(int n) => isEn ? '$n records' : '$n 筆';
  // 地圖選點：地點搜尋
  String get placeSearchHint => isEn ? 'Search for a place' : '輸入地點名稱搜尋';
  String get placeSearchNoResult =>
      isEn ? 'No matching places found' : '找不到符合的地點';
  String get placeSearchFailed => isEn
      ? 'Search failed. Check your connection and try again.'
      : '搜尋失敗，請確認網路連線後再試';
  String get placeSearchClear => isEn ? 'Clear' : '清除';

  /// 搜尋次數已達上限（limit 為 0 表示 Google Cloud 端配額已用完）
  String placeSearchQuota(PlaceSearchQuotaExceeded e) {
    if (e.limit == 0) {
      return isEn
          ? 'Search quota for today is used up. Please try again tomorrow.'
          : '今日搜尋額度已用完，請明天再試';
    }
    if (e.daily) {
      return isEn
          ? 'Daily search limit (${e.limit}) reached. Please try again tomorrow.'
          : '今日搜尋次數已達上限（${e.limit} 次），請明天再試';
    }
    return isEn
        ? 'Monthly search limit (${e.limit}) reached. Available again next month.'
        : '本月搜尋次數已達上限（${e.limit} 次），下個月恢復';
  }
  // 統計概覽（新版）
  String get statsUnitRecords => isEn ? 'footprints' : '筆足跡';
  String statsAcrossCountries(int n) =>
      isEn ? 'across $n ${n == 1 ? 'country' : 'countries'}' : '遍及 $n 個國家';
  String get statsOthers => isEn ? 'Others' : '其他';
  String statsShare(int pct) => isEn ? '$pct% of all' : '佔全部 $pct%';
  String statsRatedCount(int n) => isEn ? '$n rated' : '$n 筆評分';
  String get statsEmptyHint => isEn
      ? 'Add your first footprint to see your travel stats'
      : '新增第一筆足跡，這裡就會出現你的旅行統計';

  // ── Marker list page ──────────────────────────────────────────────────────
  String get markerPageTitle => isEn ? 'Travel Markers' : '旅遊地標';
  String get searchHint => isEn ? 'Search marker name...' : '搜尋地標名稱…';
  String get clearSearch => isEn ? 'Clear search' : '清除搜尋';
  String get filterCountry => isEn ? 'Country' : '國家';
  String get filterRating => isEn ? 'Rating' : '評分';
  String get filterDate => isEn ? 'Date' : '日期';
  String get filterCategory => isEn ? 'Category' : '種類';
  String get clearFilters => isEn ? 'Clear Filters' : '清除篩選';
  String get noRecordsYet => isEn ? 'No travel records' : '尚無旅遊紀錄';
  String get startRecording => isEn ? 'Tap below to start recording your travel footprints' : '點擊下方按鈕開始記錄您的旅遊足跡';
  String get addNow => isEn ? 'Add Now' : '立即新增';
  String get addMarker => isEn ? 'Add Marker' : '新增地標';
  String get deleteMarker => isEn ? 'Delete Marker' : '刪除地標';
  String deleteMarkerConfirm(String title) => isEn ? 'Delete "$title"?' : '確定要刪除「$title」嗎？';
  String get filterCountryTitle => isEn ? 'Filter by Country' : '篩選國家';
  String get filterMinRating => isEn ? 'Minimum Rating' : '最低評分';
  String starsAbove(int n) => isEn ? '$n+ stamps' : '$n 枚印章以上';
  String get selectDateRange => isEn ? 'Select Date Range' : '選擇拜訪日期區間';
  String get selectStartDate => isEn ? 'Select Start Date' : '選擇開始日期';
  String get selectEndDate => isEn ? 'Select End Date' : '選擇結束日期';
  String get loadingMarkers => isEn ? 'Loading markers...' : '地標載入中…';
  String get filterCategoryTitle => isEn ? 'Filter by Category' : '篩選種類';
  String filterCountryActive(int n) => isEn ? 'Country ($n)' : '國家（$n）';
  String filterCategoryActive(int n) => isEn ? 'Category ($n)' : '種類（$n）';
  String get swipeToDelete => isEn ? 'Delete' : '刪除';

  // ── Create / Edit marker page ─────────────────────────────────────────────
  String get createMarkerTitle => isEn ? 'Add Marker' : '新增地標';
  String get editMarkerTitle => isEn ? 'Edit Marker' : '編輯地標';
  String get saving => isEn ? 'Saving...' : '儲存中…';
  String get saveMarker => isEn ? 'Save Marker' : '儲存地標';
  String get saveChanges => isEn ? 'Save Changes' : '儲存變更';
  String get basicInfo => isEn ? 'Basic Info' : '基本資訊';
  String get titleField => isEn ? 'Title *' : '標題 *';
  String get titleHint => isEn ? 'e.g. Tokyo Tower' : '例：東京鐵塔';
  String get countryField => isEn ? 'Country *' : '國家 *';
  String get selectCountry => isEn ? 'Select Country' : '請選擇國家';
  String get visitDate => isEn ? 'Visit Date' : '拜訪日期';
  String get selectDate => isEn ? 'Select visit date' : '選擇拜訪日期';
  String get overallRating => isEn ? 'Overall Rating' : '整體評分';
  String get markerCategory => isEn ? 'Category' : '標記種類';
  String get coordinates => isEn ? 'Coordinates' : '座標位置';
  String get latitude => isEn ? 'Latitude *' : '緯度 *';
  String get latHint => isEn ? 'e.g. 25.0330' : '例：25.0330';
  String get longitude => isEn ? 'Longitude *' : '經度 *';
  String get lngHint => isEn ? 'e.g. 121.5654' : '例：121.5654';
  String get pickOnMap => isEn ? 'Pick on Map' : '使用地圖選取座標';
  String get travelNotes => isEn ? 'Travel Notes' : '旅遊心得';
  String get notesHint => isEn ? 'Record your experience, recommendations...' : '記錄這次旅遊的感受、推薦理由…';
  String travelPhotos(int count, int max) => isEn ? 'Photos ($count/$max)' : '旅遊照片（$count/$max）';
  String get fromGallery => isEn ? 'Choose from Gallery' : '從相簿選取';
  String get multipleSelection => isEn ? 'Multiple selection supported' : '可一次選取多張';
  String get takePhoto => isEn ? 'Take Photo' : '拍照';
  String get addPhoto => isEn ? 'Add Photo' : '新增照片';
  String get cover => isEn ? 'Cover' : '封面';
  String maxPhotosReached(int n) => isEn ? 'Max $n photos reached' : '最多只能新增 $n 張照片';
  String onlyAddedFirst(int n) => isEn ? 'Max reached, only added first $n' : '已達上限，僅新增前 $n 張';
  String get markerSaved => isEn ? 'Marker saved!' : '地標已儲存！';
  String get markerUpdated => isEn ? 'Marker updated!' : '地標已更新！';
  String saveFailed(String e) => isEn ? 'Save failed: $e' : '儲存失敗：$e';
  String updateFailed(String e) => isEn ? 'Update failed: $e' : '更新失敗：$e';
  String get titleRequired => isEn ? 'Please enter title' : '請輸入標題';
  String get countryRequired => isEn ? 'Please select country' : '請選擇國家';
  String get dateRequired => isEn ? 'Please select visit date' : '請選擇拜訪日期';
  String get latRequired => isEn ? 'Please enter latitude' : '請輸入緯度';
  String get lngRequired => isEn ? 'Please enter longitude' : '請輸入經度';
  String get formatError => isEn ? 'Invalid format' : '格式錯誤';

  // ── Marker detail page ────────────────────────────────────────────────────
  String get editTooltip => isEn ? 'Edit' : '編輯';
  String get deleteTooltip => isEn ? 'Delete' : '刪除';
  String get countryLabel => isEn ? 'Country' : '國家';
  String get dateLabel => isEn ? 'Date' : '日期';
  String get categoryLabel => isEn ? 'Type' : '種類';
  String get ratingLabel => isEn ? 'Rating' : '評分';
  String get coordsLabel => isEn ? 'Coords' : '座標';
  String get travelNotesSection => isEn ? 'Travel Notes' : '旅遊心得';
  String get noPhotos => isEn ? 'No photos' : '尚無照片';
  String get longPressHint => isEn ? 'Long press to remove photo' : '長按照片可移除';
  String get removePhoto => isEn ? 'Remove Photo' : '移除照片';
  String get removePhotoConfirm => isEn ? 'Remove this photo?' : '確定要移除這張照片嗎？';
  String get remove => isEn ? 'Remove' : '移除';
  String get deleteMarkerTitle => isEn ? 'Delete Marker' : '刪除地標';
  String deleteMarkerContent(String title) =>
      isEn ? 'Delete "$title"?\nThis cannot be undone.' : '確定要刪除「$title」嗎？\n此操作無法復原。';
  String addPhotoCount(int count, int max) => isEn ? 'Add Photo ($count / $max)' : '新增照片（$count / $max）';
  String maxPhotosLabel(int max) => isEn ? 'Max $max photos reached' : '已達照片上限（$max 張）';

  // ── Settings page ─────────────────────────────────────────────────────────
  String get settingsTitle => isEn ? 'Settings' : '設定';
  String get appearance => isEn ? 'Appearance' : '外觀';
  String get themeMode => isEn ? 'Theme Mode' : '主題模式';
  String get themeSystem => isEn ? 'System' : '跟隨系統';
  String get themeLight => isEn ? 'Light' : '淺色';
  String get themeDark => isEn ? 'Dark' : '深色';
  String get themeColorful => isEn ? 'Colorful' : '繽紛';
  String get language => isEn ? 'Language' : '語言';
  String get displayLanguage => isEn ? 'Display Language' : '顯示語言';
  String get dataTools => isEn ? 'Data Tools' : '資料工具';
  String get excelExportImport => isEn ? 'CSV Export / Import' : 'CSV 匯出 / 匯入';
  String get excelSubtitle => isEn ? 'Export markers to .csv or import from file' : '將地標資料匯出為 .csv 或從檔案匯入';
  String get backupRestore => isEn ? 'Backup & Restore' : '備份與還原';
  String get backupRestoreSubtitle => isEn ? 'Backup to Google Drive or restore from backup' : '備份至 Google Drive 或從備份還原';
  String get defaults => isEn ? 'Defaults' : '預設值';
  String get defaultCountryLabel => isEn ? 'Default Country' : '預設國家';
  String get defaultCountrySubtitle => isEn
      ? 'New markers use this country unless auto-detected'
      : '新增地標時將預設使用此國家（自動偵測結果優先）';
  String get notSet => isEn ? 'Not set' : '未設定';
  String get about => isEn ? 'About' : '關於';
  String get versionLabel => isEn ? 'Version' : '版本';
  String get copyrightLabel => isEn ? 'Copyright' : '著作權';
  String get licenses => isEn ? 'Open Source Licenses' : '第三方套件聲明';

  // ── Backup reminder（App 啟動時提醒手動備份）──────────────────────────────────
  String get backupReminderTitle => isEn ? 'Backup Reminder' : '提醒備份';
  String get backupReminderNeverContent => isEn
      ? "You've added or changed travel records but have never backed up. We recommend backing up now to avoid data loss."
      : '你已新增或修改旅遊紀錄，但尚未備份過。建議立即備份以避免資料遺失。';
  String backupReminderDaysContent(int days) => isEn
      ? "You have new or changed data, and it's been $days day${days == 1 ? '' : 's'} since your last backup. We recommend backing up now."
      : '你已有新增或修改的資料，距離上次備份已經 $days 天了。建議立即備份以避免資料遺失。';
  String get backupReminderLater => isEn ? 'Remind Me Later' : '稍後提醒';

  // ── v5 國家名稱整合摘要 ────────────────────────────────────────────────────
  String countryMigrationTitle(int markers) => isEn
      ? 'Country names unified: $markers markers'
      : '已整合國家名稱：共 $markers 筆標記';
  String countryMigrationLine(String from, String to, int count) => isEn
      ? '"$from" → $to: $count'
      : '「$from」→ $to：$count 筆';
  String countryMigrationTrips(int count) => isEn
      ? 'Trips: $count updated'
      : '旅程：$count 筆已整合';
  String get countryMigrationUnrecognizedHeader => isEn
      ? 'These country names could not be recognized and were left unchanged:'
      : '以下國家名稱無法辨識，已保持原樣：';
  String countryMigrationUnrecognizedLine(String name, int count) =>
      isEn ? '$name ($count)' : '$name（$count 筆）';
  String get countryMigrationBlankName => isEn ? '(blank)' : '（空白）';
  String get backupReminderNow => isEn ? 'Backup Now' : '立即備份';

  // ── Last backup status（備份頁上次備份狀態）───────────────────────────────────
  String get lastBackupNever => isEn ? 'Never backed up' : '尚未備份過';
  String lastBackupDaysAgo(int days) => isEn
      ? (days == 0 ? 'Backed up today' : 'Last backup: $days day${days == 1 ? '' : 's'} ago')
      : (days == 0 ? '今天已備份' : '上次備份：$days 天前');

  // ── Backup page ───────────────────────────────────────────────────────────
  String get backupPageTitle => isEn ? 'Backup & Restore' : '備份與還原';
  String get googleDriveBackup => isEn ? 'Google Drive Backup' : 'Google Drive 備份';
  String get signInToUseBackupDesc =>
      isEn ? 'Sign in to Google to backup to Drive,\nrestoreable on any device.' : '登入 Google 帳號以將備份儲存至 Drive，\n可在任何裝置還原您的旅遊資料。';
  String get signInGoogle => isEn ? 'Sign in with Google' : '登入 Google 帳號';
  String get signInFirst => isEn ? 'Please sign in to Google to use backup features' : '請先登入 Google 帳號以使用備份功能';
  String get backupNow => isEn ? 'Backup Now' : '立即備份';
  String get backingUp => isEn ? 'Backing up...' : '備份中…';
  // 載入畫面
  String get splashLoadingText =>
      isEn ? 'Gathering your footprints…' : '正在整理你的足跡…';
  // 地圖載入標記
  String get mapLoadingMarkers => isEn ? 'Loading markers…' : '正在載入標記…';
  // 備份／還原進度對話框
  String get backupProgressTitle =>
      isEn ? 'Backing up your journeys' : '正在備份你的足跡';
  String get restoreProgressTitle =>
      isEn ? 'Restoring your journeys' : '正在還原你的足跡';
  String get progressKeepAppOpen =>
      isEn ? 'Please keep the app open' : '請勿關閉 App';
  String get backupStepPack => isEn ? 'Pack data' : '打包資料';
  String get backupStepUpload => isEn ? 'Upload to cloud' : '上傳到雲端';
  String get backupStepVerify =>
      isEn ? 'Verify & clean up' : '驗證並清理舊備份';
  String backupStepPhotos(int done, int total) =>
      isEn ? 'Photos $done / $total' : '照片 $done / $total';
  String get restoreStepDownload =>
      isEn ? 'Download & verify backup' : '下載並驗證備份';
  String get restoreStepConfirm => isEn ? 'Confirm' : '確認還原內容';
  String get restoreStepApply => isEn ? 'Apply restore' : '套用還原';
  String get cancelBackup => isEn ? 'Cancel backup' : '取消備份';
  String get cancelRestore => isEn ? 'Cancel restore' : '取消還原';
  String get cancelling => isEn ? 'Cancelling…' : '正在取消…';
  String get backupCancelled => isEn
      ? 'Backup cancelled. Nothing was uploaded and your data is unchanged.'
      : '已取消備份，沒有上傳任何檔案，本機資料不受影響';
  String get restoreCancelled => isEn
      ? 'Restore cancelled. Your data is unchanged.'
      : '已取消還原，本機資料不受影響';
  String get backupHistory => isEn ? 'Backup History' : '備份歷史';
  String get noBackupRecords => isEn ? 'No backup records' : '尚無備份紀錄';
  String get createFirstBackup => isEn ? 'Tap "Backup Now" to create your first backup' : '點擊「立即備份」建立第一份備份';
  String get deleteBackup => isEn ? 'Delete Backup' : '刪除備份';
  String deleteBackupConfirm(String name) =>
      isEn ? 'Delete "$name"? This cannot be undone.' : '確定刪除「$name」？此操作無法復原。';
  String get confirmRestore => isEn ? 'Confirm Restore' : '確認還原';
  String restoreConfirm(String name) =>
      isEn ? 'Overwrite all data with "$name".\nThis cannot be undone. Continue?' : '將以「$name」覆蓋目前所有資料。\n此操作無法復原，確定繼續嗎？';
  String get confirmRestoreBtn => isEn ? 'Restore' : '確認還原';
  String backupDone(String name) => isEn ? 'Backup complete: $name' : '備份完成：$name';
  String backupDoneWithPath(String name, String path) =>
      isEn ? 'Saved to $path\nUploaded to Google Drive: $name'
           : '已儲存至 $path\n並同步至 Google Drive：$name';
  // ── 安全還原 ──────────────────────────────────────────────────────────────
  String restoreBackupContents(int markers, int trips) => isEn
      ? 'Backup: $markers markers, $trips trips'
      : '備份內容：$markers 筆標記、$trips 趟旅程';
  String restoreCurrentContents(int markers, int trips) => isEn
      ? 'Current: $markers markers, $trips trips'
      : '目前資料：$markers 筆標記、$trips 趟旅程';
  String get restoreFewerMarkersWarning =>
      isEn ? 'The backup has fewer markers than you have now' : '備份的標記比目前少';
  String get restoreReplaceExplanation => isEn
      ? 'Restoring replaces all current data with the backup. Data that exists now but not in the backup will not be kept. A safety copy is saved automatically before restoring.'
      : '還原會以備份取代目前的全部資料。目前有、但備份沒有的資料將不會保留。還原前會自動保留一份保險副本。';
  String restoreSuccessCount(int markers) => isEn
      ? 'Restore successful: $markers markers restored'
      : '還原成功！已還原 $markers 筆標記';
  String restoreMissingPhotos(int count) => isEn
      ? '$count photo files are not in the backup'
      : '有 $count 張照片檔案不在備份中';
  String get restoreRejectDatabaseMissing =>
      isEn ? 'No database found in the backup' : '備份檔中找不到資料庫';
  String get restoreRejectNewerVersion => isEn
      ? 'This backup is from a newer version. Please update the app first.'
      : '此備份來自較新版本，請先更新 App';
  String get restoreRejectIntegrity => isEn
      ? 'The backup database is corrupted and cannot be restored'
      : '備份資料庫已損毀，無法還原';
  String get restoreRejectNotTravelMark =>
      isEn ? 'This is not a valid TravelMark backup' : '這不是有效的 TravelMark 備份';
  String get restoreRejectUnsafePath => isEn
      ? 'The backup contains unsafe file paths and was rejected'
      : '備份檔包含不安全的檔案路徑，已拒絕還原';
  // ── 還原 / 刪除失敗的友善訊息（不含例外文字與網址）────────────────────────
  String get restoreFailedRolledBackSafe => isEn
      ? 'Restore failed. Your previous data has been restored.'
      : '還原失敗，已回復到還原前的資料。';
  String get restoreIncomplete => isEn
      ? 'Restore did not complete. Please try again. If your data looks wrong, restore this backup again.'
      : '還原未完成，請再試一次。如果資料顯示異常，請重新還原這份備份。';
  String get restorePrepareFailed => isEn
      ? 'Unable to read this backup. Please try again later. Your current data has not changed.'
      : '無法讀取這份備份，請稍後再試。目前的資料沒有變更。';
  String get restoreFailedGeneric =>
      isEn ? 'Restore failed. Please try again later.' : '還原失敗，請稍後再試。';

  String get backupDatabaseMissing =>
      isEn ? 'Database not found. Unable to back up.' : '找不到資料庫，無法備份';
  // 上傳重試用完或驗證失敗：不顯示原始例外與網址
  String get backupUploadFailed => isEn
      ? 'Backup upload failed. Please check your connection and try again. '
          'The backup file is saved in Downloads and can be uploaded manually.'
      : '備份上傳失敗，請確認網路後重試。備份檔已保存在 Downloads，可手動上傳。';
  // 上傳前（例如查詢資料夾）就因網路失敗：此時尚未產生備份檔
  String get backupNetworkFailed => isEn
      ? 'Unable to reach Google Drive. Please check your connection and try again.'
      : '無法連線到 Google Drive，請確認網路後重試。';
  String get cellularBackupTitle => isEn ? 'Using Mobile Data' : '目前使用行動網路';
  String get cellularBackupContent => isEn
      ? 'You are on mobile data and the backup file may be large. '
          'Wi-Fi is recommended. Back up anyway?'
      : '目前使用行動網路，備份檔較大，建議連上 Wi-Fi。仍要備份嗎？';
  String get emptyBackupConfirmTitle => isEn ? 'No Markers' : '沒有任何標記';
  String get emptyBackupConfirmContent => isEn
      ? 'You currently have no markers. Back up anyway?\nThis backup may replace an older backup.'
      : '目前沒有任何標記，確定要備份嗎？\n此備份可能取代較舊的備份';
  String get emptyBackupConfirmBtn => isEn ? 'Back Up Anyway' : '仍要備份';
  String get deleteFailed => isEn ? 'Delete failed, please try again' : '刪除失敗，請重試';
  String get restoreSuccess => isEn ? 'Restore successful! All marker data updated' : '還原成功！所有地標資料已更新';
  String get signInCancelled => isEn ? 'Google sign-in cancelled or failed, please try again' : 'Google 登入取消或失敗，請重試';

  // ── CSV page ──────────────────────────────────────────────────────────────
  String get excelPageTitle => isEn ? 'CSV Export / Import' : 'CSV 匯出 / 匯入';
  String get excelFormatInfo => isEn ? 'CSV Format Info' : 'CSV 格式說明';
  String get excelFormatContent => isEn
      ? 'Supported: .csv (UTF-8)\n'
          'Export columns: ID, Title, Country, Date, Latitude, Longitude, Rating, Notes, Photo Count, Category\n'
          'Required for import: Title, Country, Latitude, Longitude, Rating (1–5)\n'
          'Date format: yyyy-MM-dd (e.g. 2024-04-15)\n'
          'Photo paths not exported; cross-device paths are invalid'
      : '支援格式：.csv（UTF-8）\n'
          '匯出欄位：ID、標題、國家、建立日期、緯度、經度、評分、心得內容、照片數量、種類\n'
          '匯入必填：標題、國家、緯度、經度、評分（1–5）\n'
          '日期格式：yyyy-MM-dd（例：2024-04-15）\n'
          '照片路徑不匯出，跨裝置路徑無效';
  String get exportSection => isEn ? 'Export' : '匯出';
  String get exportButton => isEn ? 'Export as CSV (.csv)' : '匯出為 CSV（.csv）';
  String get importSection => isEn ? 'Import' : '匯入';
  String get importButton => isEn ? 'Select .csv file to import' : '選取 .csv 檔案並匯入';
  String get importComplete => isEn ? 'Import Complete' : '匯入完成';
  String get importSuccess => isEn ? 'Imported successfully' : '成功匯入';
  String get importSkipped => isEn ? 'Skipped (empty rows)' : '跳過（空白列）';
  String get importValidationFailed => isEn ? 'Validation failed' : '驗證失敗';
  String get noneLabel => isEn ? 'None' : '無';
  String importFailedCount(int n) => isEn ? 'Validation failed ($n)' : '驗證失敗（$n 筆）';
  String get cannotGetFilePath => isEn ? 'Cannot get file path, please try again' : '無法取得檔案路徑，請重試';
  String get csvOnlyError => isEn ? 'Please select a .csv file' : '請選取 .csv 格式的檔案';
  String savedTo(String path) => isEn ? 'Saved to $path' : '已儲存至 $path';
  String unknownError(int row) => isEn ? 'Row $row: Unknown error' : '第 $row 列：未知錯誤';

  // ── Map page ──────────────────────────────────────────────────────────────
  String get mapPageTitle => isEn ? 'Map Overview' : '地圖總覽';
  String get mapViewDetail => isEn ? 'View details' : '查看詳情';
  // 地圖標記樣式（設定頁）
  String get mapMarkerStyleTitle => isEn ? 'Map marker style' : '地圖標記樣式';
  String get mapMarkerStyleStandard => isEn ? 'Standard' : '標準（預設）';
  String get mapMarkerStylePin => isEn ? 'Pushpin' : '圖釘';
  String get mapMarkerStyleScroll => isEn ? 'Scroll' : '橫向卷軸';
  String get mapMarkerStyleHint => isEn
      ? 'Tap a card to preview its animation. Applies to the map overview.'
      : '點選項卡可預覽動畫；套用在「地圖總覽」。';
  String get locationPermission => isEn ? 'Location Permission Required' : '需要位置權限';
  String get locationPermissionContent =>
      isEn ? 'Location is disabled. Please go to system settings to enable location access.' : '定位功能已被關閉，請前往系統設定開啟位置存取權限。';
  String get goToSettings => isEn ? 'Go to Settings' : '前往設定';
  String get mapFilterTooltip => isEn ? 'Filter markers' : '篩選顯示標記';
  String get mapFilterTitle => isEn ? 'Filter Options' : '篩選顯示條件';
  String get mapCountryMultiSelect => isEn ? 'Country (multi-select)' : '國家（可多選）';
  String mapCountriesCount(int n) => isEn ? '$n countries' : '$n 個國家';
  String mapFilterActive(String s) => isEn ? 'Filtered: $s' : '篩選中：$s';
  String get resetFilter => isEn ? 'Reset' : '重置';
  String get applyFilter => isEn ? 'Apply Filter' : '套用篩選';
  String get goToCapital => isEn ? 'Go to Capital' : '前往首都';
  String get selectCountryCapital => isEn ? 'Select a country to navigate' : '選擇國家前往首都';

  // ── Rating labels ─────────────────────────────────────────────────────────
  List<String> get ratingLabels => isEn
      ? ['Poor', 'Fair', 'Good', 'Recommend', 'Must Visit!']
      : ['很差', '普通', '不錯', '推薦', '必去！'];
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      ['zh', 'en'].contains(locale.languageCode);

  @override
  Future<AppLocalizations> load(Locale locale) async =>
      AppLocalizations(locale);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}
