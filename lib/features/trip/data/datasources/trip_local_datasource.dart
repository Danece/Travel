import '../models/trip_expense_model.dart';
import '../models/trip_model.dart';
import '../models/trip_stop_model.dart';

/// 從標記複製地點時需要的來源資料（只含讀取到的欄位，不碰 markers 表）
typedef MarkerStopSource = ({
  String markerId,
  String name,
  double latitude,
  double longitude,
  String category,
});

abstract interface class TripLocalDatasource {
  // ── 旅程 ────────────────────────────────────────────────────────────────
  Future<void> insertTrip(TripModel trip);

  /// 回傳受影響筆數（0 表示找不到）
  Future<int> updateTrip(TripModel trip);
  /// 回傳刪除的筆數（0 表示旅程已不存在）
  Future<int> deleteTrip(String id);
  Future<List<TripModel>> getAllTrips();
  Future<TripModel?> getTripById(String id);

  // ── 地點 ────────────────────────────────────────────────────────────────

  /// 在同一個 transaction 中取得該天最大 sort_order，並把地點排在最後；回傳寫入的內容
  Future<TripStopModel> insertStopAtEnd(TripStopModel stop);

  /// 回傳受影響筆數（0 表示找不到）
  Future<int> updateStop(TripStopModel stop);

  /// 單一 transaction 內：讀取目前 day_index → Day 改變時計算新那一天最後的位置 → 寫入。
  /// 找不到地點時回傳 null（不寫入任何資料）。
  Future<TripStopModel?> updateStopMovingDay(TripStopModel stop);
  Future<void> deleteStop(String stopId);
  Future<void> reorderStops(String tripId, int dayIndex, List<String> orderedIds);
  Future<List<TripStopModel>> getStopsByTrip(String tripId);

  /// 單一 transaction 內：略過同一旅程已存在（或同一批重複）的來源標記，
  /// 其餘依序排在該天最後。[newId] 用來產生地點 id。
  Future<({List<TripStopModel> added, int skipped})> insertStopsFromMarkers(
    String tripId,
    int dayIndex,
    List<MarkerStopSource> sources,
    String Function() newId,
  );

  // ── 花費 ────────────────────────────────────────────────────────────────
  Future<void> insertExpense(TripExpenseModel expense);

  /// 回傳受影響筆數（0 表示找不到）
  Future<int> updateExpense(TripExpenseModel expense);
  Future<void> deleteExpense(String expenseId);
  Future<List<TripExpenseModel>> getExpensesByTrip(String tripId);
}
