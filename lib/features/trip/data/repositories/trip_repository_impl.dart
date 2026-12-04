import 'package:uuid/uuid.dart';

import '../../../marker/domain/entities/marker_entity.dart';
import '../../domain/entities/add_stops_result.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_expense_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/repositories/trip_repository.dart';
import '../datasources/trip_local_datasource.dart';
import '../models/trip_expense_model.dart';
import '../models/trip_model.dart';
import '../models/trip_stop_model.dart';

class TripRepositoryImpl implements TripRepository {
  TripRepositoryImpl(
    this._datasource, {
    DateTime Function()? clock,
    String Function()? idGenerator,
  })  : _clock = clock ?? DateTime.now,
        _newId = idGenerator ?? const Uuid().v4;

  final TripLocalDatasource _datasource;
  final DateTime Function() _clock;
  final String Function() _newId;

  // ══════════════════════════════════════════════════════════════════════════
  // 旅程
  // ══════════════════════════════════════════════════════════════════════════

  static void _validateDates(TripEntity trip) {
    if (trip.endDate.isBefore(trip.startDate)) {
      throw ArgumentError('旅程結束日期不可早於開始日期');
    }
  }

  @override
  Future<void> createTrip(TripEntity trip) {
    _validateDates(trip);
    return _datasource.insertTrip(TripModel.fromEntity(trip));
  }

  @override
  Future<TripEntity> updateTrip(TripEntity trip) async {
    _validateDates(trip);
    final updated = trip.copyWith(updatedAt: _clock());
    final count = await _datasource.updateTrip(TripModel.fromEntity(updated));
    if (count == 0) throw StateError('找不到旅程 ${trip.id}');
    return updated;
  }

  @override
  Future<void> deleteTrip(String id) async {
    final count = await _datasource.deleteTrip(id);
    if (count == 0) throw StateError('找不到旅程 $id');
  }

  @override
  Future<List<TripEntity>> getAllTrips() async =>
      (await _datasource.getAllTrips()).map((m) => m.toEntity()).toList();

  @override
  Future<TripEntity?> getTripById(String id) async =>
      (await _datasource.getTripById(id))?.toEntity();

  // ══════════════════════════════════════════════════════════════════════════
  // 地點
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Future<TripStopEntity> addStop(TripStopEntity stop) async =>
      (await _datasource.insertStopAtEnd(TripStopModel.fromEntity(stop)))
          .toEntity();

  @override
  Future<void> updateStop(TripStopEntity stop) async {
    final count = await _datasource.updateStop(TripStopModel.fromEntity(stop));
    if (count == 0) throw StateError('找不到地點 ${stop.id}');
  }

  @override
  Future<TripStopEntity> updateStopMovingDay(TripStopEntity stop) async {
    final placed = await _datasource
        .updateStopMovingDay(TripStopModel.fromEntity(stop));
    if (placed == null) throw StateError('找不到地點 ${stop.id}');
    return placed.toEntity();
  }

  @override
  Future<void> deleteStop(String stopId) => _datasource.deleteStop(stopId);

  @override
  Future<void> reorderStops(
          String tripId, int dayIndex, List<String> orderedIds) =>
      _datasource.reorderStops(tripId, dayIndex, orderedIds);

  @override
  Future<List<TripStopEntity>> getStopsByTrip(String tripId) async =>
      (await _datasource.getStopsByTrip(tripId))
          .map((m) => m.toEntity())
          .toList();

  /// 只讀取傳入的 [markers]（不查詢、不寫入 markers 表），複製成計畫地點
  @override
  Future<AddStopsResult> addStopsFromMarkers(
      String tripId, int dayIndex, List<MarkerEntity> markers) async {
    final result = await _datasource.insertStopsFromMarkers(
      tripId,
      dayIndex,
      [
        for (final m in markers)
          (
            markerId: m.id,
            name: m.title,
            latitude: m.latitude,
            longitude: m.longitude,
            category: m.category,
          ),
      ],
      _newId,
    );
    return AddStopsResult(
      added: result.added.map((m) => m.toEntity()).toList(),
      skipped: result.skipped,
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 到達狀態
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Future<TripStopEntity> markStopArrived(String stopId, String markerId,
          DateTime arrivedAt, ArrivalSource source) async =>
      (await _datasource.markStopArrived(
              stopId, markerId, arrivedAt, source.name))
          .toEntity();

  @override
  Future<TripStopEntity?> revertStopArrival(
          String stopId, String expectedMarkerId) async =>
      (await _datasource.revertStopArrival(stopId, expectedMarkerId))
          ?.toEntity();

  @override
  Future<TripStopEntity> setStopStatus(String stopId, StopStatus status) async {
    final arrived = status == StopStatus.arrived;
    final saved = await _datasource.writeStopStatus(
      stopId,
      status: status.name,
      arrivedAt: arrived ? _clock() : null,
      arrivalSource: arrived ? ArrivalSource.manual.name : null,
      // 已到達（手動）保留 marker_id；略過 / 待前往清空
      clearMarkerId: !arrived,
    );
    return saved.toEntity();
  }

  @override
  Future<Set<String>> getBoundMarkerIds() => _datasource.getBoundMarkerIds();

  // ══════════════════════════════════════════════════════════════════════════
  // 花費
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Future<void> addExpense(TripExpenseEntity expense) =>
      _datasource.insertExpense(TripExpenseModel.fromEntity(expense));

  @override
  Future<void> updateExpense(TripExpenseEntity expense) async {
    final count =
        await _datasource.updateExpense(TripExpenseModel.fromEntity(expense));
    if (count == 0) throw StateError('找不到花費 ${expense.id}');
  }

  @override
  Future<void> deleteExpense(String expenseId) async {
    final count = await _datasource.deleteExpense(expenseId);
    if (count == 0) throw StateError('找不到花費 $expenseId');
  }

  @override
  Future<List<TripExpenseEntity>> getExpensesByTrip(String tripId) async =>
      (await _datasource.getExpensesByTrip(tripId))
          .map((m) => m.toEntity())
          .toList();
}
