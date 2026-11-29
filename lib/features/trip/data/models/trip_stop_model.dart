import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../datasources/trip_tables.dart';
import 'trip_db_codec.dart';

/// trip_stops 表的一列 ↔ [TripStopEntity]
class TripStopModel {
  const TripStopModel(this.entity);

  final TripStopEntity entity;

  factory TripStopModel.fromEntity(TripStopEntity entity) =>
      TripStopModel(entity);

  TripStopEntity toEntity() => entity;

  // ── SQLite ────────────────────────────────────────────────────────────────

  /// 由資料列建立。
  ///
  /// 若資料列含 LEFT JOIN 的 [TripStopTable.aliasLinkedMarkerId] 欄位，
  /// 且其值為 NULL（marker_id 指向的標記已被刪除），回傳的 markerId 視為 null；
  /// 這只影響讀出的 entity，不會改動資料庫。
  factory TripStopModel.fromMap(Map<String, Object?> map) {
    final storedMarkerId = map[TripStopTable.colMarkerId] as String?;
    final markerStillExists =
        !map.containsKey(TripStopTable.aliasLinkedMarkerId) ||
            map[TripStopTable.aliasLinkedMarkerId] != null;

    return TripStopModel(
      TripStopEntity(
        id: map[TripStopTable.colId]! as String,
        tripId: map[TripStopTable.colTripId]! as String,
        dayIndex: map[TripStopTable.colDayIndex]! as int,
        plannedTime: map[TripStopTable.colPlannedTime] as String?,
        name: map[TripStopTable.colName]! as String,
        latitude: decodeDouble(map[TripStopTable.colLatitude])!,
        longitude: decodeDouble(map[TripStopTable.colLongitude])!,
        category: map[TripStopTable.colCategory] as String?,
        budget: decodeDouble(map[TripStopTable.colBudget]),
        // 未知狀態字串 → 預設值，不拋例外
        status: StopStatus.fromDb(map[TripStopTable.colStatus]),
        arrivedAt: decodeOptionalDateTime(map[TripStopTable.colArrivedAt]),
        arrivalSource:
            ArrivalSource.fromDb(map[TripStopTable.colArrivalSource]),
        markerId: markerStillExists ? storedMarkerId : null,
        sourceMarkerId: map[TripStopTable.colSourceMarkerId] as String?,
        sortOrder: map[TripStopTable.colSortOrder] as int? ?? 0,
        note: map[TripStopTable.colNote] as String?,
      ),
    );
  }

  Map<String, Object?> toMap() => {
        TripStopTable.colId: entity.id,
        TripStopTable.colTripId: entity.tripId,
        TripStopTable.colDayIndex: entity.dayIndex,
        TripStopTable.colPlannedTime: entity.plannedTime,
        TripStopTable.colName: entity.name,
        TripStopTable.colLatitude: entity.latitude,
        TripStopTable.colLongitude: entity.longitude,
        TripStopTable.colCategory: entity.category,
        TripStopTable.colBudget: entity.budget,
        TripStopTable.colStatus: entity.status.name,
        TripStopTable.colArrivedAt:
            entity.arrivedAt == null ? null : encodeDateTime(entity.arrivedAt!),
        TripStopTable.colArrivalSource: entity.arrivalSource?.name,
        TripStopTable.colMarkerId: entity.markerId,
        TripStopTable.colSourceMarkerId: entity.sourceMarkerId,
        TripStopTable.colSortOrder: entity.sortOrder,
        TripStopTable.colNote: entity.note,
      };
}
