import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../marker/domain/entities/marker_entity.dart';
import '../../../marker/presentation/providers/marker_provider.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/repositories/trip_repository.dart';
import '../../domain/services/arrival_matcher.dart';
import '../../domain/services/arrival_time.dart';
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

/// 判定當下的時間；測試時可覆寫
final arrivalClockProvider =
    Provider<DateTime Function()>((ref) => DateTime.now);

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
  /// 到達時間依 [arrivalTimeFor]：標記日期是今天 → 判定當下完整時間；
  /// 否則 → 標記日期的 00:00（只有日期）。
  Future<ArrivalMatch?> onMarkerCreated(MarkerEntity marker) async {
    try {
      final settings = await _ref.read(tripArrivalSettingsProvider.future);
      if (!settings.enabled) return null;

      final candidates =
          await _loadCandidates((t) => mayBelongToTrip(t, marker.createdAt));
      if (candidates.isEmpty) return null;

      final match = findArrivalMatch(
        marker: marker,
        candidateTrips: candidates,
        thresholdMeters: settings.thresholdMeters.toDouble(),
        boundMarkerIds: await _repo.getBoundMarkerIds(),
      );
      if (match == null) return null;

      await _notifier.markStopArrived(
        match.stop.id,
        marker.id,
        arrivalTimeFor(marker.createdAt, _ref.read(arrivalClockProvider)()),
        ArrivalSource.auto,
      );
      return await _startTripIfPlanning(match);
    } catch (e, st) {
      debugPrint('自動判定到達失敗（不影響標記儲存）：$e\n$st');
      return null;
    }
  }

  /// 自動判定成功當下，旅程仍為規劃中 → 順帶改為進行中（撤銷時一併復原）。
  /// 只在這裡自動切換；其他時機一律由使用者手動或透過啟動提示切換。
  /// 切換失敗不影響已完成的到達判定，回傳原本的配對結果。
  Future<ArrivalMatch> _startTripIfPlanning(ArrivalMatch match) async {
    try {
      final trip = await _repo.getTripById(match.trip.id);
      if (trip == null || trip.status != TripStatus.planning) return match;
      await _notifier.updateTrip(trip.copyWith(status: TripStatus.ongoing));
      return match.withTripStarted();
    } catch (e, st) {
      debugPrint('自動切換旅程為進行中失敗：$e\n$st');
      return match;
    }
  }

  /// 新增標記頁「儲存前」呼叫：唯讀取得目前全部標記 id。
  ///
  /// MarkerNotifier.add 不回傳標記（id 在 add 內部產生），
  /// 所以以「儲存前後的 id 集合差」辨識剛寫入的那一筆。
  /// 設定關閉或讀取失敗時回傳 null（之後 [onMarkerSaved] 直接略過），不拋例外。
  Future<Set<String>?> snapshotMarkerIds() async {
    try {
      final settings = await _ref.read(tripArrivalSettingsProvider.future);
      if (!settings.enabled) return null; // 關閉時連標記都不讀
      final markers = await _ref.read(arrivalMarkerReaderProvider)();
      return {for (final m in markers) m.id};
    } catch (e, st) {
      debugPrint('讀取標記 id 失敗，本次略過自動判定：$e\n$st');
      return null;
    }
  }

  /// 新增標記頁「儲存成功後」呼叫，[idsBeforeSave] 為 [snapshotMarkerIds] 的結果。
  ///
  /// 再唯讀查詢一次，取「新出現的 id」：恰好一筆才交給 [onMarkerCreated]；
  /// 0 筆或多於 1 筆（例如同時有其他來源寫入）時不猜測，記錄 log 後略過。
  Future<ArrivalMatch?> onMarkerSaved(Set<String>? idsBeforeSave) async {
    if (idsBeforeSave == null) return null;
    try {
      final settings = await _ref.read(tripArrivalSettingsProvider.future);
      if (!settings.enabled) return null;

      final markers = await _ref.read(arrivalMarkerReaderProvider)();
      final added =
          markers.where((m) => !idsBeforeSave.contains(m.id)).toList();
      if (added.length != 1) {
        debugPrint('儲存後新增的標記有 ${added.length} 筆（預期 1 筆），略過自動判定');
        return null;
      }
      return onMarkerCreated(added.single);
    } catch (e, st) {
      debugPrint('自動判定到達失敗（不影響標記儲存）：$e\n$st');
      return null;
    }
  }

  /// SnackBar「撤銷」：只還原仍是這次自動判定的結果；回傳是否真的還原。
  /// 這次判定順帶把旅程改為進行中時，旅程狀態也復原為規劃中
  /// （僅在地點確實還原、且旅程目前仍為進行中時，避免覆蓋使用者之後的手動變更）。
  Future<bool> undo(ArrivalMatch match) async {
    try {
      final reverted =
          await _notifier.revertStopArrival(match.stop.id, match.marker.id);
      if (reverted && match.tripStarted) {
        final trip = await _repo.getTripById(match.trip.id);
        if (trip != null && trip.status == TripStatus.ongoing) {
          await _notifier
              .updateTrip(trip.copyWith(status: TripStatus.planning));
        }
      }
      return reverted;
    } catch (e, st) {
      debugPrint('撤銷自動判定失敗：$e\n$st');
      return false;
    }
  }

  /// 「重新比對標記」預覽：讀取旅程起訖日（前後各寬限 1 天）內的全部標記（唯讀），
  /// 依日期由早到晚逐一配對此旅程的地點。不寫入任何資料。
  /// 旅程狀態為 done 時不比對（回傳空清單）。
  Future<List<ArrivalMatch>> previewRematch(String tripId) async {
    final settings = await _ref.read(tripArrivalSettingsProvider.future);
    final trip = await _repo.getTripById(tripId);
    if (trip == null || !isArrivalTrackingTrip(trip)) return const [];

    final markers = (await _ref.read(arrivalMarkerReaderProvider)())
        .where((m) => mayBelongToTrip(trip, m.createdAt))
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
  Future<int> applyRematch(List<ArrivalMatch> selected) => _notifier
      .applyArrivalMatches(selected, now: _ref.read(arrivalClockProvider)());
}
