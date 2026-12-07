import 'package:sqflite/sqflite.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/utils/country_normalizer.dart';
import '../../../marker/data/datasources/marker_table.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../models/trip_expense_model.dart';
import '../models/trip_model.dart';
import '../models/trip_stop_model.dart';
import 'trip_local_datasource.dart';
import 'trip_tables.dart';

// 注意：本檔對 markers 表只有 getStopsByTrip 的 LEFT JOIN（唯讀），
// 不得對 markers 做任何 INSERT / UPDATE / DELETE。

class TripLocalDatasourceImpl implements TripLocalDatasource {
  const TripLocalDatasourceImpl(this._dbHelper);
  final DatabaseHelper _dbHelper;

  Future<Database> get _db => _dbHelper.database;

  // ══════════════════════════════════════════════════════════════════════════
  // 旅程
  // ══════════════════════════════════════════════════════════════════════════

  /// 寫入資料庫前的共同出口：country 正規化為英文鍵（null / 空白存 NULL；
  /// 查不到對照時保留 trim 後的原字串）
  static Map<String, Object?> _tripToDbMap(TripModel trip) {
    final map = trip.toMap();
    map[TripTable.colCountry] =
        CountryNormalizer.normalize(map[TripTable.colCountry] as String?);
    return map;
  }

  @override
  Future<void> insertTrip(TripModel trip) async {
    final db = await _db;
    await db.insert(TripTable.tableName, _tripToDbMap(trip),
        conflictAlgorithm: ConflictAlgorithm.abort);
  }

  @override
  Future<int> updateTrip(TripModel trip) async {
    final db = await _db;
    return db.update(
      TripTable.tableName,
      _tripToDbMap(trip),
      where: '${TripTable.colId} = ?',
      whereArgs: [trip.entity.id],
    );
  }

  /// 只刪 trips 這一列；地點與花費由外鍵 ON DELETE CASCADE 連動刪除
  @override
  Future<int> deleteTrip(String id) async {
    final db = await _db;
    return db.delete(TripTable.tableName,
        where: '${TripTable.colId} = ?', whereArgs: [id]);
  }

  @override
  Future<List<TripModel>> getAllTrips() async {
    final db = await _db;
    final rows = await db.query(
      TripTable.tableName,
      orderBy: '${TripTable.colStartDate} DESC, ${TripTable.colCreatedAt} DESC',
    );
    return rows.map(TripModel.fromMap).toList();
  }

