import '../../../core/l10n/app_localizations.dart';
import '../domain/entities/trip_status.dart';

// ── 旅程規劃畫面的文字（中 / 英）────────────────────────────────────────────
//
// 以 extension 掛在既有的 AppLocalizations 上，沿用相同的 isEn 寫法，
// 不需要修改 core 的語系檔。

extension TripL10n on AppLocalizations {
  // ── 共用 ────────────────────────────────────────────────────────────────
  String get tripPlanning => isEn ? 'Trip Planning' : '旅程規劃';
  String get tripDateUnset => isEn ? 'Date not set' : '日期未設定';
  String get tripNotFound => isEn ? 'This trip no longer exists' : '這趟旅程已不存在';
  String tripStopCount(int n) => isEn ? '$n stops' : '$n 個地點';

  String tripStatusLabel(TripStatus s) => switch (s) {
        TripStatus.planning => isEn ? 'Planning' : '規劃中',
        TripStatus.ongoing => isEn ? 'Ongoing' : '進行中',
        TripStatus.done => isEn ? 'Done' : '已完成',
      };

  // ── 列表 ────────────────────────────────────────────────────────────────
  String get tripNew => isEn ? 'New Trip' : '新增旅程';
  String get tripEmptyTitle =>
      isEn ? 'Plan your next trip' : '規劃你的下一趟旅程';
  String get tripEmptyDescription => isEn
      ? 'Create a trip and arrange where to go each day.'
      : '建立一趟旅程，安排每天要去的地方。';
  String get tripDelete => isEn ? 'Delete Trip' : '刪除旅程';
  String tripDeleteConfirm(String name) => isEn
      ? 'Delete trip "$name"? Only this trip\'s plans and expenses will be deleted. No markers will be deleted.'
      : '刪除旅程「$name」？只會刪除此旅程的計畫與花費，不會刪除任何標記。';
  String get tripDeleteFailed =>
      isEn ? 'Failed to delete trip' : '刪除旅程失敗';
  String get tripDeleted => isEn ? 'Trip deleted' : '已刪除旅程';
  String get tripMoreActions => isEn ? 'More' : '更多';
  String get tripMenuEdit => isEn ? 'Edit' : '編輯';

  // ── 表單 ────────────────────────────────────────────────────────────────
  String get tripEdit => isEn ? 'Edit Trip' : '編輯旅程';
  String get tripName => isEn ? 'Trip name' : '旅程名稱';
  String get tripNameRequired =>
      isEn ? 'Please enter a trip name' : '請輸入旅程名稱';
  String get tripCountry => isEn ? 'Country (optional)' : '國家（選填）';
  String get tripCountryNone => isEn ? 'Not specified' : '不指定';
  String get tripDates => isEn ? 'Dates' : '旅程日期';
  String get tripDatesRequired =>
      isEn ? 'Please select the trip dates' : '請選擇旅程日期';
  String get tripDatesInvalid => isEn
      ? 'End date cannot be earlier than start date'
      : '結束日期不可早於開始日期';
  String get tripBudget => isEn ? 'Total budget (optional)' : '總預算（選填）';
  String get tripBudgetInvalid =>
      isEn ? 'Please enter a number' : '請輸入數字';
  String get tripBudgetNegative =>
      isEn ? 'Budget cannot be negative' : '預算不可為負數';
  String get tripCurrency => isEn ? 'Currency' : '幣別';
  String get tripStatus => isEn ? 'Status' : '狀態';
  String get tripNote => isEn ? 'Note' : '備註';
  String tripShrinkBlocked(int dayNumber, int count) => isEn
      ? 'Day $dayNumber already has $count stops. Move or delete them before shortening the dates.'
      : '第 $dayNumber 天已有 $count 個地點，請先移動或刪除後再縮短日期';
  String tripDayCount(int n) => isEn ? '$n days' : '共 $n 天';

  // ── 詳情 ────────────────────────────────────────────────────────────────
  String tripDayTab(int dayNumber) => 'Day $dayNumber';
  String get tripDayEmpty =>
      isEn ? 'Nothing planned for this day yet' : '這一天還沒有行程';
  String get tripBudgetNotSet => isEn ? 'No budget' : '未設定預算';
  String get tripAddFromMap => isEn ? 'Add from map' : '從地圖新增';
  String get tripPickMarkers => isEn ? 'Pick markers' : '選已有標記';
  String get tripFromMarker => isEn ? 'From marker' : '來自標記';
  String get tripReorderFailed => isEn ? 'Failed to reorder' : '排序失敗';

  String stopStatusLabel(StopStatus s) => switch (s) {
        StopStatus.pending => isEn ? 'To visit' : '待前往',
        StopStatus.arrived => isEn ? 'Arrived' : '已到達',
        StopStatus.skipped => isEn ? 'Skipped' : '略過',
      };

  // ── 到達狀態 ────────────────────────────────────────────────────────────
  String get stopStatusChange => isEn ? 'Change status' : '變更狀態';
  String get stopStatusArrivedManual =>
      isEn ? 'Arrived (manual)' : '已到達（手動）';
  String get arrivalSourceAuto => isEn ? 'Auto' : '自動';
  String get arrivalSourceManual => isEn ? 'Manual' : '手動';
  String get stopMarkerDeleted => isEn ? 'Marker deleted' : '標記已刪除';
  String get stopStatusChangeFailed =>
      isEn ? 'Failed to change status' : '變更狀態失敗';
  String arrivalAutoMarked(String stopName, int meters) => isEn
      ? 'Marked "$stopName" as arrived (about $meters m away)'
      : '已將「$stopName」設為已到達（距離約 $meters 公尺）';
  String get arrivalUndo => isEn ? 'Undo' : '撤銷';
  String get arrivalUndone =>
      isEn ? 'Arrival undone' : '已撤銷到達判定';
  String get arrivalUndoSkipped => isEn
      ? 'The stop was changed afterwards, so nothing was undone'
      : '地點狀態已被變更，未撤銷';

