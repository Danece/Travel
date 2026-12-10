import '../../../marker/domain/entities/marker_entity.dart';
import '../entities/expense_category.dart';
import '../entities/trip_entity.dart';
import '../entities/trip_expense_entity.dart';
import '../entities/trip_status.dart';
import '../entities/trip_stop_entity.dart';
import 'arrival_matcher.dart';
import 'trip_money.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 旅後總結：所有數字由既有資料即時計算（純函式，不另存、不碰資料庫）
// ══════════════════════════════════════════════════════════════════════════════
//
// 所有比例在分母為 0 時回傳 null，畫面改顯示友善文案，絕不出現 NaN / Infinity。

// ── 1. 達成率 ─────────────────────────────────────────────────────────────────

class CompletionStats {
  const CompletionStats({
    required this.total,
    required this.arrived,
    required this.skipped,
    required this.excludeSkipped,
  });

  /// 全部地點數
  final int total;
  final int arrived;
  final int skipped;

  /// true：略過的地點不計入分母
  final bool excludeSkipped;

  int get pending => total - arrived - skipped;

  /// 達成率的分母
  int get denominator => excludeSkipped ? total - skipped : total;

  /// 達成率 0 ~ 1；分母為 0（沒有地點，或全部略過且不計入）時為 null
  double? get rate => denominator == 0 ? null : arrived / denominator;

  /// 四捨五入的百分比；無法計算時為 null
  int? get percent => rate == null ? null : (rate! * 100).round();

  bool get hasStops => total > 0;
}

CompletionStats computeCompletion(List<TripStopEntity> stops,
        {bool excludeSkipped = false}) =>
    CompletionStats(
      total: stops.length,
      arrived: stops.where((s) => s.status == StopStatus.arrived).length,
      skipped: stops.where((s) => s.status == StopStatus.skipped).length,
      excludeSkipped: excludeSkipped,
    );

/// 未達成的地點（待前往與略過），依 Day、順序排列。
/// sort_order 相同（既有資料重複）時以 id 決定，順序與資料庫讀取一致且固定。
List<TripStopEntity> unachievedStops(List<TripStopEntity> stops) =>
    stops.where((s) => s.status != StopStatus.arrived).toList()
      ..sort((a, b) {
        if (a.dayIndex != b.dayIndex) return a.dayIndex.compareTo(b.dayIndex);
        final c = a.sortOrder.compareTo(b.sortOrder);
        return c != 0 ? c : a.id.compareTo(b.id);
      });

// ── 2. 花費 ──────────────────────────────────────────────────────────────────

/// 單一分類的占比
class CategoryShare {
  const CategoryShare({
    required this.category,
    required this.amount,
    required this.ratio,
    required this.percent,
  });

  final ExpenseCategory category;
  final double amount;

  /// 0 ~ 1（橫條長度用）
  final double ratio;

  /// 整數百分比；所有分類加總恰為 100（最大餘數法分配四捨五入的差額）
  final int percent;
}

/// 單日花費
class DailyExpense {
  const DailyExpense({required this.date, required this.amount});

  final DateTime date;
  final double amount;
}

class ExpenseStats {
  const ExpenseStats({
    required this.total,
    required this.budget,
    required this.currency,
    required this.categories,
    required this.daily,
    required this.tripDays,
  });

  final double total;
  final double? budget;
  final String currency;

  /// 依金額由大到小
  final List<CategoryShare> categories;

  /// 旅程每一天（含 0 元的天），再加上落在旅程日期外的花費日期，依日期排序
  final List<DailyExpense> daily;

  /// 旅程實際天數（起訖日含頭尾）；日期未設定時為 0
  final int tripDays;

  bool get hasExpenses => total > 0;

  /// 預算差額 = 預算 − 總花費（負數表示超支）；未設定預算時為 null
  double? get budgetDiff => budget == null
      ? null
      : fromMinorUnits(
          toMinorUnits(budget!, currency) - toMinorUnits(total, currency),
          currency);

  bool get isOver => (budgetDiff ?? 0) < 0;

  /// 平均每日 = 總花費 ÷ 旅程實際天數；天數為 0 時為 null
  double? get averagePerDay =>
      tripDays <= 0 ? null : roundMoney(total / tripDays, currency);
}

/// 旅程實際天數（起訖日含頭尾）；日期未設定（1970-01-01）或異常時為 0
int tripActualDays(TripEntity trip) {
  if (trip.startDate.year == 1970 && trip.startDate.month == 1 &&
      trip.startDate.day == 1) {
    return 0;
  }
  final s = DateTime.utc(trip.startDate.year, trip.startDate.month, trip.startDate.day);
  final e = DateTime.utc(trip.endDate.year, trip.endDate.month, trip.endDate.day);
  final days = e.difference(s).inDays + 1;
  return days < 0 ? 0 : days;
}

/// 把整數總和分配成加總恰為 100 的百分比（最大餘數法）
List<int> distributePercents(List<int> parts) {
  final sum = parts.fold<int>(0, (a, b) => a + b);
  if (sum == 0) return List.filled(parts.length, 0);
  final exact = [for (final p in parts) p * 100 / sum];
  final floors = [for (final x in exact) x.floor()];
  var remaining = 100 - floors.fold<int>(0, (a, b) => a + b);
  // 餘數大的先補 1；餘數相同時，原本金額較大者優先（再依原順序）
  final order = List.generate(parts.length, (i) => i)
    ..sort((a, b) {
      final c = (exact[b] - floors[b]).compareTo(exact[a] - floors[a]);
      if (c != 0) return c;
      final d = parts[b].compareTo(parts[a]);
      return d != 0 ? d : a.compareTo(b);
    });
  for (final i in order) {
    if (remaining == 0) break;
    floors[i]++;
    remaining--;
  }
  return floors;
}

