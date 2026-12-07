import 'trip_stop_entity.dart';

/// 「從標記挑選」加入地點的結果
class AddStopsResult {
  const AddStopsResult({required this.added, required this.skipped});

  /// 實際新增的地點（依加入順序）
  final List<TripStopEntity> added;

  /// 因同一旅程已含相同來源標記（或同一批重複）而略過的數量
  final int skipped;
}
