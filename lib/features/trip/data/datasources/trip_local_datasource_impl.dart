import 'package:flutter/foundation.dart' show visibleForTesting;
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

// 停靠點排序的一致性規則（v1.7.2）：
//   - 會連動多筆停靠點的操作（跨天移動、刪除、新增、重排）都在單一 transaction 內完成，
//     中途任何例外都整批回復；App 被終止時 SQLite 也不會留下半套結果
//   - 操作後受影響的天，sort_order 重新整理為 0..n-1（[_compactDay]）
//   - 整理排序只寫 sort_order；編輯 / 移動只寫使用者可編輯的欄位與 day_index，
//     不寫 status、arrived_at、arrival_source、marker_id、source_marker_id
//   - 讀取時依 day_index、sort_order、id 排序，既有重複或跳號的資料也有固定順序，
//     讀取時不改寫資料庫

class TripLocalDatasourceImpl implements TripLocalDatasource {
  const TripLocalDatasourceImpl(this._dbHelper, {this.debugFailpoint});
  final DatabaseHelper _dbHelper;

  /// 測試用：在 transaction 內的指定步驟呼叫，可拋出例外模擬中途失敗。
  /// 步驟名稱：'move:afterUpdate'、'move:afterSourceCompact'、
  /// 'delete:afterDelete'、'insert:afterInsert'、'reorder:afterFirst'
  @visibleForTesting
  final Future<void> Function(String step)? debugFailpoint;

  Future<void> _failpoint(String step) async => debugFailpoint?.call(step);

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

  /// 把某天的 sort_order 重新整理為連續的 0..n-1，回傳 id → 新的 sort_order。
  ///
  /// 依目前的 sort_order、id 排序（既有重複或跳號也有固定順序），
  /// 只更新 sort_order 有變動的列，且只寫 sort_order 這一欄。
  static Future<Map<String, int>> _compactDay(
      DatabaseExecutor ex, String tripId, int dayIndex) async {
    final rows = await ex.query(
      TripStopTable.tableName,
      columns: [TripStopTable.colId, TripStopTable.colSortOrder],
      where: '${TripStopTable.colTripId} = ? AND ${TripStopTable.colDayIndex} = ?',
      whereArgs: [tripId, dayIndex],
      orderBy: '${TripStopTable.colSortOrder}, ${TripStopTable.colId}',
    );
    final result = <String, int>{};
    for (final (index, row) in rows.indexed) {
      final id = row[TripStopTable.colId]! as String;
      result[id] = index;
      if (row[TripStopTable.colSortOrder] != index) {
        await ex.update(
          TripStopTable.tableName,
          {TripStopTable.colSortOrder: index},
          where: '${TripStopTable.colId} = ?',
          whereArgs: [id],
        );
      }
    }
    return result;
  }

  /// 讀取單一地點（含 LEFT JOIN markers，與 [getStopsByTrip] 相同的關聯判斷）
  static Future<TripStopModel?> _readStopLinked(
      DatabaseExecutor ex, String stopId) async {
    final rows = await ex.rawQuery(
      'SELECT s.*, m.${MarkerTable.colId} AS ${TripStopTable.aliasLinkedMarkerId} '
      'FROM ${TripStopTable.tableName} s '
      'LEFT JOIN ${MarkerTable.tableName} m '
      '  ON m.${MarkerTable.colId} = s.${TripStopTable.colMarkerId} '
      'WHERE s.${TripStopTable.colId} = ? LIMIT 1',
      [stopId],
    );
    return rows.isEmpty ? null : TripStopModel.fromMap(rows.first);
  }

  /// 編輯地點時可寫入的欄位（使用者在編輯頁可修改的內容）。
  /// 刻意不含 status、arrived_at、arrival_source、marker_id、source_marker_id、
  /// trip_id、sort_order：避免用畫面上較舊的資料覆蓋到達狀態與標記關聯
  /// （例如 marker_id 指向的標記已刪除時，讀取結果的 markerId 為 null，
  /// 不可因此把資料庫中的 marker_id 清空）。
  static Map<String, Object?> _editableColumns(TripStopModel stop) {
    final map = stop.toMap();
    return {
      for (final col in const [
        TripStopTable.colName,
        TripStopTable.colPlannedTime,
        TripStopTable.colLatitude,
        TripStopTable.colLongitude,
        TripStopTable.colCategory,
        TripStopTable.colBudget,
        TripStopTable.colNote,
      ])
        col: map[col],
    };
  }