ExpenseStats computeExpenseStats(
    List<TripExpenseEntity> expenses, TripEntity trip) {
  final currency = trip.currency;
  final totalMinor = expenses.fold<int>(
      0, (s, e) => s + toMinorUnits(e.amount, currency));

  // 分類占比
  final byCategory = <ExpenseCategory, int>{};
  for (final e in expenses) {
    final c = ExpenseCategory.fromDb(e.category);
    byCategory[c] = (byCategory[c] ?? 0) + toMinorUnits(e.amount, currency);
  }
  final entries = byCategory.entries.where((e) => e.value > 0).toList()
    ..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.index.compareTo(b.key.index);
    });
  final percents = distributePercents([for (final e in entries) e.value]);
  final categories = [
    for (final (i, e) in entries.indexed)
      CategoryShare(
        category: e.key,
        amount: fromMinorUnits(e.value, currency),
        ratio: totalMinor == 0 ? 0 : e.value / totalMinor,
        percent: percents[i],
      ),
  ];

  // 每日花費：旅程每一天都列出（含 0 元），再補上旅程日期外的花費日期
  final days = tripActualDays(trip);
  final byDay = <DateTime, int>{};
  for (var i = 0; i < days; i++) {
    final s = trip.startDate;
    byDay[DateTime(s.year, s.month, s.day + i)] = 0;
  }
  for (final e in expenses) {
    final d = DateTime(e.spentAt.year, e.spentAt.month, e.spentAt.day);
    byDay[d] = (byDay[d] ?? 0) + toMinorUnits(e.amount, currency);
  }
  final daily = [
    for (final d in byDay.keys.toList()..sort())
      DailyExpense(date: d, amount: fromMinorUnits(byDay[d]!, currency)),
  ];

  return ExpenseStats(
    total: fromMinorUnits(totalMinor, currency),
    budget: trip.budget,
    currency: currency,
    categories: categories,
    daily: daily,
    tripDays: days,
  );
}

// ── 4. 計畫外到訪 ─────────────────────────────────────────────────────────────

/// 旅程起訖日內（含頭尾、不含寬限）建立、卻沒有綁定任何地點的標記，依時間排序。
/// [boundMarkerIds] 為所有旅程地點已綁定的標記 id。
List<MarkerEntity> unplannedVisits(List<MarkerEntity> markers, TripEntity trip,
        Set<String> boundMarkerIds) =>
    markers
        .where((m) =>
            isWithinTripDates(trip, m.createdAt) &&
            !boundMarkerIds.contains(m.id))
        .toList()
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

// ── 5. 到達明細 ───────────────────────────────────────────────────────────────

class DailyArrival {
  const DailyArrival(
      {required this.dayIndex, required this.arrived, required this.planned});

  final int dayIndex;
  final int arrived;
  final int planned;
}

/// 每日「已到達 / 計畫」數量；[dayCount] 天全部列出（沒有地點的天為 0 / 0），
/// 超出天數的地點也會補上該天
List<DailyArrival> dailyArrivals(List<TripStopEntity> stops, int dayCount) {
  var maxDay = dayCount - 1;
  for (final s in stops) {
    if (s.dayIndex > maxDay) maxDay = s.dayIndex;
  }
  return [
    for (var d = 0; d <= maxDay; d++)
      DailyArrival(
        dayIndex: d,
        planned: stops.where((s) => s.dayIndex == d).length,
        arrived: stops
            .where((s) => s.dayIndex == d && s.status == StopStatus.arrived)
            .length,
      ),
  ];
}

// ── 8. 旅程狀態提示 ───────────────────────────────────────────────────────────

enum TripPromptKind {
  start, // 規劃中、今天在起訖日內 → 是否切換為進行中
  finish, // 進行中、結束日已過 → 是否查看總結並標記為已完成
}

class TripStatusPrompt {
  const TripStatusPrompt(this.trip, this.kind);

  final TripEntity trip;
  final TripPromptKind kind;
}

/// 啟動時要提示的旅程（一次只挑一個）。
///
/// - 規劃中且今天在起訖日內 → start
/// - 進行中且結束日已過（今天 > 結束日）→ finish
/// - 已完成、已選「不再提醒」([dismissedTripIds]) 的旅程不提示
/// 多個符合時依開始日由早到晚、再依 id 取第一個。
TripStatusPrompt? pickTripStatusPrompt(
    List<TripEntity> trips, DateTime today, Set<String> dismissedTripIds) {
  final t = DateTime.utc(today.year, today.month, today.day);
  DateTime d(DateTime x) => DateTime.utc(x.year, x.month, x.day);

  final candidates = trips.where((x) => !dismissedTripIds.contains(x.id)).toList()
    ..sort((a, b) {
      final c = a.startDate.compareTo(b.startDate);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  for (final trip in candidates) {
    switch (trip.status) {
      case TripStatus.planning
          when !t.isBefore(d(trip.startDate)) && !t.isAfter(d(trip.endDate)):
        return TripStatusPrompt(trip, TripPromptKind.start);
      case TripStatus.ongoing when t.isAfter(d(trip.endDate)):
        return TripStatusPrompt(trip, TripPromptKind.finish);
      default:
        break;
    }
  }
  return null;
}