  @override
  Future<TripModel?> getTripById(String id) async {
    final db = await _db;
    final rows = await db.query(TripTable.tableName,
        where: '${TripTable.colId} = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : TripModel.fromMap(rows.first);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 地點
  // ══════════════════════════════════════════════════════════════════════════

  /// 該天目前最大的 sort_order；沒有地點時為 -1
  static Future<int> _maxSortOrder(
      DatabaseExecutor ex, String tripId, int dayIndex) async {
    final rows = await ex.rawQuery(
      'SELECT COALESCE(MAX(${TripStopTable.colSortOrder}), -1) AS m '
      'FROM ${TripStopTable.tableName} '
      'WHERE ${TripStopTable.colTripId} = ? AND ${TripStopTable.colDayIndex} = ?',
      [tripId, dayIndex],
    );
    return rows.first['m']! as int;
  }

  @override
  Future<TripStopModel> insertStopAtEnd(TripStopModel stop) async {
    final db = await _db;
    return db.transaction((txn) async {
      final next =
          await _maxSortOrder(txn, stop.entity.tripId, stop.entity.dayIndex) + 1;
      final placed = TripStopModel(stop.entity.copyWith(sortOrder: next));
      await txn.insert(TripStopTable.tableName, placed.toMap(),
          conflictAlgorithm: ConflictAlgorithm.abort);
      return placed;
    });
  }

  @override
  Future<int> updateStop(TripStopModel stop) async {
    final db = await _db;
    return db.update(
      TripStopTable.tableName,
      stop.toMap(),
      where: '${TripStopTable.colId} = ?',
      whereArgs: [stop.entity.id],
    );
  }

  /// 讀取、計算位置、寫入都在同一個 transaction 內，
  /// 兩個同時移到同一天的地點不會拿到相同的 sort_order
  @override
  Future<TripStopModel?> updateStopMovingDay(TripStopModel stop) async {
    final db = await _db;
    return db.transaction((txn) async {
      final stored = await txn.query(
        TripStopTable.tableName,
        columns: [TripStopTable.colDayIndex],
        where: '${TripStopTable.colId} = ?',
        whereArgs: [stop.entity.id],
        limit: 1,
      );
      if (stored.isEmpty) return null; // 地點已不存在

      var placed = stop;
      final storedDay = stored.first[TripStopTable.colDayIndex]! as int;
      if (storedDay != stop.entity.dayIndex) {
        // 此地點目前還在舊的那一天，所以不會被算進新那一天的最大值
        final next = await _maxSortOrder(
                txn, stop.entity.tripId, stop.entity.dayIndex) +
            1;
        placed = TripStopModel(stop.entity.copyWith(sortOrder: next));
      }

      await txn.update(
        TripStopTable.tableName,
        placed.toMap(),
        where: '${TripStopTable.colId} = ?',
        whereArgs: [stop.entity.id],
      );
      return placed;
    });
  }

  @override
  Future<void> deleteStop(String stopId) async {
    final db = await _db;
    // 關聯此地點的花費由外鍵 ON DELETE SET NULL 處理
    await db.delete(TripStopTable.tableName,
        where: '${TripStopTable.colId} = ?', whereArgs: [stopId]);
  }

  @override
  Future<void> reorderStops(
      String tripId, int dayIndex, List<String> orderedIds) async {
    final db = await _db;
    await db.transaction((txn) async {
      final existing = (await txn.query(
        TripStopTable.tableName,
        columns: [TripStopTable.colId],
        where:
            '${TripStopTable.colTripId} = ? AND ${TripStopTable.colDayIndex} = ?',
        whereArgs: [tripId, dayIndex],
      ))
          .map((r) => r[TripStopTable.colId]! as String)
          .toSet();

      // 必須恰好是該天的全部地點（不多、不少、不重複），否則不做任何變更
      final requested = orderedIds.toSet();
      if (requested.length != orderedIds.length ||
          requested.length != existing.length ||
          !requested.containsAll(existing)) {
        throw ArgumentError.value(
          orderedIds,
          'orderedIds',
          '必須恰好包含旅程 $tripId 第 $dayIndex 天的全部地點 id',
        );
      }

      for (final (index, id) in orderedIds.indexed) {
        await txn.update(
          TripStopTable.tableName,
          {TripStopTable.colSortOrder: index},
          where: '${TripStopTable.colId} = ?',
          whereArgs: [id],
        );
      }
    });
  }

  /// LEFT JOIN markers（唯讀）判斷 marker_id 指向的標記是否仍存在
  @override
  Future<List<TripStopModel>> getStopsByTrip(String tripId) async {
    final db = await _db;
    final rows = await db.rawQuery(
      'SELECT s.*, m.${MarkerTable.colId} AS ${TripStopTable.aliasLinkedMarkerId} '
      'FROM ${TripStopTable.tableName} s '
      'LEFT JOIN ${MarkerTable.tableName} m '
      '  ON m.${MarkerTable.colId} = s.${TripStopTable.colMarkerId} '
      'WHERE s.${TripStopTable.colTripId} = ? '
      'ORDER BY s.${TripStopTable.colDayIndex}, '
      '  s.${TripStopTable.colSortOrder}, s.${TripStopTable.colId}',
      [tripId],
    );
    return rows.map(TripStopModel.fromMap).toList();
  }

  @override
  Future<({List<TripStopModel> added, int skipped})> insertStopsFromMarkers(
    String tripId,
    int dayIndex,
    List<MarkerStopSource> sources,
    String Function() newId,
  ) async {
    final db = await _db;
    return db.transaction((txn) async {
      // 同一旅程（所有天）中已加入過的來源標記
      final seen = (await txn.query(
        TripStopTable.tableName,
        columns: [TripStopTable.colSourceMarkerId],
        where: '${TripStopTable.colTripId} = ? '
            'AND ${TripStopTable.colSourceMarkerId} IS NOT NULL',
        whereArgs: [tripId],
      ))
          .map((r) => r[TripStopTable.colSourceMarkerId]! as String)
          .toSet();

      var next = await _maxSortOrder(txn, tripId, dayIndex) + 1;
      final added = <TripStopModel>[];
      var skipped = 0;

      for (final source in sources) {
        // Set.add 回傳 false：已存在（含同一批重複）→ 略過
        if (!seen.add(source.markerId)) {
          skipped++;
          continue;
        }
        final stop = TripStopModel(TripStopEntity(
          id: newId(),
          tripId: tripId,
          dayIndex: dayIndex,
          name: source.name,
          latitude: source.latitude,
          longitude: source.longitude,
          category: source.category,
          status: StopStatus.pending,
          sourceMarkerId: source.markerId,
          // 不寫 marker_id：計畫地點與原標記只有「來源」關係，沒有關聯
          markerId: null,
          sortOrder: next++,
        ));
        await txn.insert(TripStopTable.tableName, stop.toMap(),
            conflictAlgorithm: ConflictAlgorithm.abort);
        added.add(stop);
      }
      return (added: added, skipped: skipped);
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 到達狀態（只寫 trip_stops，不碰 markers 表）
  // ══════════════════════════════════════════════════════════════════════════

  /// 讀取單一地點（不 JOIN，markerId 為資料庫中的原始值）
  static Future<TripStopModel?> _readStop(
      DatabaseExecutor ex, String stopId) async {
    final rows = await ex.query(TripStopTable.tableName,
        where: '${TripStopTable.colId} = ?', whereArgs: [stopId], limit: 1);
    return rows.isEmpty ? null : TripStopModel.fromMap(rows.first);
  }

  @override
  Future<TripStopModel> markStopArrived(
      String stopId, String markerId, DateTime arrivedAt, String source) async {
    final db = await _db;
    return db.transaction((txn) async {
      final stored = await _readStop(txn, stopId);
      if (stored == null) throw StateError('找不到地點 $stopId');
      if (stored.entity.status != StopStatus.pending) {
        throw StateError(
            '地點 $stopId 目前為 ${stored.entity.status.name}，只能從 pending 變更為已到達');
      }
      // 一個標記最多綁定一個地點
      final bound = await txn.query(TripStopTable.tableName,
          columns: [TripStopTable.colId],
          where: '${TripStopTable.colMarkerId} = ?',
          whereArgs: [markerId],
          limit: 1);
      if (bound.isNotEmpty) {
        throw StateError('標記 $markerId 已綁定到地點 ${bound.first[TripStopTable.colId]}');
      }
      await txn.update(
        TripStopTable.tableName,
        {
          TripStopTable.colStatus: StopStatus.arrived.name,
          TripStopTable.colMarkerId: markerId,
          TripStopTable.colArrivedAt: arrivedAt.toIso8601String(),
          TripStopTable.colArrivalSource: source,
        },
        where: '${TripStopTable.colId} = ?',
        whereArgs: [stopId],
      );
      return (await _readStop(txn, stopId))!;
    });
  }

  @override
  Future<TripStopModel?> revertStopArrival(
      String stopId, String expectedMarkerId) async {
    final db = await _db;
    return db.transaction((txn) async {
      final stored = await _readStop(txn, stopId);
      // 只撤銷「仍是那次自動判定」的結果；
      // 使用者之後手動改過（略過、待前往、手動已到達）或綁定別的標記時不動任何資料
      if (stored == null ||
          stored.entity.markerId != expectedMarkerId ||
          stored.entity.status != StopStatus.arrived ||
          stored.entity.arrivalSource != ArrivalSource.auto) {
        return null;
      }
      await txn.update(
        TripStopTable.tableName,
        {
          TripStopTable.colStatus: StopStatus.pending.name,
          TripStopTable.colMarkerId: null,
          TripStopTable.colArrivedAt: null,
          TripStopTable.colArrivalSource: null,
        },
        where: '${TripStopTable.colId} = ?',
        whereArgs: [stopId],
      );
      return (await _readStop(txn, stopId))!;
    });
  }

  @override
  Future<TripStopModel> writeStopStatus(
    String stopId, {
    required String status,
    required DateTime? arrivedAt,
    required String? arrivalSource,
    required bool clearMarkerId,
  }) async {
    final db = await _db;
    return db.transaction((txn) async {
      final values = <String, Object?>{
        TripStopTable.colStatus: status,
        TripStopTable.colArrivedAt: arrivedAt?.toIso8601String(),
        TripStopTable.colArrivalSource: arrivalSource,
        if (clearMarkerId) TripStopTable.colMarkerId: null,
      };
      final count = await txn.update(TripStopTable.tableName, values,
          where: '${TripStopTable.colId} = ?', whereArgs: [stopId]);
      if (count == 0) throw StateError('找不到地點 $stopId');
      return (await _readStop(txn, stopId))!;
    });
  }

  @override
  Future<Set<String>> getBoundMarkerIds() async {
    final db = await _db;
    final rows = await db.query(TripStopTable.tableName,
        distinct: true,
        columns: [TripStopTable.colMarkerId],
        where: '${TripStopTable.colMarkerId} IS NOT NULL');
    return {for (final r in rows) r[TripStopTable.colMarkerId]! as String};
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 花費
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Future<void> insertExpense(TripExpenseModel expense) async {
    final db = await _db;
    await db.insert(TripExpenseTable.tableName, expense.toMap(),
        conflictAlgorithm: ConflictAlgorithm.abort);
  }

  @override
  Future<int> updateExpense(TripExpenseModel expense) async {
    final db = await _db;
    return db.update(
      TripExpenseTable.tableName,
      expense.toMap(),
      where: '${TripExpenseTable.colId} = ?',
      whereArgs: [expense.entity.id],
    );
  }

  @override
  Future<int> deleteExpense(String expenseId) async {
    final db = await _db;
    return db.delete(TripExpenseTable.tableName,
        where: '${TripExpenseTable.colId} = ?', whereArgs: [expenseId]);
  }

  @override
  Future<List<TripExpenseModel>> getExpensesByTrip(String tripId) async {
    final db = await _db;
    final rows = await db.query(
      TripExpenseTable.tableName,
      where: '${TripExpenseTable.colTripId} = ?',
      whereArgs: [tripId],
      orderBy:
          '${TripExpenseTable.colSpentAt}, ${TripExpenseTable.colId}',
    );
    return rows.map(TripExpenseModel.fromMap).toList();
  }
}
