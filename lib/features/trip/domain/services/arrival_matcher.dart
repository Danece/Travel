import '../../../../core/utils/geo_utils.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../entities/trip_entity.dart';
import '../entities/trip_status.dart';
import '../entities/trip_stop_entity.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 自動判定到達：標記 ↔ 旅程地點 配對（純函式，不碰資料庫）
// ══════════════════════════════════════════════════════════════════════════════
//
// 候選條件（全部符合才可配對）：
//   1. 旅程狀態為 planning 或 ongoing
//   2. 地點狀態為 pending
//   3. 標記日期（只取日期）落在旅程起訖日內（含頭尾）
//   4. 標記 id ≠ 地點的 source_marker_id（從該標記複製來的地點不算「到達」）
//   5. 標記尚未綁定到任何地點（沒有 trip_stops.marker_id 等於它）
//   6. 距離 ≤ 門檻
// 排序：標記日期 = 地點所在日 者優先 → 距離較近 → sort_order 較小
//      （再依 day_index、地點 id，讓結果固定）
//
// 日期換算：day_index 從 0 起算，旅程開始日為 Day 0。

/// 一趟候選旅程與它的全部地點
class ArrivalCandidateTrip {
  const ArrivalCandidateTrip({required this.trip, required this.stops});

  final TripEntity trip;
  final List<TripStopEntity> stops;
}

/// 配對結果
class ArrivalMatch {
  const ArrivalMatch({
    required this.trip,
    required this.stop,
    required this.marker,
    required this.distanceMeters,
    required this.sameDay,
  });

  final TripEntity trip;
  final TripStopEntity stop;
  final MarkerEntity marker;

  /// 標記與地點的距離（公尺）
  final double distanceMeters;

  /// 標記日期是否正好是地點所在的那一天
  final bool sameDay;
}

/// 只取日期（以 UTC 計算天數差，避免夏令時間造成少一天）
DateTime _dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// [date] 是旅程的第幾天（0 起算）；可能為負數或超出旅程天數
int tripDayOffset(TripEntity trip, DateTime date) =>
    _dateOnly(date).difference(_dateOnly(trip.startDate)).inDays;

/// [date]（只取日期）是否落在旅程起訖日內（含頭尾）
bool isWithinTripDates(TripEntity trip, DateTime date) {
  final d = _dateOnly(date);
  return !d.isBefore(_dateOnly(trip.startDate)) &&
      !d.isAfter(_dateOnly(trip.endDate));
}

/// 可以自動判定到達的旅程狀態
bool isArrivalTrackingTrip(TripEntity trip) =>
    trip.status == TripStatus.planning || trip.status == TripStatus.ongoing;

/// 為單一標記找出最適合的地點；沒有符合條件的地點時回傳 null。
///
/// [boundMarkerIds]：資料庫中已綁定到地點的標記 id（含其他旅程）；
/// 另外也會檢查 [candidateTrips] 內地點的 markerId。
/// [excludedStopIds]：視為已使用的地點（重新比對時，前面的標記已配對到的地點）。
ArrivalMatch? findArrivalMatch({
  required MarkerEntity marker,
  required List<ArrivalCandidateTrip> candidateTrips,
  required double thresholdMeters,
  Set<String> boundMarkerIds = const {},
  Set<String> excludedStopIds = const {},
}) {
  // 條件 5：標記已綁定到任何地點 → 不再配對
  if (boundMarkerIds.contains(marker.id)) return null;
  for (final c in candidateTrips) {
    if (c.stops.any((s) => s.markerId == marker.id)) return null;
  }

  ArrivalMatch? best;
  for (final c in candidateTrips) {
    final trip = c.trip;
    if (!isArrivalTrackingTrip(trip)) continue; // 條件 1
    if (!isWithinTripDates(trip, marker.createdAt)) continue; // 條件 3
    final markerDay = tripDayOffset(trip, marker.createdAt);

    for (final stop in c.stops) {
      if (stop.status != StopStatus.pending) continue; // 條件 2
      if (stop.sourceMarkerId == marker.id) continue; // 條件 4
      if (excludedStopIds.contains(stop.id)) continue;
      final distance = haversineMeters(
          marker.latitude, marker.longitude, stop.latitude, stop.longitude);
      if (distance > thresholdMeters) continue; // 條件 6

      final candidate = ArrivalMatch(
        trip: trip,
        stop: stop,
        marker: marker,
        distanceMeters: distance,
        sameDay: stop.dayIndex == markerDay,
      );
      if (best == null || _isBetter(candidate, best)) best = candidate;
    }
  }
  return best;
}

/// 排序規則：同日優先 → 距離近 → sort_order 小 → day_index 小 → id
bool _isBetter(ArrivalMatch a, ArrivalMatch b) {
  if (a.sameDay != b.sameDay) return a.sameDay;
  if (a.distanceMeters != b.distanceMeters) {
    return a.distanceMeters < b.distanceMeters;
  }
  if (a.stop.sortOrder != b.stop.sortOrder) {
    return a.stop.sortOrder < b.stop.sortOrder;
  }
  if (a.stop.dayIndex != b.stop.dayIndex) {
    return a.stop.dayIndex < b.stop.dayIndex;
  }
  return a.stop.id.compareTo(b.stop.id) < 0;
}

/// 「重新比對標記」：多個標記依日期由早到晚逐一配對。
///
/// 每配對成功一個，就把該地點與該標記視為已使用，
/// 所以一個標記最多一個地點、一個地點最多一個標記。
/// 日期相同時依標記 id 排序，讓結果固定。
List<ArrivalMatch> planArrivalMatches({
  required List<MarkerEntity> markers,
  required List<ArrivalCandidateTrip> candidateTrips,
  required double thresholdMeters,
  Set<String> boundMarkerIds = const {},
}) {
  final sorted = List.of(markers)
    ..sort((a, b) {
      final c = a.createdAt.compareTo(b.createdAt);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  final usedMarkers = Set.of(boundMarkerIds);
  final usedStops = <String>{};
  final matches = <ArrivalMatch>[];
  for (final marker in sorted) {
    final match = findArrivalMatch(
      marker: marker,
      candidateTrips: candidateTrips,
      thresholdMeters: thresholdMeters,
      boundMarkerIds: usedMarkers,
      excludedStopIds: usedStops,
    );
    if (match == null) continue;
    matches.add(match);
    usedMarkers.add(marker.id);
    usedStops.add(match.stop.id);
  }
  return matches;
}