  @override
  Future<TripStopModel> insertStopAtEnd(TripStopModel stop) async {
    final db = await _db;
    return db.transaction((txn) async {
      final tripId = stop.entity.tripId;
      final day = stop.entity.dayIndex;
      final next = await _maxSortOrder(txn, tripId, day) + 1;
      await txn.insert(TripStopTable.tableName,
          TripStopModel(stop.entity.copyWith(sortOrder: next)).toMap(),
          conflictAlgorithm: ConflictAlgorithm.abort);
      await _failpoint('insert:afterInsert');
      // 該天若原本就有跳號，一併整理為連續；新地點仍在最後
      final orders = await _compactDay(txn, tripId, day);
      return TripStopModel(
          stop.entity.copyWith(sortOrder: orders[stop.entity.id]!));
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

  /// 編輯地點；所在 Day 改變時移到新那一天的最後。
  ///
  /// 讀取目前位置、寫入、整理兩天的排序都在同一個 transaction 內：
  ///   - 兩個同時移到同一天的地點不會拿到相同的 sort_order
  ///   - 中途失敗整批回復，不會出現「兩天都有 / 都沒有」或排序跳號
  /// 只寫可編輯欄位與 day_index / sort_order；
  /// 到達狀態、到達時間、到達來源、marker_id、source_marker_id 一律沿用資料庫中的值。
  /// 回傳寫入後實際的內容（地點已不存在時回傳 null，不寫入任何資料）。
  @override
  Future<TripStopModel?> updateStopMovingDay(TripStopModel stop) async {
    final db = await _db;
    return db.transaction((txn) async {
      final stored = await txn.query(
        TripStopTable.tableName,
        columns: [TripStopTable.colTripId, TripStopTable.colDayIndex],
        where: '${TripStopTable.colId} = ?',
        whereArgs: [stop.entity.id],
        limit: 1,
      );
      if (stored.isEmpty) return null; // 地點已不存在

      final tripId = stored.first[TripStopTable.colTripId]! as String;
      final fromDay = stored.first[TripStopTable.colDayIndex]! as int;
      final toDay = stop.entity.dayIndex;
      final values = _editableColumns(stop);

      if (fromDay != toDay) {
        // 此地點目前還在舊的那一天，所以不會被算進新那一天的最大值
        values[TripStopTable.colDayIndex] = toDay;
        values[TripStopTable.colSortOrder] =
            await _maxSortOrder(txn, tripId, toDay) + 1;
      }

      await txn.update(
        TripStopTable.tableName,
        values,
        where: '${TripStopTable.colId} = ?',
        whereArgs: [stop.entity.id],
      );

      if (fromDay != toDay) {
        await _failpoint('move:afterUpdate');
        // 來源天補上移走後的空位；目標天整理為連續（移入的地點仍在最後）
        await _compactDay(txn, tripId, fromDay);
        await _failpoint('move:afterSourceCompact');
        await _compactDay(txn, tripId, toDay);
      }

      return _readStopLinked(txn, stop.entity.id);
    });
  }

  /// 刪除地點，並在同一個 transaction 內把該天的排序整理為連續。
  /// 關聯此地點的花費由外鍵 ON DELETE SET NULL 處理。
  @override
  Future<void> deleteStop(String stopId) async {
    final db = await _db;
    await db.transaction((txn) async {
      final stored = await txn.query(
        TripStopTable.tableName,
        columns: [TripStopTable.colTripId, TripStopTable.colDayIndex],
        where: '${TripStopTable.colId} = ?',
        whereArgs: [stopId],
        limit: 1,
      );
      if (stored.isEmpty) return; // 已不存在：與原本相同，不視為錯誤

      await txn.delete(TripStopTable.tableName,
          where: '${TripStopTable.colId} = ?', whereArgs: [stopId]);
      await _failpoint('delete:afterDelete');
      await _compactDay(
        txn,
        stored.first[TripStopTable.colTripId]! as String,
        stored.first[TripStopTable.colDayIndex]! as int,
      );
    });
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

      // 只寫 sort_order（不動到達狀態、到達時間、到達來源等欄位）
      for (final (index, id) in orderedIds.indexed) {
        await txn.update(
          TripStopTable.tableName,
          {TripStopTable.colSortOrder: index},
          where: '${TripStopTable.colId} = ?',
          whereArgs: [id],
        );
        if (index == 0) await _failpoint('reorder:afterFirst');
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
      if (added.isEmpty) return (added: added, skipped: skipped);

      // 該天若原本就有跳號，一併整理為連續；新加入的地點依序在最後
      final orders = await _compactDay(txn, tripId, dayIndex);
      return (
        added: [
          for (final s in added)
            TripStopModel(s.entity.copyWith(sortOrder: orders[s.entity.id]!)),
        ],
        skipped: skipped,
      );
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
