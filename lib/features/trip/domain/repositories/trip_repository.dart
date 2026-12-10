import '../../../marker/domain/entities/marker_entity.dart';
import '../entities/add_stops_result.dart';
import '../entities/trip_entity.dart';
import '../entities/trip_expense_entity.dart';
import '../entities/trip_status.dart';
import '../entities/trip_stop_entity.dart';

abstract interface class TripRepository {
  // ── 旅程 ────────────────────────────────────────────────────────────────

  /// 新增旅程；endDate 早於 startDate 時拋出 ArgumentError
  Future<void> createTrip(TripEntity trip);

  /// 更新旅程（updatedAt 由 repository 設為目前時間），回傳寫入後的內容
  Future<TripEntity> updateTrip(TripEntity trip);

  /// 刪除旅程；其地點與花費由資料庫外鍵 ON DELETE CASCADE 一併刪除。
  /// 旅程已不存在時拋出 StateError（不會刪除任何資料）。
  Future<void> deleteTrip(String id);

  Future<List<TripEntity>> getAllTrips();
  Future<TripEntity?> getTripById(String id);

  // ── 地點 ────────────────────────────────────────────────────────────────

  /// 新增地點，排在該天的最後（傳入的 sortOrder 會被忽略），回傳寫入後的內容
  Future<TripStopEntity> addStop(TripStopEntity stop);

  Future<void> updateStop(TripStopEntity stop);

  /// 編輯地點，且在同一個 transaction 內處理「所在 Day 改變」：
  /// 讀取資料庫中目前的 day_index；若與 [stop] 不同，移到新那一天的最後，
  /// 並把來源天與目標天的 sort_order 整理為連續。傳入的 sortOrder 一律忽略。
  /// 只寫可編輯欄位（名稱、時間、座標、分類、預算、備註）與 day_index / sort_order；
  /// 到達狀態、到達時間、到達來源與標記關聯沿用資料庫中的值。
  /// 地點已不存在時拋出 StateError。回傳寫入後實際的內容。
  Future<TripStopEntity> updateStopMovingDay(TripStopEntity stop);
  Future<void> deleteStop(String stopId);

  /// 依 [orderedIds] 重新排列某一天的地點；
  /// [orderedIds] 必須恰好是該天全部地點的 id，否則拋出 ArgumentError 且不做任何變更
  Future<void> reorderStops(String tripId, int dayIndex, List<String> orderedIds);

  /// 某旅程的全部地點，依天數、順序排列。
  /// 關聯標記已被刪除的地點，回傳的 markerId 為 null（資料庫內容不改）。
  Future<List<TripStopEntity>> getStopsByTrip(String tripId);

  /// 把標記「複製」成計畫地點（只讀取傳入的標記，絕不寫入 markers 表）。
  /// 同一旅程已有相同來源標記時略過，並回報略過數量。
  Future<AddStopsResult> addStopsFromMarkers(
      String tripId, int dayIndex, List<MarkerEntity> markers);

  // ── 到達狀態（皆在 transaction 內完成；只寫 trip_stops）───────────────────

  /// 把地點標記為已到達並綁定標記。
  /// 只允許從 pending 變更；其他狀態、地點不存在、或標記已綁定其他地點時拋出 StateError。
  Future<TripStopEntity> markStopArrived(
      String stopId, String markerId, DateTime arrivedAt, ArrivalSource source);

  /// 撤銷自動判定：只有目前綁定的 marker_id 等於 [expectedMarkerId]
  /// （且仍是自動到達）時，才還原為 pending 並清空 marker_id、arrived_at、arrival_source。
  /// 不符時不做任何事，回傳 null；成功時回傳還原後的內容。
  Future<TripStopEntity?> revertStopArrival(
      String stopId, String expectedMarkerId);

  /// 手動切換狀態：
  ///   - arrived：arrival_source = manual、arrived_at = 現在（marker_id 保留）
  ///   - skipped / pending：清空 marker_id、arrived_at、arrival_source
  /// 地點不存在時拋出 StateError。
  Future<TripStopEntity> setStopStatus(String stopId, StopStatus status);

  /// 已綁定到任何地點的標記 id（全部旅程）
  Future<Set<String>> getBoundMarkerIds();

  // ── 花費 ────────────────────────────────────────────────────────────────

  Future<void> addExpense(TripExpenseEntity expense);
  Future<void> updateExpense(TripExpenseEntity expense);
  /// 更新 / 刪除不存在的花費時拋出 StateError（不會寫入任何資料）
  Future<void> deleteExpense(String expenseId);
  Future<List<TripExpenseEntity>> getExpensesByTrip(String tripId);
}
