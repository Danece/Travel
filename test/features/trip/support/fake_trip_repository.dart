// 畫面測試共用：記憶體版的 TripRepository 與假的標記 Notifier
//
// 行為比照真實的 TripRepositoryImpl（新增排在該天最後、重複來源標記略過、
// 更新不存在的資料拋 StateError），但不碰資料庫。

import 'dart:async';

import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/domain/entities/add_stops_result.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/domain/repositories/trip_repository.dart';

class FakeTripRepository implements TripRepository {
  final trips = <String, TripEntity>{};
  final stops = <String, TripStopEntity>{};
  final deletedTripIds = <String>[];
  final updatedTrips = <TripEntity>[];
  final reorderCalls = <(String, int, List<String>)>[];
  final addFromMarkersCalls = <(String, int, List<String>)>[];
  var _nextId = 0;

  /// 模擬「編輯途中旅程已被刪除」
  bool throwStateErrorOnUpdate = false;

  // ── 旅程 ────────────────────────────────────────────────────────────────

  @override
  Future<void> createTrip(TripEntity trip) async => trips[trip.id] = trip;

  @override
  Future<TripEntity> updateTrip(TripEntity trip) async {
    if (throwStateErrorOnUpdate || !trips.containsKey(trip.id)) {
      throw StateError('找不到旅程 ${trip.id}');
    }
    updatedTrips.add(trip);
    return trips[trip.id] = trip;
  }

  /// 設定後，deleteTrip 會等到它完成才真正刪除（用來測試「刪除期間不可重複點擊」）
  Completer<void>? deleteGate;
  int deleteCalls = 0;

  @override
  Future<void> deleteTrip(String id) async {
    deleteCalls++;
    if (deleteGate != null) await deleteGate!.future;
    if (!trips.containsKey(id)) throw StateError('找不到旅程 $id');
    deletedTripIds.add(id);
    trips.remove(id);
    stops.removeWhere((_, s) => s.tripId == id);
  }

  @override
  Future<List<TripEntity>> getAllTrips() async => trips.values.toList()
    ..sort((a, b) => b.startDate.compareTo(a.startDate));

  @override
  Future<TripEntity?> getTripById(String id) async => trips[id];

  // ── 地點 ────────────────────────────────────────────────────────────────

  int _nextOrder(String tripId, int day) =>
      stops.values
          .where((s) => s.tripId == tripId && s.dayIndex == day)
          .fold<int>(-1, (m, s) => s.sortOrder > m ? s.sortOrder : m) +
      1;

  @override
  Future<List<TripStopEntity>> getStopsByTrip(String tripId) async =>
      stops.values.where((s) => s.tripId == tripId).toList()
        ..sort((a, b) => a.dayIndex != b.dayIndex
            ? a.dayIndex.compareTo(b.dayIndex)
            : a.sortOrder.compareTo(b.sortOrder));

  @override
  Future<TripStopEntity> addStop(TripStopEntity stop) async {
    final placed =
        stop.copyWith(sortOrder: _nextOrder(stop.tripId, stop.dayIndex));
    return stops[placed.id] = placed;
  }

  @override
  Future<void> updateStop(TripStopEntity stop) async {
    if (!stops.containsKey(stop.id)) throw StateError('找不到地點 ${stop.id}');
    stops[stop.id] = stop;
  }

  @override
  Future<TripStopEntity> updateStopMovingDay(TripStopEntity stop) async {
    final stored = stops[stop.id];
    if (stored == null) throw StateError('找不到地點 ${stop.id}');
    final placed = stored.dayIndex == stop.dayIndex
        ? stop
        : stop.copyWith(sortOrder: _nextOrder(stop.tripId, stop.dayIndex));
    return stops[stop.id] = placed;
  }

  @override
  Future<void> deleteStop(String stopId) async {
    stops.remove(stopId);
    // 比照資料庫 ON DELETE SET NULL：花費保留、關聯清空
    for (final e in expenses.values.where((e) => e.stopId == stopId).toList()) {
      expenses[e.id] = e.copyWith(stopId: null);
    }
  }

  @override
  Future<void> reorderStops(String tripId, int day, List<String> ids) async {
    reorderCalls.add((tripId, day, List.of(ids)));
    for (final (i, id) in ids.indexed) {
      stops[id] = stops[id]!.copyWith(sortOrder: i);
    }
  }

  @override
  Future<AddStopsResult> addStopsFromMarkers(
      String tripId, int day, List<MarkerEntity> markers) async {
    addFromMarkersCalls.add((tripId, day, [for (final m in markers) m.id]));
    final seen = {
      for (final s in stops.values)
        if (s.tripId == tripId && s.sourceMarkerId != null) s.sourceMarkerId!,
    };
    final added = <TripStopEntity>[];
    var skipped = 0;
    for (final m in markers) {
      if (!seen.add(m.id)) {
        skipped++;
        continue;
      }
      final stop = TripStopEntity(
        id: 'from-${m.id}-${_nextId++}',
        tripId: tripId,
        dayIndex: day,
        name: m.title,
        latitude: m.latitude,
        longitude: m.longitude,
        category: m.category,
        sourceMarkerId: m.id,
        status: StopStatus.pending,
        sortOrder: _nextOrder(tripId, day),
      );
      stops[stop.id] = stop;
      added.add(stop);
    }
    return AddStopsResult(added: added, skipped: skipped);
  }

  // ── 到達狀態（比照 TripRepositoryImpl 的規則）────────────────────────────

  /// 依時間順序記錄寫入呼叫（測試確認「沒有寫入」用）
  final statusWrites = <String>[];

