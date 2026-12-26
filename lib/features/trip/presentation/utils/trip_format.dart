import 'package:intl/intl.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/services/arrival_time.dart';
import '../../domain/services/trip_money.dart';
import '../trip_l10n.dart';

// ── 旅程畫面用的日期 / 金額 / 天數工具（純函式）──────────────────────────────

/// 資料層在日期字串無法解析時會回傳 1970-01-01，畫面上視為「日期未設定」
bool isUnsetDate(DateTime d) => d.year == 1970 && d.month == 1 && d.day == 1;

final _dateFormat = DateFormat('yyyy/MM/dd');
final _shortDateFormat = DateFormat('MM/dd');

/// 單一日期；未設定時顯示「日期未設定」
String formatTripDate(DateTime d, AppLocalizations l10n) =>
    isUnsetDate(d) ? l10n.tripDateUnset : _dateFormat.format(d);

/// 日期區間；任一端未設定時顯示「日期未設定」，同一天只顯示一個日期
String formatTripRange(DateTime start, DateTime end, AppLocalizations l10n) {
  if (isUnsetDate(start) || isUnsetDate(end)) return l10n.tripDateUnset;
  final s = _dateFormat.format(start);
  final e = _dateFormat.format(end);
  return s == e ? s : '$s – $e';
}

/// 分頁標籤用的短日期（MM/dd）；未設定時顯示「日期未設定」
String formatTripShortDate(DateTime? d, AppLocalizations l10n) =>
    d == null || isUnsetDate(d) ? l10n.tripDateUnset : _shortDateFormat.format(d);

final _arrivalDateFormat = DateFormat('M/d');
final _arrivalDateTimeFormat = DateFormat('M/d HH:mm');

/// 到達時間（地點列、重新比對預覽、總結頁共用）：
/// 只有日期（[isDateOnly]）→「3/15」；有時間 →「3/15 14:05」
String formatArrivalTime(DateTime d) => isDateOnly(d)
    ? _arrivalDateFormat.format(d)
    : _arrivalDateTimeFormat.format(d);

/// 常用幣別符號；不在表內的幣別以「代碼 + 空格」顯示（例如「MYR 12.5」）
const _currencySymbols = {
  'TWD': 'NT\$',
  'JPY': '¥',
  'USD': 'US\$',
  'EUR': '€',
  'GBP': '£',
  'KRW': '₩',
  'THB': '฿',
  'HKD': 'HK\$',
  'CNY': 'CN¥',
  'SGD': 'S\$',
  'VND': '₫',
  'PHP': '₱',
  'AUD': 'A\$',
  'NZD': 'NZ\$',
  'CAD': 'C\$',
};

/// 金額顯示的唯一出口（預算、花費、小計、總計、SnackBar 都經過這裡）：
/// 先依幣別小數位四捨五入（JPY / KRW / VND 0 位，其餘 2 位），
/// 再加千分位與幣別符號；小數尾端的 0 省略。
/// 例：formatTripMoney(1200, 'JPY') →「¥1,200」、formatTripMoney(0.3, 'TWD') →「NT$0.3」
String formatTripMoney(double amount, String currency) {
  final rounded = roundMoney(amount, currency);
  final pattern = currencyDecimals(currency) == 0 ? '#,##0' : '#,##0.##';
  final number = NumberFormat(pattern, 'en_US').format(rounded.abs());
  final sign = rounded < 0 ? '-' : '';
  final symbol = _currencySymbols[currency.toUpperCase()];
  return symbol == null ? '$sign$currency $number' : '$sign$symbol$number';
}

/// 只取日期部分（以 UTC 計算，避免日光節約時間造成天數誤差）
DateTime _dateOnlyUtc(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// 由起訖日期計算天數（含首尾）；日期未設定或結束早於開始時至少為 1 天
int tripDayCountFromDates(DateTime start, DateTime end) {
  if (isUnsetDate(start) || isUnsetDate(end)) return 1;
  final days = _dateOnlyUtc(end).difference(_dateOnlyUtc(start)).inDays + 1;
  return days < 1 ? 1 : days;
}

/// 詳情頁要顯示的分頁數：依日期計算，但若有地點的 day_index 超出，
/// 仍會多顯示到該天，確保任何地點都看得到
int tripTabCount(TripEntity trip, List<TripStopEntity> stops) {
  final byDates = tripDayCountFromDates(trip.startDate, trip.endDate);
  final maxStopDay = stops.fold<int>(-1, (m, s) => s.dayIndex > m ? s.dayIndex : m);
  return maxStopDay + 1 > byDates ? maxStopDay + 1 : byDates;
}

/// 規劃卡片的倒數：距離出發還有幾天（今天出發 0、明天 1；
/// 已過出發日為負數；開始日期未設定為 null）
int? daysUntilDeparture(TripEntity trip, DateTime today) {
  if (isUnsetDate(trip.startDate)) return null;
  return _dateOnlyUtc(trip.startDate).difference(_dateOnlyUtc(today)).inDays;
}

/// 規劃準備度：有安排地點的天數 / 依日期計算的總天數
/// （同一天多個地點只算一天；超出日期範圍的地點不計入）
({int plannedDays, int totalDays}) tripReadiness(
    TripEntity trip, List<TripStopEntity> stops) {
  final total = tripDayCountFromDates(trip.startDate, trip.endDate);
  final days = {
    for (final s in stops)
      if (s.dayIndex >= 0 && s.dayIndex < total) s.dayIndex,
  };
  return (plannedDays: days.length, totalDays: total);
}

/// 第 [dayIndex] 天（0 起算）的日期；開始日期未設定時為 null
DateTime? tripDayDate(TripEntity trip, int dayIndex) {
  if (isUnsetDate(trip.startDate)) return null;
  final s = trip.startDate;
  return DateTime(s.year, s.month, s.day + dayIndex);
}

/// 縮短日期前的檢查：回傳 day_index 超出 [newDayCount] 的天數 → 地點數
/// （依天數由小到大）。空的 Map 表示可以安全儲存。
/// 只做檢查，不會搬移或刪除任何地點。
Map<int, int> stopsBeyondDayCount(List<TripStopEntity> stops, int newDayCount) {
  final result = <int, int>{};
  for (final s in stops) {
    if (s.dayIndex >= newDayCount) {
      result[s.dayIndex] = (result[s.dayIndex] ?? 0) + 1;
    }
  }
  return Map.fromEntries(
      result.entries.toList()..sort((a, b) => a.key.compareTo(b.key)));
}

/// 表單可選的幣別（常用在前，編輯時若原本的幣別不在清單內會另外補上）
const tripCurrencies = [
  'TWD', 'JPY', 'USD', 'EUR', 'GBP', 'KRW', 'THB', //
  'HKD', 'CNY', 'SGD', 'MYR', 'VND', 'PHP', 'IDR', 'AUD', 'NZD', 'CAD', 'CHF',
];
