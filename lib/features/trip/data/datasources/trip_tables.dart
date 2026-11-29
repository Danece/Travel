// ── 旅程三張表的表名與欄位名 ──────────────────────────────────────────────────
//
// 建表語法在 DatabaseHelper（v4 遷移）中；這裡只提供讀寫時使用的名稱常數。

abstract final class TripTable {
  static const tableName = 'trips';

  static const colId = 'id';
  static const colName = 'name';
  static const colCountry = 'country';
  static const colStartDate = 'start_date';
  static const colEndDate = 'end_date';
  static const colBudget = 'budget';
  static const colCurrency = 'currency';
  static const colStatus = 'status';
  static const colNote = 'note';
  static const colCreatedAt = 'created_at';
  static const colUpdatedAt = 'updated_at';
}

abstract final class TripStopTable {
  static const tableName = 'trip_stops';

  static const colId = 'id';
  static const colTripId = 'trip_id';
  static const colDayIndex = 'day_index';
  static const colPlannedTime = 'planned_time';
  static const colName = 'name';
  static const colLatitude = 'latitude';
  static const colLongitude = 'longitude';
  static const colCategory = 'category';
  static const colBudget = 'budget';
  static const colStatus = 'status';
  static const colArrivedAt = 'arrived_at';
  static const colArrivalSource = 'arrival_source';
  static const colMarkerId = 'marker_id';
  static const colSourceMarkerId = 'source_marker_id';
  static const colSortOrder = 'sort_order';
  static const colNote = 'note';

  /// getStopsByTrip 以 LEFT JOIN markers 取得的別名欄位：
  /// 不為 NULL 表示 marker_id 指向的標記仍存在
  static const aliasLinkedMarkerId = 'linked_marker_id';
}

abstract final class TripExpenseTable {
  static const tableName = 'trip_expenses';

  static const colId = 'id';
  static const colTripId = 'trip_id';
  static const colStopId = 'stop_id';
  static const colAmount = 'amount';
  static const colCategory = 'category';
  static const colNote = 'note';
  static const colSpentAt = 'spent_at';
}
