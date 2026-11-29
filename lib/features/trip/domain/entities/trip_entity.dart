import 'package:freezed_annotation/freezed_annotation.dart';

import 'trip_status.dart';

part 'trip_entity.freezed.dart';

/// 一趟旅程
@freezed
sealed class TripEntity with _$TripEntity {
  const factory TripEntity({
    required String id,
    required String name,
    String? country,
    required DateTime startDate, // 只用到日期部分
    required DateTime endDate, // 只用到日期部分，不得早於 startDate
    double? budget, // 總預算（null 表示未設定）
    @Default('TWD') String currency,
    @Default(TripStatus.planning) TripStatus status,
    String? note,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) = _TripEntity;
}
