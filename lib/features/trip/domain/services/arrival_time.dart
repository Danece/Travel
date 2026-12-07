// ══════════════════════════════════════════════════════════════════════════════
// 到達時間（arrived_at）的寫入規則與「只有日期」的判斷（純函式）
// ══════════════════════════════════════════════════════════════════════════════
//
// 不新增欄位，以約定區分「有時間」與「只有日期」：
//   時、分、秒、毫秒、微秒全為 0 → 視為只有日期（顯示「3/15」）
//   否則視為有時間（顯示「3/15 14:05」）
//
// 邊界：即時建立的標記若恰好在午夜 00:00:00.000000 判定，寫入的完整時間
// 也會全為 0，因而被視為只有日期、只顯示日期。發生機率極低（需精確到微秒），
// 且日期本身仍正確，可接受。

/// 時分秒（含毫秒、微秒）全為 0 → 視為只有日期，沒有時間資訊。
/// 所有顯示到達時間的地方都共用此函式判斷。
bool isDateOnly(DateTime d) =>
    d.hour == 0 &&
    d.minute == 0 &&
    d.second == 0 &&
    d.millisecond == 0 &&
    d.microsecond == 0;

/// 自動判定到達時要寫入的 arrived_at：
///   - 標記日期（只取日期）等於今天 → 判定當下的完整時間 [now]
///   - 標記日期不是今天（事後補記）→ 該日期的 00:00（只有日期）
DateTime arrivalTimeFor(DateTime markerCreatedAt, DateTime now) {
  final sameDay = markerCreatedAt.year == now.year &&
      markerCreatedAt.month == now.month &&
      markerCreatedAt.day == now.day;
  return sameDay
      ? now
      : DateTime(
          markerCreatedAt.year, markerCreatedAt.month, markerCreatedAt.day);
}
