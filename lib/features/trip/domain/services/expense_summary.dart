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
