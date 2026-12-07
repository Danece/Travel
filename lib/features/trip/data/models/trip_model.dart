import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../datasources/trip_tables.dart';
import 'trip_db_codec.dart';

/// trips 表的一列 ↔ [TripEntity]
class TripModel {
  const TripModel(this.entity);

  final TripEntity entity;

  factory TripModel.fromEntity(TripEntity entity) => TripModel(entity);

  TripEntity toEntity() => entity;

  // ── SQLite ────────────────────────────────────────────────────────────────

  factory TripModel.fromMap(Map<String, Object?> map) => TripModel(
        TripEntity(
          id: map[TripTable.colId]! as String,
          name: map[TripTable.colName]! as String,
          country: map[TripTable.colCountry] as String?,
          startDate: decodeRequiredDateTime(map[TripTable.colStartDate]),
          endDate: decodeRequiredDateTime(map[TripTable.colEndDate]),
          budget: decodeDouble(map[TripTable.colBudget]),
          currency: map[TripTable.colCurrency] as String? ?? 'TWD',
          // 未知狀態字串 → 預設 planning，不拋例外
          status: TripStatus.fromDb(map[TripTable.colStatus]),
          note: map[TripTable.colNote] as String?,
          createdAt: decodeRequiredDateTime(map[TripTable.colCreatedAt]),
          updatedAt: decodeRequiredDateTime(map[TripTable.colUpdatedAt]),
        ),
      );

  Map<String, Object?> toMap() => {
        TripTable.colId: entity.id,
        TripTable.colName: entity.name,
        TripTable.colCountry: entity.country,
        TripTable.colStartDate: encodeDate(entity.startDate),
        TripTable.colEndDate: encodeDate(entity.endDate),
        TripTable.colBudget: entity.budget,
        TripTable.colCurrency: entity.currency,
        TripTable.colStatus: entity.status.name,
        TripTable.colNote: entity.note,
        TripTable.colCreatedAt: encodeDateTime(entity.createdAt),
        TripTable.colUpdatedAt: encodeDateTime(entity.updatedAt),
      };
}
