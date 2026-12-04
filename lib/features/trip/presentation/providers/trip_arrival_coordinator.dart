import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../marker/domain/entities/marker_entity.dart';
import '../../../marker/presentation/providers/marker_provider.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/repositories/trip_repository.dart';
import '../../domain/services/arrival_matcher.dart';
import 'trip_arrival_settings_provider.dart';
import 'trip_provider.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripArrivalCoordinator：新增標記後自動判定到達、撤銷、重新比對
// ══════════════════════════════════════════════════════════════════════════════
//
// - 對 markers 表只讀取（透過 [arrivalMarkerReaderProvider]），絕不寫入
// - 寫入 trip_stops 一律透過 TripNotifier（會設定備份旗標並重新整理畫面）
// - onMarkerCreated / onMarkerSaved / undo 不會拋出例外：失敗只記錄 log，
//   不影響標記儲存流程
// - 只在「新增標記頁」儲存成功後呼叫；Excel 匯入與還原備份不呼叫

/// 讀取全部標記（唯讀）；測試時可覆寫
final arrivalMarkerReaderProvider =
    Provider<Future<List<MarkerEntity>> Function()>(
  (ref) => () => ref.read(markerRepositoryProvider).getAllMarkers(),
);

final tripArrivalCoordinatorProvider =
    Provider<TripArrivalCoordinator>(TripArrivalCoordinator.new);

class TripArrivalCoordinator {
  TripArrivalCoordinator(this._ref);

  final Ref _ref;

  TripRepository get _repo => _ref.read(tripRepositoryProvider);
  TripNotifier get _notifier => _ref.read(tripNotifierProvider.notifier);

  /// 讀取符合條件的旅程（含地點）
  Future<List<ArrivalCandidateTrip>> _loadCandidates(
      bool Function(TripEntity trip) include) async {
    final trips = (await _repo.getAllTrips())
        .where((t) => isArrivalTrackingTrip(t) && include(t));
    return [
      for (final trip in trips)
        ArrivalCandidateTrip(
            trip: trip, stops: await _repo.getStopsByTrip(trip.id)),
    ];
  }

  /// 新增標記後呼叫：設定開啟且找到配對時，把地點標記為已到達。
  ///
  /// 回傳配對結果（含距離）供畫面顯示提示；沒有配對、設定關閉或發生錯誤時回傳 null。
  /// 到達時間使用標記的時間。
  Future<ArrivalMatch?> onMarkerCreated(MarkerEntity marker) async {
    try {
      final settings = await _ref.read(tripArrivalSettingsProvider.future);
      if (!settings.enabled) return null;

      final candidates =
          await _loadCandidates((t) => isWithinTripDates(t, marker.createdAt));
      if (candidates.isEmpty) return null;

      final match = findArrivalMatch(
        marker: marker,
        candidateTrips: candidates,
        thresholdMeters: settings.thresholdMeters.toDouble(),
        boundMarkerIds: await _repo.getBoundMarkerIds(),
      );
      if (match == null) return null;

      await _notifier.markStopArrived(
          match.stop.id, marker.id, marker.createdAt, ArrivalSource.auto);
      return match;
    } catch (e, st) {
      debugPrint('自動判定到達失敗（不影響標記儲存）：$e\n$st');
      return null;
    }
  }

  /// 新增標記頁儲存成功後呼叫。
  ///
  /// MarkerNotifier.add 不回傳標記（id 在 add 內部產生），
  /// 因此在這裡唯讀查詢剛寫入的那筆：標題、座標、時間（毫秒）都相同，
  /// 且尚未綁定任何地點者；找到後交給 [onMarkerCreated]。
  Future<ArrivalMatch?> onMarkerSaved({
    required String title,
    required double latitude,
    required double longitude,
    required DateTime createdAt,
  }) async {
    try {
      final settings = await _ref.read(tripArrivalSettingsProvider.future);
      if (!settings.enabled) return null; // 關閉時連標記都不讀

      final markers = await _ref.read(arrivalMarkerReaderProvider)();
      final bound = await _repo.getBoundMarkerIds();
      final saved = markers.where((m) =>
          m.title == title &&
          m.latitude == latitude &&
          m.longitude == longitude &&
          m.createdAt.millisecondsSinceEpoch ==
              createdAt.millisecondsSinceEpoch &&
          !bound.contains(m.id));
      if (saved.isEmpty) return null;
      return onMarkerCreated(saved.first);
    } catch (e, st) {
      debugPrint('自動判定到達失敗（不影響標記儲存）：$e\n$st');
      return null;
    }
  }

  /// SnackBar「撤銷」：只還原仍是這次自動判定的結果；回傳是否真的還原
  Future<bool> undo(ArrivalMatch match) async {
    try {
      return await _notifier.revertStopArrival(match.stop.id, match.marker.id);
    } catch (e, st) {
      debugPrint('撤銷自動判定失敗：$e\n$st');
      return false;
    }
  }

  /// 「重新比對標記」預覽：讀取旅程起訖日內的全部標記（唯讀），
  /// 依日期由早到晚逐一配對此旅程的地點。不寫入任何資料。
  /// 旅程狀態為 done 時不比對（回傳空清單）。
  Future<List<ArrivalMatch>> previewRematch(String tripId) async {
    final settings = await _ref.read(tripArrivalSettingsProvider.future);
    final trip = await _repo.getTripById(tripId);
    if (trip == null || !isArrivalTrackingTrip(trip)) return const [];

    final markers = (await _ref.read(arrivalMarkerReaderProvider)())
        .where((m) => isWithinTripDates(trip, m.createdAt))
        .toList();
    if (markers.isEmpty) return const [];

    return planArrivalMatches(
      markers: markers,
      candidateTrips: [
        ArrivalCandidateTrip(
            trip: trip, stops: await _repo.getStopsByTrip(trip.id)),
      ],
      thresholdMeters: settings.thresholdMeters.toDouble(),
      boundMarkerIds: await _repo.getBoundMarkerIds(),
    );
  }

  /// 重新比對確認後寫入（只寫使用者勾選的項目）；回傳實際寫入數量
  Future<int> applyRematch(List<ArrivalMatch> selected) =>
      _notifier.applyArrivalMatches(selected);
}
