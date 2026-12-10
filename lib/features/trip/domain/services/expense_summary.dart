import '../entities/trip_entity.dart';
import '../entities/trip_expense_entity.dart';
import '../entities/trip_status.dart';
import '../entities/trip_stop_entity.dart';
import 'trip_money.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 花費統計（純函式，不碰資料庫）
// ══════════════════════════════════════════════════════════════════════════════

/// 同一天（本地日期）的花費
class ExpenseDayGroup {
  const ExpenseDayGroup({
    required this.date,
    required this.expenses,
    required this.subtotal,
  });

  /// 當天日期（時分秒為 0）
  final DateTime date;

  /// 當天花費，依時間由新到舊
  final List<TripExpenseEntity> expenses;

  /// 當日小計（已依幣別四捨五入）
  final double subtotal;
}

/// 依花費日期分組：日期由新到舊，組內依時間由新到舊（同時間依 id，結果固定）
List<ExpenseDayGroup> groupExpensesByDay(
    List<TripExpenseEntity> expenses, String currency) {
  final byDay = <DateTime, List<TripExpenseEntity>>{};
  for (final e in expenses) {
    final d = DateTime(e.spentAt.year, e.spentAt.month, e.spentAt.day);
    (byDay[d] ??= []).add(e);
  }
  final days = byDay.keys.toList()..sort((a, b) => b.compareTo(a));
  return [
    for (final d in days)
      ExpenseDayGroup(
        date: d,
        expenses: byDay[d]!
          ..sort((a, b) {
            final c = b.spentAt.compareTo(a.spentAt);
            return c != 0 ? c : a.id.compareTo(b.id);
          }),
        subtotal: sumMoney(byDay[d]!.map((e) => e.amount), currency),
      ),
  ];
}

/// 預算進度
class BudgetProgress {
  const BudgetProgress({
    required this.total,
    required this.budget,
    required this.currency,
  });

  /// 總花費（已依幣別四捨五入）
  final double total;

  /// 預算；null 表示未設定
  final double? budget;
  final String currency;

  bool get hasBudget => budget != null;

  /// 已用比例；未設定預算時為 null。預算為 0 時：有花費視為 1 以上、沒有為 0
  double? get ratio {
    final b = budget;
    if (b == null) return null;
    if (b <= 0) return total > 0 ? double.infinity : 0;
    return total / b;
  }

  /// 是否超出預算（以最小單位比較，避免浮點誤差）
  bool get isOver =>
      budget != null &&
      toMinorUnits(total, currency) > toMinorUnits(budget!, currency);

  /// 超出金額；未超出或未設定預算時為 0
  double get overAmount => isOver
      ? fromMinorUnits(
          toMinorUnits(total, currency) - toMinorUnits(budget!, currency),
          currency)
      : 0;

  /// 進度條用的值（0 ~ 1）
  double get barValue => (ratio ?? 0).clamp(0.0, 1.0).toDouble();
}

BudgetProgress computeBudgetProgress(
        List<TripExpenseEntity> expenses, TripEntity trip) =>
    BudgetProgress(
      total: sumMoney(expenses.map((e) => e.amount), trip.currency),
      budget: trip.budget,
      currency: trip.currency,
    );

/// 每個地點的花費小計（只含有關聯地點的花費）
Map<String, double> expenseSubtotalsByStop(
    List<TripExpenseEntity> expenses, String currency) {
  final byStop = <String, List<double>>{};
  for (final e in expenses) {
    final id = e.stopId;
    if (id != null) (byStop[id] ??= []).add(e.amount);
  }
  return {
    for (final MapEntry(:key, :value) in byStop.entries)
      key: sumMoney(value, currency),
  };
}

/// 記帳表單預設關聯的地點：今天（本地日期）最近一個「已到達」的地點。
///
/// - 只看狀態為已到達、且到達時間是今天的地點
/// - 取到達時間最晚者；相同時取 sort_order 較大（排得較後面）者，再依 id
/// - 沒有符合者回傳 null（表單預設為不關聯）
TripStopEntity? defaultExpenseStop(List<TripStopEntity> stops, DateTime now) {
  TripStopEntity? best;
  for (final s in stops) {
    final at = s.arrivedAt;
    if (s.status != StopStatus.arrived || at == null) continue;
    if (at.year != now.year || at.month != now.month || at.day != now.day) {
      continue;
    }
    if (best == null) {
      best = s;
      continue;
    }
    final c = at.compareTo(best.arrivedAt!);
    if (c > 0 ||
        (c == 0 &&
            (s.sortOrder > best.sortOrder ||
                (s.sortOrder == best.sortOrder &&
                    s.id.compareTo(best.id) > 0)))) {
      best = s;
    }
  }
  return best;
}

