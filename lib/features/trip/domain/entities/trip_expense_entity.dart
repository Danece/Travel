import 'package:freezed_annotation/freezed_annotation.dart';

part 'trip_expense_entity.freezed.dart';

/// 旅程中的一筆花費
@freezed
sealed class TripExpenseEntity with _$TripExpenseEntity {
  const factory TripExpenseEntity({
    required String id,
    required String tripId,
    // 關聯的地點；地點被刪除時資料庫會自動設為 NULL，花費本身保留
    String? stopId,
    required double amount,
    String? category,
    String? note,
    required DateTime spentAt,
  }) = _TripExpenseEntity;
}