  // ── 重新比對標記 ────────────────────────────────────────────────────────
  String get rematchMenu => isEn ? 'Re-match markers' : '重新比對標記';
  String get rematchTitle =>
      isEn ? 'Mark these stops as arrived?' : '將以下地點設為已到達？';
  String get rematchNone =>
      isEn ? 'No markers to match' : '沒有可比對的標記';
  String rematchConfirm(int n) => isEn ? 'Apply $n' : '套用 $n 筆';
  String rematchApplied(int n) =>
      isEn ? 'Marked $n stops as arrived' : '已將 $n 個地點設為已到達';
  String get rematchFailed => isEn ? 'Re-match failed' : '重新比對失敗';
  String rematchDistance(int meters) => isEn ? '$meters m' : '$meters 公尺';
  String get rematchGraceTag => isEn ? ' (grace day)' : '（寬限日）';

  // ── 設定頁：旅程 ────────────────────────────────────────────────────────
  String get settingsTripSection => isEn ? 'Trips' : '旅程';
  String get settingsAutoArrival =>
      isEn ? 'Auto-detect arrival' : '自動判定到達';
  String get settingsAutoArrivalSubtitle => isEn
      ? 'When you add a marker near a planned stop, mark the stop as arrived'
      : '新增標記時，若在計畫地點附近，自動將該地點設為已到達';
  String get settingsArrivalDistance => isEn ? 'Detection distance' : '判定距離';
  String settingsArrivalMeters(int m) => isEn ? '$m m' : '$m 公尺';

  // ── 從已有標記挑選 ──────────────────────────────────────────────────────
  String get pickMarkersTitle => isEn ? 'Pick from markers' : '從已有標記挑選';
  String get pickMarkersSearch => isEn ? 'Search by title' : '搜尋標題';
  String get pickMarkersAllCountries => isEn ? 'All countries' : '全部國家';
  String get pickMarkersAlreadyAdded => isEn ? 'Added' : '已加入';
  String get pickMarkersEmpty => isEn ? 'No markers yet' : '還沒有任何標記';
  String get pickMarkersNoMatch =>
      isEn ? 'No markers match the filter' : '沒有符合條件的標記';
  String get pickMarkersAllCategories => isEn ? 'All' : '全部';
  String get pickMarkersClearFilters => isEn ? 'Clear filters' : '清除篩選';
  String pickMarkersMatchCount(int n) => isEn ? '$n matches' : '符合 $n 筆';
  String pickMarkersConfirm(int n) => isEn ? 'Add $n stops' : '加入 $n 個地點';
  String pickMarkersTarget(int dayNumber) =>
      isEn ? 'Adding to Day $dayNumber' : '加入到 Day $dayNumber';
  String pickMarkersAdded(int added, int skipped) => skipped == 0
      ? (isEn ? 'Added $added stops' : '已加入 $added 個地點')
      : (isEn
          ? 'Added $added stops ($skipped already existed and were skipped)'
          : '已加入 $added 個地點（略過 $skipped 個已存在）');
  String get pickMarkersAllSkipped => isEn
      ? 'All selected markers are already in this trip'
      : '所選標記都已在此旅程中';

  // ── 地點編輯 ────────────────────────────────────────────────────────────
  String get stopNew => isEn ? 'New Stop' : '新增地點';
  String get stopEdit => isEn ? 'Edit Stop' : '編輯地點';
  String get stopName => isEn ? 'Stop name' : '地點名稱';
  String get stopNameRequired =>
      isEn ? 'Please enter a stop name' : '請輸入地點名稱';
  String get stopDay => isEn ? 'Day' : '所在 Day';
  String get stopTime => isEn ? 'Planned time (optional)' : '預計時間（選填）';
  String get stopTimeNone => isEn ? 'Not set' : '未設定';
  String get stopCategory => isEn ? 'Category' : '種類';
  String get stopCategoryNone => isEn ? 'Not specified' : '不指定';
  String get stopBudget => isEn ? 'Budget (optional)' : '預算（選填）';
  String get stopNote => isEn ? 'Note' : '備註';
  String get stopLocation => isEn ? 'Location' : '座標';
  String get stopLocationHint =>
      isEn ? 'Tap to pick again on the map' : '點擊可重新在地圖上選點';
  String stopDetectedCountry(String country) => isEn
      ? 'Detected country: $country (for reference only, not saved)'
      : '偵測到的國家：$country（僅供參考，不會寫入）';
  String get stopStatusReadOnly => isEn
      ? 'Change the status from the status label in the stop list'
      : '可在地點列表點狀態標籤變更';
  String get stopDelete => isEn ? 'Delete Stop' : '刪除地點';
  String get stopDeleteConfirm => isEn
      ? 'Delete this stop? No markers will be deleted.'
      : '刪除此地點？不會刪除任何標記。';
  String get stopNotFound =>
      isEn ? 'This stop no longer exists' : '這個地點已不存在';
}
