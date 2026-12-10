// 停靠點跨天移動與排序的資料一致性（v1.7.2）
//
//   - 跨天移動：兩天的 sort_order 連續，到達狀態、到達時間、來源、標記關聯不變
//   - 編輯內容帶著較舊的狀態欄位（或標記已刪除、讀取時 markerId 為 null）也不會覆蓋
//   - transaction 中途拋出例外：資料庫（trip_stops / trips / markers / trip_expenses）與操作前完全相同
//   - 同天重排、刪除、新增（含從標記挑選）後排序連續，重排不改狀態欄位
//   - 既有重複 / 跳號的 sort_order：讀取不崩潰、順序固定，讀取時不改寫資料庫
//
// 測試資料庫為暫存檔（sqflite_common_ffi），不碰任何實機資料。

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/data/datasources/trip_local_datasource_impl.dart';
import 'package:travel_mark/features/trip/data/repositories/trip_repository_impl.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/domain/services/trip_summary.dart';

void main() {
  late Directory root;
  late DatabaseHelper helper;
  late Database db;
  late TripRepositoryImpl repo;

  /// 要在哪個步驟拋出例外（null 表示不拋）
  String? failAt;
  var idCounter = 0;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('travel_mark_stop_order_');
    helper = DatabaseHelper.forPath(p.join(root.path, 'travel_mark.db'),
        factory: databaseFactoryFfi);
    db = await helper.database;
    failAt = null;
    idCounter = 0;
    repo = TripRepositoryImpl(
      TripLocalDatasourceImpl(helper, debugFailpoint: (step) async {
        if (step == failAt) throw StateError('模擬中途失敗：$step');
      }),
      idGenerator: () => 'gen-${idCounter++}',
    );

    // ── 測試資料（以原始 SQL 寫入，方便控制每個欄位）──────────────────────
    for (final m in ['m1', 'm2']) {
      await db.insert('markers', {
        'id': m,
        'title': '標記 $m',
        'country': 'Japan',
        'created_at': DateTime(2026, 12, 1).millisecondsSinceEpoch,
        'latitude': 35.0,
        'longitude': 139.0,
        'rating': 5,
      });
    }
    await db.insert('trips', {
      'id': 't',
      'name': '東京',
      'country': 'Japan',
      'start_date': '2026-12-01',
      'end_date': '2026-12-05',
      'budget': 50000.0,
      'currency': 'JPY',
      'created_at': '2026-11-01T08:30:00.000',
      'updated_at': '2026-11-01T08:30:00.000',
    });
    Future<void> stop(String id, int day, int order,
        {String status = 'pending',
        String? arrivedAt,
        String? source,
        String? markerId,
        String? sourceMarkerId}) =>
        db.insert('trip_stops', {
          'id': id,
          'trip_id': 't',
          'day_index': day,
          'name': '地點 $id',
          'latitude': 35.6,
          'longitude': 139.7,
          'planned_time': '09:00',
          'category': 'food',
          'budget': 800.0,
          'note': '備註 $id',
          'status': status,
          'arrived_at': arrivedAt,
          'arrival_source': source,
          'marker_id': markerId,
          'source_marker_id': sourceMarkerId,
          'sort_order': order,
        });
    // Day 1：a（待前往）、b（自動到達，綁定 m1，來源標記 m1）、c（略過）
    await stop('a', 0, 0);
    await stop('b', 0, 1,
        status: 'arrived',
        arrivedAt: '2026-12-01T10:15:30.123456',
        source: 'auto',
        markerId: 'm1',
        sourceMarkerId: 'm1');
    await stop('c', 0, 2, status: 'skipped');
    // Day 2：x（手動到達，綁定 m2）、y
    await stop('x', 1, 0,
        status: 'arrived',
        arrivedAt: '2026-12-02T09:00:00.000',
        source: 'manual',
        markerId: 'm2');
    await stop('y', 1, 1);
    // 花費關聯到 b
    await db.insert('trip_expenses', {
      'id': 'e1',
      'trip_id': 't',
      'stop_id': 'b',
      'amount': 1200.0,
      'spent_at': '2026-12-01T12:00:00.000',
    });
  });

  tearDown(() async {
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  // ── 輔助 ──────────────────────────────────────────────────────────────────

  Future<List<Map<String, Object?>>> rows(String table) =>
      db.query(table, orderBy: 'id');

  /// 四張表的完整內容
  Future<Map<String, List<Map<String, Object?>>>> snapshot() async => {
        for (final t in ['trip_stops', 'trips', 'markers', 'trip_expenses'])
          t: await rows(t),
      };

  /// 某天的 (id, sort_order)，依讀取順序
  Future<List<(String, int)>> day(int d) async => [
        for (final s in await repo.getStopsByTrip('t'))
          if (s.dayIndex == d) (s.id, s.sortOrder),
      ];

  Future<Map<String, Object?>> raw(String id) async =>
      (await db.query('trip_stops', where: 'id = ?', whereArgs: [id])).single;

  /// 除了 day_index / sort_order 之外的欄位
  Map<String, Object?> withoutOrder(Map<String, Object?> r) =>
      Map.of(r)..remove('day_index')..remove('sort_order');

  Future<TripStopEntity> read(String id) async =>
      (await repo.getStopsByTrip('t')).singleWhere((s) => s.id == id);

  // ══════════════════════════════════════════════════════════════════════════

  group('跨天移動', () {
    test('兩天的順序連續；到達狀態、時間、來源、標記關聯與其他欄位不變', () async {
      final before = await snapshot();
      final bBefore = await raw('b');

      final moved = await repo.updateStopMovingDay(
          (await read('b')).copyWith(dayIndex: 1, sortOrder: 0));

      expect(await day(0), [('a', 0), ('c', 1)], reason: '來源天補上空位');
      expect(await day(1), [('x', 0), ('y', 1), ('b', 2)], reason: '移到目標天最後');
      expect(moved.dayIndex, 1);
      expect(moved.sortOrder, 2);

      final bAfter = await raw('b');
      expect(withoutOrder(bAfter), withoutOrder(bBefore),
          reason: 'status / arrived_at / arrival_source / marker_id / '
              'source_marker_id 與其他欄位都不變');
      expect(moved.status, StopStatus.arrived);
      expect(moved.markerId, 'm1');
      expect(moved.arrivalSource, ArrivalSource.auto);

      // 其他地點只有 sort_order 可能變動
      for (final id in ['a', 'c', 'x', 'y']) {
        final old = before['trip_stops']!.singleWhere((r) => r['id'] == id);
        expect(withoutOrder(await raw(id)), withoutOrder(old), reason: id);
      }
      // 旅程、標記、花費完全不變
      final after = await snapshot();
      for (final t in ['trips', 'markers', 'trip_expenses']) {
        expect(after[t], before[t], reason: t);
      }
    });

    test('畫面上的資料較舊（狀態已變）：移動不會用舊狀態覆蓋資料庫', () async {
      final stale = await read('a'); // 待前往
      await repo.setStopStatus('a', StopStatus.skipped); // 之後被改成略過

      await repo.updateStopMovingDay(
          stale.copyWith(dayIndex: 1, name: '改名'));

      final a = await raw('a');
      expect(a['status'], 'skipped', reason: '沿用資料庫中的狀態');
      expect(a['name'], '改名', reason: '可編輯欄位照常寫入');
      expect(a['day_index'], 1);
    });

    test('關聯的標記已刪除（讀取時 markerId 為 null）：移動後資料庫的 marker_id 不被清空',
        () async {
      await db.delete('markers', where: 'id = ?', whereArgs: ['m1']);
      final b = await read('b');
      expect(b.markerId, isNull, reason: '前提：讀取時關聯為空');

      await repo.updateStopMovingDay(b.copyWith(dayIndex: 2));

      expect((await raw('b'))['marker_id'], 'm1');
      expect((await raw('b'))['source_marker_id'], 'm1');
    });

    test('同天編輯：不改 sort_order（忽略傳入值）', () async {
      await repo.updateStopMovingDay(
          (await read('c')).copyWith(sortOrder: 0, note: '新備註'));
      expect(await day(0), [('a', 0), ('b', 1), ('c', 2)]);
      expect((await raw('c'))['note'], '新備註');
    });

    test('移到空的一天：成為該天第 1 個（sort_order 0）', () async {
      await repo.updateStopMovingDay((await read('a')).copyWith(dayIndex: 4));
      expect(await day(4), [('a', 0)]);
      expect(await day(0), [('b', 0), ('c', 1)]);
    });
  });

  group('中途拋出例外：資料庫與操作前完全相同', () {
    Future<void> expectRolledBack(
        String step, Future<void> Function() action) async {
      final before = await snapshot();
      failAt = step;
      await expectLater(action(), throwsStateError);
      failAt = null;
      expect(await snapshot(), before, reason: step);
    }

    test('跨天移動：寫入移動列之後', () async {
      await expectRolledBack('move:afterUpdate', () async {
        await repo.updateStopMovingDay((await read('b')).copyWith(dayIndex: 1));
      });
    });

    test('跨天移動：整理來源天之後、整理目標天之前', () async {
      await expectRolledBack('move:afterSourceCompact', () async {
        await repo.updateStopMovingDay((await read('a')).copyWith(dayIndex: 1));
      });
    });

    test('刪除：刪除之後、整理排序之前', () async {
      await expectRolledBack('delete:afterDelete', () => repo.deleteStop('a'));
    });

    test('新增：寫入之後、整理排序之前', () async {
      await expectRolledBack(
          'insert:afterInsert',
          () => repo.addStop(const TripStopEntity(
              id: 'new',
              tripId: 't',
              dayIndex: 0,
              name: '新地點',
              latitude: 35.0,
              longitude: 139.0)));
    });

    test('同天重排：寫入第一筆之後', () async {
      await expectRolledBack(
          'reorder:afterFirst', () => repo.reorderStops('t', 0, ['c', 'a', 'b']));
    });
  });

  group('同天重排、刪除、新增後排序連續', () {
    test('重排：順序連續，且不改 arrived_at、status、arrival_source', () async {
      final before = {for (final id in ['a', 'b', 'c']) id: await raw(id)};

      await repo.reorderStops('t', 0, ['c', 'a', 'b']);

      expect(await day(0), [('c', 0), ('a', 1), ('b', 2)]);
      for (final id in ['a', 'b', 'c']) {
        expect(withoutOrder(await raw(id)), withoutOrder(before[id]!),
            reason: id);
      }
    });

    test('刪除：該天排序連續；關聯花費的 stop_id 變為 null', () async {
      await repo.deleteStop('a');
      expect(await day(0), [('b', 0), ('c', 1)]);

      await repo.deleteStop('b');
      expect(await day(0), [('c', 0)]);
      expect((await rows('trip_expenses')).single['stop_id'], isNull);

      // 已不存在的地點：不拋例外、不改任何資料（與原本相同）
      final before = await snapshot();
      await repo.deleteStop('ghost');
      expect(await snapshot(), before);
    });

    test('新增：排在最後；該天原本跳號時一併整理為連續', () async {
      // Day 3 既有跳號：0、5、9
      for (final (id, o) in [('p', 0), ('q', 5), ('r', 9)]) {
        await db.insert('trip_stops', {
          'id': id,
          'trip_id': 't',
          'day_index': 2,
          'name': id,
          'latitude': 35.0,
          'longitude': 139.0,
          'sort_order': o,
        });
      }

      final added = await repo.addStop(const TripStopEntity(
          id: 'n1', tripId: 't', dayIndex: 2, name: 'n1', latitude: 1, longitude: 1));
      expect(added.sortOrder, 3);
      expect(await day(2), [('p', 0), ('q', 1), ('r', 2), ('n1', 3)]);
    });

    test('從標記挑選新增：依序排在最後、排序連續，略過已加入的標記', () async {
      MarkerEntity marker(String id) => MarkerEntity(
          id: id,
          title: '標記 $id',
          country: 'Japan',
          createdAt: DateTime(2026, 12, 1),
          latitude: 35.0,
          longitude: 139.0,
          rating: 5);

      // m1 已是 b 的來源標記 → 略過；m2、m3 加入
      final result = await repo.addStopsFromMarkers(
          't', 0, [marker('m1'), marker('m2'), marker('m3')]);

      expect(result.skipped, 1);
      expect([for (final s in result.added) s.sortOrder], [3, 4]);
      expect(await day(0),
          [('a', 0), ('b', 1), ('c', 2), ('gen-0', 3), ('gen-1', 4)]);
    });
  });

  group('既有重複 sort_order', () {
    setUp(() async {
      // Day 4：r(0)、p(1)、q(1) —— p、q 重複
      for (final (id, o) in [('q', 1), ('p', 1), ('r', 0)]) {
        await db.insert('trip_stops', {
          'id': id,
          'trip_id': 't',
          'day_index': 3,
          'name': id,
          'latitude': 35.0,
          'longitude': 139.0,
          'sort_order': o,
        });
      }
    });

    test('讀取不崩潰，順序固定（sort_order 再依 id），且讀取時不改寫資料庫', () async {
      final before = await snapshot();

      for (var i = 0; i < 3; i++) {
        expect(await day(3), [('r', 0), ('p', 1), ('q', 1)]);
      }
      expect(
          [
            for (final s in unachievedStops(await repo.getStopsByTrip('t')))
              if (s.dayIndex == 3) s.id
          ],
          ['r', 'p', 'q']);

      expect(await snapshot(), before, reason: '讀取時不可改寫資料庫');
    });

    test('之後對該天的操作會順便整理為連續（只改 sort_order）', () async {
      await repo.updateStopMovingDay((await read('a')).copyWith(dayIndex: 3));
      expect(await day(3), [('r', 0), ('p', 1), ('q', 2), ('a', 3)]);
    });
  });
}
