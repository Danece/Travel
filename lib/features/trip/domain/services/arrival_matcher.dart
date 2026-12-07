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
//   3. 標記日期（只取日期）落在旅程起訖日內（含頭尾），前後各寬限 1 天
//      （只用於判斷標記是否可能屬於此旅程；同日優先仍以標記本身的日期判斷）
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
    this.viaGrace = false,
    this.tripStarted = false,
  });

  /// 標記為「自動判定時順帶把規劃中的旅程改為進行中」的副本
  ArrivalMatch withTripStarted() => ArrivalMatch(
        trip: trip,
        stop: stop,
        marker: marker,
        distanceMeters: distanceMeters,
        sameDay: sameDay,
        viaGrace: viaGrace,
        tripStarted: true,
      );

  final TripEntity trip;
  final TripStopEntity stop;
  final MarkerEntity marker;

  /// 標記與地點的距離（公尺）
  final double distanceMeters;

  /// 標記日期是否正好是地點所在的那一天
  final bool sameDay;

  /// 標記日期不在旅程起訖日內，是靠前後寬限日才配上的
  final bool viaGrace;

  /// 自動判定成功時旅程仍為規劃中，已順帶改為進行中（撤銷時一併復原）
  final bool tripStarted;
}

/// 只取日期（以 UTC 計算天數差，避免夏令時間造成少一天）
DateTime _dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

/// [date] 是旅程的第幾天（0 起算）；可能為負數或超出旅程天數
int tripDayOffset(TripEntity trip, DateTime date) =>
    _dateOnly(date).difference(_dateOnly(trip.startDate)).inDays;

/// 判斷「標記可能屬於此旅程」時，起訖日前後各寬限的天數。
///
/// 標記時間以毫秒（絕對時刻）儲存，跨時區裝置讀回的本地日期可能差一天；
/// 寬限只用於候選篩選，「同日優先」的排序仍以標記本身的日期為準。
const int kTripDateGraceDays = 1;

/// [date]（只取日期）是否落在旅程起訖日內（含頭尾）；
/// [graceDays] 為起日前、迄日後各放寬的天數
bool isWithinTripDates(TripEntity trip, DateTime date, {int graceDays = 0}) {
  final d = _dateOnly(date);
  final start = _dateOnly(trip.startDate).subtract(Duration(days: graceDays));
  final end = _dateOnly(trip.endDate).add(Duration(days: graceDays));
  return !d.isBefore(start) && !d.isAfter(end);
}

/// 標記日期是否「可能屬於」此旅程：起訖日前後各寬限 [kTripDateGraceDays] 天
bool mayBelongToTrip(TripEntity trip, DateTime markerDate) =>
    isWithinTripDates(trip, markerDate, graceDays: kTripDateGraceDays);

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
    // 條件 3：日期可能屬於此旅程（前後各寬限 1 天）；
    // 寬限日不對應任何 Day，所以不會被當成「同日」
    if (!mayBelongToTrip(trip, marker.createdAt)) continue;
    final viaGrace = !isWithinTripDates(trip, marker.createdAt);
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
        // 寬限日沒有對應的 Day，不會是同日
        sameDay: !viaGrace && stop.dayIndex == markerDay,
        viaGrace: viaGrace,
      );
      if (best == null || _isBetter(candidate, best)) best = candidate;
    }
  }
  return best;
}

/// 排序規則：日期在旅程範圍內（非寬限）優先 → 同日優先 → 距離近
/// → sort_order 小 → day_index 小 → id。
/// 第一條確保加入寬限後，標記日期在旅程範圍內的配對結果與原本相同
/// （例如相鄰兩趟旅程時，不會被另一趟的寬限日搶走）。
bool _isBetter(ArrivalMatch a, ArrivalMatch b) {
  if (a.viaGrace != b.viaGrace) return !a.viaGrace;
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

/// 「重新比對標記」：分兩輪配對，寬限日只當備援。
///
///   第一輪：標記日期落在某趟候選旅程起訖日內（不含寬限）的標記，
///           依日期由早到晚，沿用 [findArrivalMatch] 的規則
///   第二輪：只落在寬限日（起日前一天、結束日後一天）的標記，
///           只能配第一輪結束後仍是待前往的地點；
///           依日期由早到晚處理，每個標記選距離最近、sort_order 較小者
///
/// 兩輪共用「已使用」集合：一個標記最多一個地點、一個地點最多一個標記。
/// 日期相同時依標記 id 排序，讓結果固定。
/// 回傳順序：第一輪結果在前，第二輪（[ArrivalMatch.viaGrace]）在後。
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
  bool inRange(MarkerEntity m) =>
      candidateTrips.any((c) => isWithinTripDates(c.trip, m.createdAt));
  bool inGrace(MarkerEntity m) =>
      !inRange(m) &&
      candidateTrips.any((c) => mayBelongToTrip(c.trip, m.createdAt));

  final usedMarkers = Set.of(boundMarkerIds);
  final usedStops = <String>{};
  final matches = <ArrivalMatch>[];

  void runRound(Iterable<MarkerEntity> round) {
    for (final marker in round) {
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
  }

  runRound(sorted.where(inRange)); // 第一輪：旅程期間內
  runRound(sorted.where(inGrace)); // 第二輪：寬限日備援
  return matches;
}
