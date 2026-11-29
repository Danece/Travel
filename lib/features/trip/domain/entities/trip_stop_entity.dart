import 'package:freezed_annotation/freezed_annotation.dart';

import 'trip_status.dart';

part 'trip_stop_entity.freezed.dart';

/// 旅程中的一個計畫地點
@freezed
sealed class TripStopEntity with _$TripStopEntity {
  const factory TripStopEntity({
    required String id,
    required String tripId,
    required int dayIndex, // 第幾天（0 起算）
    String? plannedTime, // 預計時間，例如 "09:30"
    required String name,
    required double latitude,
    required double longitude,
    String? category, // 沿用標記分類代碼，例如 'attraction'、'food'
    double? budget,
    @Default(StopStatus.pending) StopStatus status,
    DateTime? arrivedAt,
    ArrivalSource? arrivalSource,
    // 抵達後建立 / 關聯的標記 id。
    // 讀取時若該標記已被刪除，會視為 null（資料庫內容不改）。
    String? markerId,
    // 從哪個標記複製而來（「從標記挑選」時寫入），用來避免重複加入
    String? sourceMarkerId,
    @Default(0) int sortOrder, // 同一天內的排列順序
    String? note,
  }) = _TripStopEntity;
}
