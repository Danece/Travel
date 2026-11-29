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
  String get tripComingNextBatch => isEn ? 'Coming soon' : '下一批提供';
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
  String get tripStopEditComingSoon =>
      isEn ? 'Editing will be available in the next batch' : '編輯功能下一批提供';
  String get tripAddFromMap => isEn ? 'Add from map' : '從地圖新增';
  String get tripPickMarkers => isEn ? 'Pick markers' : '選已有標記';
  String get tripNoTime => '--:--';
}
