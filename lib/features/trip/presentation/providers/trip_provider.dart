import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/preferences_service.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../../data/datasources/trip_local_datasource_impl.dart';
import '../../data/repositories/trip_repository_impl.dart';
import '../../domain/entities/add_stops_result.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_expense_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/repositories/trip_repository.dart';
import '../../domain/services/arrival_matcher.dart';
import '../../domain/services/arrival_time.dart';

part 'trip_provider.g.dart';

// ── dependency provider ─────────────────────────────────────────────────────

/// 測試時可用 overrideWithValue 換成指向暫存資料庫的 repository
@Riverpod(keepAlive: true)
TripRepository tripRepository(Ref ref) =>
    TripRepositoryImpl(TripLocalDatasourceImpl(DatabaseHelper.instance));

// ── 讀取 providers ──────────────────────────────────────────────────────────

/// 全部旅程（依開始日期新到舊）
@riverpod
Future<List<TripEntity>> tripList(Ref ref) =>
    ref.watch(tripRepositoryProvider).getAllTrips();

/// 單一旅程；找不到時為 null
@riverpod
Future<TripEntity?> tripDetail(Ref ref, String tripId) =>
    ref.watch(tripRepositoryProvider).getTripById(tripId);

/// 某旅程的全部地點（依天數、順序）
@riverpod
Future<List<TripStopEntity>> tripStops(Ref ref, String tripId) =>
    ref.watch(tripRepositoryProvider).getStopsByTrip(tripId);

/// 某旅程的全部花費（依時間）
@riverpod
Future<List<TripExpenseEntity>> tripExpenses(Ref ref, String tripId) =>
    ref.watch(tripRepositoryProvider).getExpensesByTrip(tripId);

/// 還原備份等「整個資料庫被取代」的情況使用：重新整理所有旅程相關 provider
void invalidateAllTripProviders(Ref ref) {
  ref.invalidate(tripListProvider);
  ref.invalidate(tripDetailProvider);
  ref.invalidate(tripStopsProvider);
  ref.invalidate(tripExpensesProvider);
}

// ── TripNotifier：所有寫入操作 ─────────────────────────────────────────────
//
// 每次寫入成功後：
//   1. 呼叫與標記異動相同的 PreferencesService.setHasUnbackedChanges(true)
//   2. invalidate 受影響的讀取 provider
// keepAlive：避免 UI 尚未 listen 時 notifier 在非同步操作途中被釋放。

@Riverpod(keepAlive: true)
class TripNotifier extends _$TripNotifier {
  @override
  void build() {}

  TripRepository get _repo => ref.read(tripRepositoryProvider);

  /// 寫入成功後的共同處理
  Future<void> _afterWrite(
    String tripId, {
    bool list = false,
    bool detail = false,
    bool stops = false,
    bool expenses = false,
  }) async {
    await PreferencesService.instance.setHasUnbackedChanges(true);
    if (list) ref.invalidate(tripListProvider);
    if (detail) ref.invalidate(tripDetailProvider(tripId));
    if (stops) ref.invalidate(tripStopsProvider(tripId));
    if (expenses) ref.invalidate(tripExpensesProvider(tripId));
  }

  // ── 旅程 ────────────────────────────────────────────────────────────────

  Future<TripEntity> createTrip({
    required String name,
    required DateTime startDate,
    required DateTime endDate,
    String? country,
    double? budget,
    String currency = 'TWD',
    TripStatus status = TripStatus.planning,
    String? note,
  }) async {
    final now = DateTime.now();
    final trip = TripEntity(
      id: const Uuid().v4(),
      name: name,
      country: country,
      startDate: startDate,
      endDate: endDate,
      budget: budget,
      currency: currency,
      status: status,
      note: note,
      createdAt: now,
      updatedAt: now,
    );
    await _repo.createTrip(trip);
    await _afterWrite(trip.id, list: true, detail: true);
    return trip;
  }

  Future<TripEntity> updateTrip(TripEntity trip) async {
    final updated = await _repo.updateTrip(trip);
    await _afterWrite(trip.id, list: true, detail: true);
    return updated;
  }

  /// 刪除旅程（地點與花費由外鍵連動刪除）
  Future<void> deleteTrip(String tripId) async {
    await _repo.deleteTrip(tripId);
    await _afterWrite(tripId,
        list: true, detail: true, stops: true, expenses: true);
  }

  // ── 地點 ────────────────────────────────────────────────────────────────

  /// 新增地點，排在該天最後
  Future<TripStopEntity> addStop({
    required String tripId,
    required int dayIndex,
    required String name,
    required double latitude,
    required double longitude,
    String? plannedTime,
    String? category,
    double? budget,
    String? note,
  }) async {
    final stop = await _repo.addStop(TripStopEntity(
      id: const Uuid().v4(),
      tripId: tripId,
      dayIndex: dayIndex,
      name: name,
      latitude: latitude,
      longitude: longitude,
      plannedTime: plannedTime,
      category: category,
      budget: budget,
      note: note,
      status: StopStatus.pending,
    ));
    await _afterWrite(tripId, stops: true);
    return stop;
  }

