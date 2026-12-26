import '../../../core/l10n/app_localizations.dart';
import '../domain/entities/expense_category.dart';
import '../domain/entities/trip_status.dart';
import '../domain/services/trip_money.dart';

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
      ? 'Tap "New Trip" to create a trip and arrange where to go each day.'
      : '點右下「新增旅程」，安排每天要去的地方。';
  // 分頁：旅程規劃（規劃中）/ 旅程紀錄（進行中、已完成）
  String get tripListTitle => isEn ? 'Trips' : '旅程';
  String get tripTabPlanning => isEn ? 'Planning' : '旅程規劃';
  String get tripTabRecords => isEn ? 'Records' : '旅程紀錄';
  String get tripRecordsEmptyTitle =>
      isEn ? 'No trip records yet' : '還沒有旅程紀錄';
  String get tripRecordsEmptyDescription => isEn
      ? 'Trips appear here once they are ongoing or done.'
      : '旅程狀態改為進行中或已完成後，會出現在這裡。';
  // 規劃卡片：倒數與準備度
  String tripCountdown(int? days) => switch (days) {
        null => isEn ? 'Date not set' : '尚未設定日期',
        0 => isEn ? 'Departs today' : '今天出發',
        1 => isEn ? 'Departs tomorrow' : '明天出發',
        final n when n > 1 => isEn ? '$n days to go' : '還有 $n 天出發',
        final n => isEn
            ? 'Departure date passed ${-n} days ago'
            : '已過出發日 ${-n} 天',
      };
  String tripReadinessLabel(int planned, int total) =>
      isEn ? '$planned/$total days planned' : '已安排 $planned/$total 天';
  // 旅程紀錄卡片：到達進度
  String tripArrivedCount(int arrived, int total) => isEn
      ? '$arrived/$total stops reached'
      : '已到達 $arrived/$total 個地點';
  String get tripBackHome => isEn ? 'Back to home' : '回到首頁';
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
  // 旅程詳情唯一的新增入口：浮動按鈕「新增」與其選單
  String get tripAddMenu => isEn ? 'Add' : '新增';
  String get tripAddStopFromMap =>
      isEn ? 'Add stop from map' : '從地圖新增地點';
  String get tripAddStopFromMarkers =>
      isEn ? 'Pick from markers' : '從標記挑選';
  // 地點「⋮」選單的「變更狀態」（唯一的狀態切換入口）
  String get stopChangeStatus => isEn ? 'Change status' : '變更狀態';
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

  // ── 記帳 ────────────────────────────────────────────────────────────────
  String get expenseAdd => isEn ? 'Add expense' : '記一筆';
  String tripDayProgress(int day, int total) => isEn
      ? (day <= 0
          ? 'Not started · $total days'
          : day > total
              ? 'Past end date · $total days'
              : 'Day $day of $total')
      : (day <= 0
          ? '尚未開始・共 $total 天'
          : day > total
              ? '已過結束日・共 $total 天'
              : '第 $day 天／共 $total 天');
  String get expenseEdit => isEn ? 'Edit expense' : '編輯花費';
  String get expenseTab => isEn ? 'Expenses' : '花費';
  String get expenseAmount => isEn ? 'Amount' : '金額';
  String get expenseCategoryLabel => isEn ? 'Category' : '分類';
  String get expenseNote => isEn ? 'Note (optional)' : '備註（選填）';
  String get expenseStop => isEn ? 'Linked stop (optional)' : '關聯地點（選填）';
  String get expenseStopNone => isEn ? 'None' : '不關聯';
  String get expenseTime => isEn ? 'Time' : '時間';
  String get expenseSave => isEn ? 'Save' : '儲存';
  String get expenseDelete => isEn ? 'Delete' : '刪除';
  String get expenseDeleteConfirm =>
      isEn ? 'Delete this expense?' : '刪除這筆花費？';
  String expenseSaved(String money) => isEn ? 'Recorded $money' : '已記錄 $money';
  String get expenseUpdated => isEn ? 'Expense updated' : '已更新花費';
  String get expenseDeleted => isEn ? 'Expense deleted' : '已刪除花費';
  String get expenseNotFound =>
      isEn ? 'This expense no longer exists' : '這筆花費已不存在';
  String get expenseSaveFailed => isEn ? 'Failed to save' : '儲存失敗';
  String get expenseEmpty =>
      isEn ? 'No expenses yet' : '還沒有任何花費';
  String get expenseTotal => isEn ? 'Total spent' : '總花費';
  String expenseOfBudget(String budget) =>
      isEn ? 'of $budget budget' : '／ 預算 $budget';
  String expenseOverBudget(String money) =>
      isEn ? 'Over budget by $money' : '超出預算 $money';
  String expenseStopSubtotal(String money) =>
      isEn ? 'Spent $money' : '花費 $money';
  String expenseAmountError(ExpenseAmountError e, int decimals) => switch (e) {
        ExpenseAmountError.empty => isEn ? 'Enter an amount' : '請輸入金額',
        ExpenseAmountError.invalid => isEn ? 'Enter a number' : '請輸入數字',
        ExpenseAmountError.notPositive =>
          isEn ? 'Amount must be greater than 0' : '金額必須大於 0',
        ExpenseAmountError.tooManyDecimals => decimals == 0
            ? (isEn ? 'This currency has no decimals' : '此幣別不可有小數')
            : (isEn
                ? 'Up to $decimals decimal places'
                : '最多 $decimals 位小數'),
        ExpenseAmountError.tooLarge => isEn ? 'Amount is too large' : '金額過大',
      };
  String expenseCategoryName(ExpenseCategory c) => switch (c) {
        ExpenseCategory.food => isEn ? 'Food' : '餐飲',
        ExpenseCategory.transport => isEn ? 'Transport' : '交通',
        ExpenseCategory.ticket => isEn ? 'Tickets' : '門票',
        ExpenseCategory.shopping => isEn ? 'Shopping' : '購物',
        ExpenseCategory.other => isEn ? 'Other' : '其他',
      };

  // ── 旅程狀態提示 ────────────────────────────────────────────────────────
  String tripPromptStart(String name) => isEn
      ? '"$name" starts today. Switch it to ongoing?'
      : '「$name」今天開始，要切換為進行中嗎？';
  String tripPromptFinish(String name) => isEn
      ? '"$name" has ended. View the summary and mark it as done?'
      : '「$name」已結束，要查看總結並標記為已完成嗎？';
  String get tripPromptSwitch => isEn ? 'Switch' : '切換';
  String get tripPromptViewSummary => isEn ? 'View summary' : '查看總結';
  String get tripPromptLater => isEn ? 'Later' : '稍後';
  String get tripPromptNever =>
      isEn ? 'Don\'t remind for this trip' : '不再提醒此旅程';
  String arrivalTripStarted(String tripName) => isEn
      ? ' and set "$tripName" to ongoing'
      : '，並將「$tripName」設為進行中';

  // ── 旅後總結 ────────────────────────────────────────────────────────────
  String get summaryMenu => isEn ? 'View summary' : '查看總結';
  String get summaryTitle => isEn ? 'Trip summary' : '旅程總結';
  String get summaryCompletion => isEn ? 'Completion' : '達成率';
  String summaryCompletionDetail(int arrived, int denominator) => isEn
      ? '$arrived of $denominator stops visited'
      : '已到達 $arrived / $denominator 個地點';
  String get summaryExcludeSkipped =>
      isEn ? 'Exclude skipped stops' : '略過的地點不計入';
  String get summaryNoStops => isEn ? 'No stops planned yet' : '尚未安排地點';
  String get summaryAllSkipped => isEn
      ? 'All stops were skipped, so there is nothing to count'
      : '所有地點都已略過，沒有可計算的地點';
  String summaryStatusCounts(int arrived, int pending, int skipped) => isEn
      ? 'Arrived $arrived · To visit $pending · Skipped $skipped'
      : '已到達 $arrived・待前往 $pending・略過 $skipped';
  String get summaryExpenses => isEn ? 'Expenses' : '花費';
  String get summaryNoExpenses =>
      isEn ? 'No expenses recorded' : '這趟旅程沒有記錄花費';
  String summaryBudgetLeft(String money) =>
      isEn ? 'Under budget by $money' : '預算剩餘 $money';
  String summaryBudgetOver(String money) =>
      isEn ? 'Over budget by $money' : '超出預算 $money';
  String get summaryNoBudget => isEn ? 'No budget set' : '未設定預算';
  String get summaryCategoryShare => isEn ? 'By category' : '分類占比';
  String get summaryDailyExpenses => isEn ? 'Daily spending' : '每日花費';
  String summaryAveragePerDay(String money, int days) => isEn
      ? 'Average $money per day ($days days)'
      : '平均每日 $money（共 $days 天）';
  String get summaryNoTripDays =>
      isEn ? 'Trip dates not set, no daily average' : '旅程日期未設定，無法計算平均每日';
  String get summaryUnachieved => isEn ? 'Not visited' : '未達成的地點';
  String get summaryAllAchieved =>
      isEn ? 'Every stop was visited!' : '所有地點都已到達！';
  String get summaryUnplanned => isEn ? 'Unplanned visits' : '計畫外到訪';
  String summaryUnplannedCount(int n) => isEn
      ? '$n markers during the trip are not linked to any stop'
      : '旅程期間有 $n 個標記沒有對應任何地點';
  String get summaryNoUnplanned => isEn
      ? 'No unplanned visits during the trip'
      : '旅程期間沒有計畫外的到訪';
  String get summaryDailyArrivals => isEn ? 'Arrivals by day' : '每日到達';
  String summaryDayArrivals(int arrived, int planned) => planned == 0
      ? (isEn ? 'No stops' : '沒有地點')
      : (isEn ? '$arrived / $planned arrived' : '已到達 $arrived / $planned');
  String get summaryLoadFailed => isEn ? 'Failed to load' : '載入失敗';

  // ── 旅程分享 ────────────────────────────────────────────────────────────
  String get shareMenu => isEn ? 'Share' : '分享';
  String get shareTitle => isEn ? 'Share trip' : '分享旅程';
  String get shareModePlan => isEn ? 'Itinerary' : '行程規劃版';
  String get shareModeRecap => isEn ? 'Recap' : '旅後回顧版';
  String get shareRecapNotEnded => isEn
      ? 'This trip hasn\'t ended yet, so the recap may be incomplete'
      : '旅程尚未結束，回顧內容可能不完整';
  String get shareShowExpenses => isEn ? 'Show expenses' : '顯示花費';
  String get shareShowArrival => isEn ? 'Show arrival status' : '顯示到達狀態';
  String get sharePreview => isEn ? 'Preview' : '預覽';
  String get shareButton => isEn ? 'Share' : '分享';
  String get shareNoStops => isEn
      ? 'This trip has no stops yet, so there is nothing to share'
      : '這趟旅程還沒有停靠點，無法分享';
  String get shareDayEmpty => isEn ? '(Nothing planned)' : '（未安排）';
  String shareDayCount(int n) => isEn ? '$n days' : '共 $n 天';
  String shareCompletion(int percent, int arrived, int total) => isEn
      ? 'Completion $percent% ($arrived / $total)'
      : '達成率 $percent%（$arrived / $total）';
  String get shareCompletionNone =>
      isEn ? 'Completion: nothing to count' : '達成率：沒有可計算的地點';
  String get shareExpenseTotal => isEn ? 'Total spent' : '總花費';
  String get shareNoExpenses => isEn ? 'No expenses recorded' : '沒有記錄花費';
  String get shareFailed => isEn ? 'Failed to share' : '分享失敗';

  // ── 旅程分享：圖片卡片 ──────────────────────────────────────────────────
  String get shareCardContinued => isEn ? ' (cont.)' : '（續）';
  String shareCardCompletion(int arrived, int total, int percent) => isEn
      ? '$arrived/$total visited · $percent%'
      : '$arrived/$total 達成・$percent%';

  /// 卡片上的到達狀態（未到達用「未到達」，與停靠點列表的「待前往」區分：回顧時語意較貼切）
  String shareCardStatus(StopStatus s) => switch (s) {
        StopStatus.arrived => isEn ? 'Arrived' : '已到達',
        StopStatus.skipped => isEn ? 'Skipped' : '略過',
        StopStatus.pending => isEn ? 'Not visited' : '未到達',
      };
  String get shareCardExpenses => isEn ? 'Spending' : '花費';
  String shareCardPage(int page, int total) => '$page / $total';
  String shareLongTrip(int n) =>
      isEn ? 'Long trip: $n images will be created' : '行程較長，將產生 $n 張圖片';
  String get shareArrivalRecapOnly => isEn
      ? 'Images show arrival status only in Recap'
      : '圖片只在旅後回顧版顯示到達狀態';
  String get shareImages => isEn ? 'Share images' : '分享圖片';
  String get shareSaveImages => isEn ? 'Save to gallery' : '儲存到相簿';
  String get shareAsText => isEn ? 'Share as text' : '分享文字';
  String get sharePdf => isEn ? 'Share PDF' : '分享 PDF';
  String get sharePdfGenerating =>
      isEn ? 'Creating PDF…' : '正在產生 PDF…';
  String get shareWorking => isEn ? 'Working…' : '處理中…';
  String get sharePdfFailed => isEn
      ? 'Couldn\'t create the PDF. Please try again later'
      : '無法產生 PDF，請稍後再試';
  String shareSaved(int n) =>
      isEn ? 'Saved $n image(s) to gallery' : '已儲存 $n 張圖片到相簿';
  String get shareSaveFailed =>
      isEn ? 'Failed to save. Check gallery permission' : '儲存失敗，請確認相簿權限';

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
      // 狀態改由地點列的「⋮」→「變更狀態」，狀態標籤只顯示
      ? 'To change the status, tap ⋮ on the stop in the list → Change status'
      : '要變更狀態，請在地點列表點該地點的「⋮」→「變更狀態」';
  String get stopDelete => isEn ? 'Delete Stop' : '刪除地點';
  String get stopDeleteConfirm => isEn
      ? 'Delete this stop? No markers will be deleted.'
      : '刪除此地點？不會刪除任何標記。';
  String get stopNotFound =>
      isEn ? 'This stop no longer exists' : '這個地點已不存在';
}