/// 首頁「記一筆」捷徑要用的旅程：狀態為進行中者，取起始日最接近今天的一個。
///
/// 距離相同（例如一個昨天開始、一個明天開始）時取較晚開始者，
/// 再相同時依建立時間較新者；沒有進行中的旅程時回傳 null。
TripEntity? pickExpenseShortcutTrip(List<TripEntity> trips, DateTime today) {
  final t0 = DateTime.utc(today.year, today.month, today.day);
  int distance(TripEntity t) => DateTime.utc(
          t.startDate.year, t.startDate.month, t.startDate.day)
      .difference(t0)
      .inDays
      .abs();

  TripEntity? best;
  for (final t in trips.where((t) => t.status == TripStatus.ongoing)) {
    if (best == null) {
      best = t;
      continue;
    }
    final d = distance(t), bd = distance(best);
    if (d < bd ||
        (d == bd &&
            (t.startDate.isAfter(best.startDate) ||
                (t.startDate == best.startDate &&
                    t.createdAt.isAfter(best.createdAt))))) {
      best = t;
    }
  }
  return best;
}

// ── 首頁「記一筆」選行程（v1.8 UX 批次 A）─────────────────────────────────────

/// 進行中的旅程（狀態為 ongoing），依 [pickExpenseShortcutTrip] 的優先順序排列，
/// 供首頁「記一筆」決定分支（0 個 / 1 個 / 2 個以上）與行程選擇面板的列表順序
List<TripEntity> ongoingTripsForExpense(List<TripEntity> trips, DateTime today) {
  final remaining = trips.where((t) => t.status == TripStatus.ongoing).toList();
  final ordered = <TripEntity>[];
  while (remaining.isNotEmpty) {
    final next = pickExpenseShortcutTrip(remaining, today)!;
    ordered.add(next);
    remaining.remove(next);
  }
  return ordered;
}

/// 今天（以日期比較）是否落在旅程的日期區間內（含起訖日）
bool isTodayWithinTrip(TripEntity trip, DateTime today) {
  final d = DateTime(today.year, today.month, today.day);
  final start =
      DateTime(trip.startDate.year, trip.startDate.month, trip.startDate.day);
  final end = DateTime(trip.endDate.year, trip.endDate.month, trip.endDate.day);
  return !d.isBefore(start) && !d.isAfter(end);
}

/// 行程選擇面板預設高亮的旅程（[ongoing] 為進行中的旅程）：
///
///   1. 最近記帳的旅程（[lastUsedTripId]），且今天落在它的日期區間內
///   2. 今天落在日期區間內的旅程，依 [pickExpenseShortcutTrip] 的規則
///   3. 最近記帳的旅程（仍為進行中、尚未過結束日）
///   4. 其餘依 [pickExpenseShortcutTrip] 的規則
///
/// 最近記帳的旅程已不存在、已結束（狀態不是進行中，或已過結束日）時忽略。
/// 沒有進行中的旅程時回傳 null。
TripEntity? defaultQuickExpenseTrip(
  List<TripEntity> ongoing,
  DateTime today,
  String? lastUsedTripId,
) {
  final candidates =
      ongoing.where((t) => t.status == TripStatus.ongoing).toList();
  if (candidates.isEmpty) return null;

  final d = DateTime(today.year, today.month, today.day);
  TripEntity? lastUsed;
  for (final t in candidates) {
    if (t.id != lastUsedTripId) continue;
    final end = DateTime(t.endDate.year, t.endDate.month, t.endDate.day);
    if (!d.isAfter(end)) lastUsed = t; // 已過結束日視為已結束
  }

  if (lastUsed != null && isTodayWithinTrip(lastUsed, today)) return lastUsed;
  final inRange = candidates.where((t) => isTodayWithinTrip(t, today)).toList();
  if (inRange.isNotEmpty) return pickExpenseShortcutTrip(inRange, today);
  return lastUsed ?? pickExpenseShortcutTrip(candidates, today);
}

/// 行程目前的天數進度：今天是第幾天（1 起算）與總天數。
/// 今天在開始日之前回傳 day 0，已過結束日回傳 day = 總天數 + 1。
({int day, int totalDays}) tripDayProgress(TripEntity trip, DateTime today) {
  final d = DateTime.utc(today.year, today.month, today.day);
  final start = DateTime.utc(
      trip.startDate.year, trip.startDate.month, trip.startDate.day);
  final end =
      DateTime.utc(trip.endDate.year, trip.endDate.month, trip.endDate.day);
  final total = end.difference(start).inDays + 1;
  final offset = d.difference(start).inDays;
  final day = offset < 0 ? 0 : (offset >= total ? total + 1 : offset + 1);
  return (day: day, totalDays: total);
}