  /// 更新地點。若所在 Day 改變，排到新那一天的最後（忽略傳入的 sortOrder）；
  /// 地點已不存在時拋出 StateError。回傳實際寫入的內容。
  /// 「讀取目前 Day → 計算新位置 → 寫入 → 整理兩天的排序」由 repository
  /// 在同一個 transaction 內完成；到達狀態與標記關聯不會被編輯內容覆蓋。
  Future<TripStopEntity> updateStop(TripStopEntity stop) async {
    final saved = await _repo.updateStopMovingDay(stop);
    await _afterWrite(stop.tripId, stops: true);
    return saved;
  }

  /// 刪除地點；關聯的花費 stop_id 會被設為 NULL，所以花費也要重新整理
  Future<void> deleteStop({
    required String tripId,
    required String stopId,
  }) async {
    await _repo.deleteStop(stopId);
    await _afterWrite(tripId, stops: true, expenses: true);
  }

  Future<void> reorderStops(
      String tripId, int dayIndex, List<String> orderedIds) async {
    await _repo.reorderStops(tripId, dayIndex, orderedIds);
    await _afterWrite(tripId, stops: true);
  }

  /// 從標記挑選加入地點（只讀標記）。
  /// 全部被略過、沒有實際新增時不算異動，不設定備份旗標。
  Future<AddStopsResult> addStopsFromMarkers(
      String tripId, int dayIndex, List<MarkerEntity> markers) async {
    final result = await _repo.addStopsFromMarkers(tripId, dayIndex, markers);
    if (result.added.isNotEmpty) {
      await _afterWrite(tripId, stops: true);
    }
    return result;
  }

  // ── 到達狀態 ────────────────────────────────────────────────────────────

  /// 地點標記為已到達並綁定標記（只允許從 pending 變更，否則拋 StateError）
  Future<TripStopEntity> markStopArrived(
    String stopId,
    String markerId,
    DateTime arrivedAt,
    ArrivalSource source,
  ) async {
    final saved =
        await _repo.markStopArrived(stopId, markerId, arrivedAt, source);
    await _afterWrite(saved.tripId, stops: true);
    return saved;
  }

  /// 撤銷自動判定；回傳是否真的還原（條件不符時不寫入、不設定備份旗標）
  Future<bool> revertStopArrival(String stopId, String expectedMarkerId) async {
    final reverted = await _repo.revertStopArrival(stopId, expectedMarkerId);
    if (reverted == null) return false;
    await _afterWrite(reverted.tripId, stops: true);
    return true;
  }

  /// 手動切換地點狀態（已到達 / 略過 / 待前往）
  Future<TripStopEntity> setStopStatus(String stopId, StopStatus status) async {
    final saved = await _repo.setStopStatus(stopId, status);
    await _afterWrite(saved.tripId, stops: true);
    return saved;
  }

  /// 「重新比對標記」確認後逐筆寫入（自動到達）。
  /// 到達時間依 [arrivalTimeFor]：標記日期是今天 → [now]；否則 → 標記日期的 00:00。
  /// 預覽之後資料已被改動（例如地點已不是 pending）的項目略過；回傳實際寫入的數量。
  Future<int> applyArrivalMatches(List<ArrivalMatch> matches,
      {required DateTime now}) async {
    var applied = 0;
    final tripIds = <String>{};
    for (final m in matches) {
      try {
        await _repo.markStopArrived(m.stop.id, m.marker.id,
            arrivalTimeFor(m.marker.createdAt, now), ArrivalSource.auto);
        applied++;
        tripIds.add(m.stop.tripId);
      } on StateError {
        // 狀態已改變：略過這一筆
      }
    }
    for (final id in tripIds) {
      await _afterWrite(id, stops: true);
    }
    return applied;
  }

  // ── 花費 ────────────────────────────────────────────────────────────────

  Future<TripExpenseEntity> addExpense({
    required String tripId,
    required double amount,
    required DateTime spentAt,
    String? stopId,
    String? category,
    String? note,
  }) async {
    final expense = TripExpenseEntity(
      id: const Uuid().v4(),
      tripId: tripId,
      stopId: stopId,
      amount: amount,
      category: category,
      note: note,
      spentAt: spentAt,
    );
    await _repo.addExpense(expense);
    await _afterWrite(tripId, expenses: true);
    // 記下最近記帳的旅程，首頁「記一筆」有多個進行中旅程時預設選取
    await PreferencesService.instance.setLastExpenseTripId(tripId);
    return expense;
  }

  Future<void> updateExpense(TripExpenseEntity expense) async {
    await _repo.updateExpense(expense);
    await _afterWrite(expense.tripId, expenses: true);
  }

  Future<void> deleteExpense({
    required String tripId,
    required String expenseId,
  }) async {
    await _repo.deleteExpense(expenseId);
    await _afterWrite(tripId, expenses: true);
  }
}
