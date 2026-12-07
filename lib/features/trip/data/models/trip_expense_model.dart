import '../../domain/entities/trip_expense_entity.dart';
import '../datasources/trip_tables.dart';
import 'trip_db_codec.dart';

/// trip_expenses 表的一列 ↔ [TripExpenseEntity]
class TripExpenseModel {
  const TripExpenseModel(this.entity);

  final TripExpenseEntity entity;

  factory TripExpenseModel.fromEntity(TripExpenseEntity entity) =>
      TripExpenseModel(entity);

  TripExpenseEntity toEntity() => entity;

  // ── SQLite ────────────────────────────────────────────────────────────────

  factory TripExpenseModel.fromMap(Map<String, Object?> map) =>
      TripExpenseModel(
        TripExpenseEntity(
          id: map[TripExpenseTable.colId]! as String,
          tripId: map[TripExpenseTable.colTripId]! as String,
          stopId: map[TripExpenseTable.colStopId] as String?,
          amount: decodeDouble(map[TripExpenseTable.colAmount])!,
          category: map[TripExpenseTable.colCategory] as String?,
          note: map[TripExpenseTable.colNote] as String?,
          spentAt: decodeRequiredDateTime(map[TripExpenseTable.colSpentAt]),
        ),
      );

  Map<String, Object?> toMap() => {
        TripExpenseTable.colId: entity.id,
        TripExpenseTable.colTripId: entity.tripId,
        TripExpenseTable.colStopId: entity.stopId,
        TripExpenseTable.colAmount: entity.amount,
        TripExpenseTable.colCategory: entity.category,
        TripExpenseTable.colNote: entity.note,
        TripExpenseTable.colSpentAt: encodeDateTime(entity.spentAt),
      };
}
