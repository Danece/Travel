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

  /// 單一 transaction 內：讀取目前 day_index → 寫入可編輯欄位；
  /// Day 改變時排到新那一天的最後，並整理來源天與目標天的 sort_order 為連續。
  /// 不寫到達狀態與標記關聯欄位。找不到地點時回傳 null（不寫入任何資料）。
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

  // ── 到達狀態（皆在單一 transaction 內完成）───────────────────────────────

  /// pending → arrived，寫入 marker_id、arrived_at、arrival_source。
  /// 地點不存在、狀態不是 pending、或標記已綁定到其他地點時拋出 StateError。
  Future<TripStopModel> markStopArrived(
      String stopId, String markerId, DateTime arrivedAt, String source);

  /// 只有目前是「自動到達且綁定 [expectedMarkerId]」時才還原為 pending；
  /// 回傳還原後的內容，不符條件時回傳 null（不寫入任何資料）。
  Future<TripStopModel?> revertStopArrival(
      String stopId, String expectedMarkerId);

  /// 寫入狀態、arrived_at、arrival_source；[clearMarkerId] 為 true 時一併清空 marker_id。
  /// 地點不存在時拋出 StateError。
  Future<TripStopModel> writeStopStatus(
    String stopId, {
    required String status,
    required DateTime? arrivedAt,
    required String? arrivalSource,
    required bool clearMarkerId,
  });

  /// 已綁定到任何地點的標記 id（全部旅程；含已刪除標記的殘留 id）
  Future<Set<String>> getBoundMarkerIds();

  // ── 花費 ────────────────────────────────────────────────────────────────
  Future<void> insertExpense(TripExpenseModel expense);

  /// 回傳受影響筆數（0 表示找不到）
  Future<int> updateExpense(TripExpenseModel expense);
  /// 回傳刪除的筆數（0 表示找不到）
  Future<int> deleteExpense(String expenseId);
  Future<List<TripExpenseModel>> getExpensesByTrip(String tripId);
}