  @override
  Future<TripStopEntity> markStopArrived(String stopId, String markerId,
      DateTime arrivedAt, ArrivalSource source) async {
    final s = stops[stopId];
    if (s == null) throw StateError('找不到地點 $stopId');
    if (s.status != StopStatus.pending) throw StateError('只能從 pending 變更');
    if (stops.values.any((o) => o.markerId == markerId)) {
      throw StateError('標記已綁定');
    }
    statusWrites.add('arrived:$stopId');
    return stops[stopId] = s.copyWith(
        status: StopStatus.arrived,
        markerId: markerId,
        arrivedAt: arrivedAt,
        arrivalSource: source);
  }

  @override
  Future<TripStopEntity?> revertStopArrival(
      String stopId, String expectedMarkerId) async {
    final s = stops[stopId];
    if (s == null ||
        s.markerId != expectedMarkerId ||
        s.status != StopStatus.arrived ||
        s.arrivalSource != ArrivalSource.auto) {
      return null;
    }
    statusWrites.add('revert:$stopId');
    return stops[stopId] = s.copyWith(
        status: StopStatus.pending,
        markerId: null,
        arrivedAt: null,
        arrivalSource: null);
  }

  @override
  Future<TripStopEntity> setStopStatus(String stopId, StopStatus status) async {
    final s = stops[stopId];
    if (s == null) throw StateError('找不到地點 $stopId');
    statusWrites.add('${status.name}:$stopId');
    final arrived = status == StopStatus.arrived;
    return stops[stopId] = s.copyWith(
      status: status,
      arrivedAt: arrived ? DateTime(2026, 12, 2, 10) : null,
      arrivalSource: arrived ? ArrivalSource.manual : null,
      markerId: arrived ? s.markerId : null,
    );
  }

  @override
  Future<Set<String>> getBoundMarkerIds() async => {
        for (final s in stops.values)
          if (s.markerId != null) s.markerId!,
      };

  // ── 花費（不存在時拋 StateError，比照 TripRepositoryImpl）──────────────────
  final expenses = <String, TripExpenseEntity>{};

  @override
  Future<void> addExpense(TripExpenseEntity e) async => expenses[e.id] = e;

  @override
  Future<void> updateExpense(TripExpenseEntity e) async {
    if (!expenses.containsKey(e.id)) throw StateError('找不到花費 ${e.id}');
    expenses[e.id] = e;
  }

  @override
  Future<void> deleteExpense(String id) async {
    if (expenses.remove(id) == null) throw StateError('找不到花費 $id');
  }

  @override
  Future<List<TripExpenseEntity>> getExpensesByTrip(String t) async =>
      expenses.values.where((e) => e.tripId == t).toList()
        ..sort((a, b) => a.spentAt.compareTo(b.spentAt));
}

/// 假的標記 Notifier：回傳固定清單；任何寫入方法被呼叫都會記錄並拋出，
/// 用來確認旅程畫面只「讀取」標記
class FakeMarkerNotifier extends MarkerNotifier {
  FakeMarkerNotifier(this.markers);

  final List<MarkerEntity> markers;
  static final writeCalls = <String>[];

  @override
  Future<List<MarkerEntity>> build() async => markers;

  Never _forbidden(String name) {
    writeCalls.add(name);
    throw StateError('旅程畫面不可呼叫標記寫入方法：$name');
  }

  @override
  Future<void> add({
    required String title,
    required String country,
    required double latitude,
    required double longitude,
    required int rating,
    DateTime? createdAt,
    String note = '',
    List<String> photoPaths = const [],
    String category = 'attraction',
    String? weatherCondition,
    String? weatherDescription,
    double? temperature,
    int? humidity,
    String? weatherIcon,
  }) =>
      _forbidden('add');

  @override
  Future<void> edit(MarkerEntity marker) => _forbidden('edit');

  @override
  Future<void> remove(String id) => _forbidden('remove');

  @override
  Future<void> search({
    String? title,
    List<String>? countries,
    int? minRating,
    DateTime? startDate,
    DateTime? endDate,
    List<String>? categories,
  }) =>
      _forbidden('search');
}

TripEntity testTrip(
  String id, {
  String? name,
  DateTime? start,
  DateTime? end,
  TripStatus status = TripStatus.planning,
  String? country = 'Japan',
  double? budget = 80000,
}) =>
    TripEntity(
      id: id,
      name: name ?? '旅程 $id',
      country: country,
      startDate: start ?? DateTime(2026, 12, 1),
      endDate: end ?? DateTime(2026, 12, 3),
      budget: budget,
      currency: 'JPY',
      status: status,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );

TripStopEntity testStop(
  String id,
  String tripId,
  int day, {
  String? time,
  String? category,
  String? markerId,
  String? sourceMarkerId,
  StopStatus status = StopStatus.pending,
  int order = 0,
  double? budget = 1500,
}) =>
    TripStopEntity(
      id: id,
      tripId: tripId,
      dayIndex: day,
      name: '地點 $id',
      latitude: 35,
      longitude: 139,
      plannedTime: time,
      category: category,
      markerId: markerId,
      sourceMarkerId: sourceMarkerId,
      status: status,
      sortOrder: order,
      budget: budget,
    );

MarkerEntity testMarker(
  String id, {
  String? title,
  String country = 'Japan',
  String category = 'food',
}) =>
    MarkerEntity(
      id: id,
      title: title ?? '標記 $id',
      country: country,
      createdAt: DateTime(2024),
      latitude: 35,
      longitude: 139,
      rating: 4,
      category: category,
    );
