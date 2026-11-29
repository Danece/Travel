// 旅程資料層測試（TripRepositoryImpl + TripLocalDatasourceImpl）
//
//   a. 旅程、地點、花費的 CRUD
//   b. addStopsFromMarkers 後 markers 逐筆內容不變，重複加入被略過
//   c. 刪除旅程：地點與花費消失，markers 筆數不變
//   d. 刪除被引用的標記：地點仍在，讀取時 marker 關聯為空，DB 中 marker_id 不變
//   e. 未知狀態字串不拋例外

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_local_datasource_impl.dart';
import 'package:travel_mark/features/marker/data/repositories/marker_repository_impl.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/data/datasources/trip_local_datasource_impl.dart';
import 'package:travel_mark/features/trip/data/repositories/trip_repository_impl.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';

void main() {
  late Directory root;
  late DatabaseHelper helper;
  late Database db;
  late TripRepositoryImpl repo;
  late DateTime now;
  var idCounter = 0;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('travel_mark_trip_');
    helper = DatabaseHelper.forPath(p.join(root.path, 'travel_mark.db'),
        factory: databaseFactoryFfi);
    db = await helper.database;
    now = DateTime(2026, 11, 29, 10, 0, 0, 123, 456);
    idCounter = 0;
    repo = TripRepositoryImpl(
      TripLocalDatasourceImpl(helper),
      clock: () => now,
      idGenerator: () => 'gen-${idCounter++}',
    );
  });

  tearDown(() async {
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  // ── 測試資料 ────────────────────────────────────────────────────────────────

  TripEntity trip(String id, {DateTime? start}) => TripEntity(
        id: id,
        name: '旅程 $id',
        country: 'Japan',
        startDate: start ?? DateTime(2026, 12, 1),
        endDate: (start ?? DateTime(2026, 12, 1)).add(const Duration(days: 4)),
        budget: 50000,
        currency: 'JPY',
        note: '備註',
        createdAt: DateTime(2026, 11, 1, 8, 30),
        updatedAt: DateTime(2026, 11, 1, 8, 30),
      );

  TripStopEntity stop(String id, String tripId, {int day = 0}) =>
      TripStopEntity(
        id: id,
        tripId: tripId,
        dayIndex: day,
        name: '地點 $id',
        latitude: 35.6586,
        longitude: 139.7454,
        plannedTime: '09:30',
        category: 'attraction',
        budget: 1500,
        note: '地點備註',
      );

  TripExpenseEntity expense(String id, String tripId,
          {String? stopId, DateTime? at}) =>
      TripExpenseEntity(
        id: id,
        tripId: tripId,
        stopId: stopId,
        amount: 1200,
        category: 'food',
        note: '拉麵',
        spentAt: at ?? DateTime(2026, 12, 1, 12),
      );

  /// 以原始 SQL 寫入標記（測試準備資料用，不經過也不修改標記寫入程式）
  Future<void> seedMarkers(int n) async {
    for (var i = 0; i < n; i++) {
      await db.insert('markers', {
        'id': 'm$i',
        'title': '標記 $i',
        'country': 'Japan',
        'created_at': DateTime(2024, 1, 1 + i).millisecondsSinceEpoch,
        'latitude': 35.0 + i,
        'longitude': 139.0 + i,
        'rating': 1 + i % 5,
        'note': '標記備註 $i',
        'photo_paths': '["/old/device/photos/$i.jpg"]',
        'category': i.isEven ? 'food' : 'shopping',
        'weather_condition': i.isEven ? 'Clear' : null,
        'temperature': i.isEven ? 20.5 : null,
      });
    }
  }

  /// 透過既有的標記 repository 「讀取」標記
  Future<List<MarkerEntity>> readMarkers() async {
    final list =
        await MarkerRepositoryImpl(MarkerLocalDatasourceImpl(helper))
            .getAllMarkers();
    return list..sort((a, b) => a.id.compareTo(b.id));
  }

  Future<List<Map<String, Object?>>> rawRows(String table) =>
      db.query(table, orderBy: 'id');

  Future<int> count(String table) async =>
      (await db.rawQuery('SELECT COUNT(*) AS c FROM $table')).first['c']! as int;

  // ══════════════════════════════════════════════════════════════════════════
  // a. CRUD
  // ══════════════════════════════════════════════════════════════════════════

  group('a. 旅程 CRUD', () {
    test('create / getById / getAll / update / delete', () async {
      final t1 = trip('t1', start: DateTime(2026, 12, 1));
      final t2 = trip('t2', start: DateTime(2027, 1, 10));
      await repo.createTrip(t1);
      await repo.createTrip(t2);

      expect(await repo.getTripById('t1'), t1);
      expect(await repo.getTripById('missing'), isNull);
      // 依開始日期新到舊
      expect((await repo.getAllTrips()).map((t) => t.id), ['t2', 't1']);

      final updated = await repo.updateTrip(
          t1.copyWith(name: '改名', status: TripStatus.ongoing, budget: null));
      expect(updated.updatedAt, now, reason: 'updatedAt 由 repository 設定');
      final read = await repo.getTripById('t1');
      expect(read, updated);
      expect(read!.budget, isNull);
      expect(read.createdAt, t1.createdAt, reason: 'createdAt 不變');

      await repo.deleteTrip('t1');
      expect(await repo.getTripById('t1'), isNull);
      expect((await repo.getAllTrips()).map((t) => t.id), ['t2']);
    });

    test('結束日早於開始日 → ArgumentError，且不寫入', () async {
      final bad = trip('bad').copyWith(endDate: DateTime(2026, 11, 1));
      expect(() => repo.createTrip(bad), throwsArgumentError);
      expect(await count('trips'), 0);
    });

    test('更新不存在的旅程 → StateError', () async {
      await expectLater(repo.updateTrip(trip('ghost')), throwsStateError);
    });
  });

  group('a. 地點 CRUD 與排序', () {
    setUp(() async => repo.createTrip(trip('t1')));

    test('addStop 依序排在該天最後，各天獨立計算', () async {
      final a = await repo.addStop(stop('a', 't1').copyWith(sortOrder: 99));
      final b = await repo.addStop(stop('b', 't1'));
      final c = await repo.addStop(stop('c', 't1', day: 1));
      final d = await repo.addStop(stop('d', 't1'));

      expect([a.sortOrder, b.sortOrder, d.sortOrder], [0, 1, 2],
          reason: '傳入的 sortOrder 被忽略');
      expect(c.sortOrder, 0);

      final stops = await repo.getStopsByTrip('t1');
      expect(stops.map((s) => s.id), ['a', 'b', 'd', 'c']);
      expect(stops.first, a, reason: '讀回內容與寫入一致');
    });

    test('updateStop：抵達狀態、時間、來源寫入後讀回一致', () async {
      final s = await repo.addStop(stop('a', 't1'));
      final arrived = s.copyWith(
        status: StopStatus.arrived,
        arrivedAt: DateTime(2026, 12, 1, 10, 15),
        arrivalSource: ArrivalSource.auto,
        plannedTime: null,
      );
      await repo.updateStop(arrived);

      expect((await repo.getStopsByTrip('t1')).single, arrived);
      await expectLater(
          repo.updateStop(stop('ghost', 't1')), throwsStateError);
    });

    test('reorderStops：依指定順序重排；id 不完整時不做任何變更', () async {
      for (final id in ['a', 'b', 'c']) {
        await repo.addStop(stop(id, 't1'));
      }
      await repo.addStop(stop('other-day', 't1', day: 1));

      await repo.reorderStops('t1', 0, ['c', 'a', 'b']);
      var day0 = (await repo.getStopsByTrip('t1')).where((s) => s.dayIndex == 0);
      expect(day0.map((s) => s.id), ['c', 'a', 'b']);
      expect(day0.map((s) => s.sortOrder), [0, 1, 2]);

      for (final bad in [
        ['c', 'a'], // 少一個
        ['c', 'a', 'b', 'other-day'], // 混入別天
        ['c', 'a', 'a'], // 重複
        ['c', 'a', 'x'], // 不存在
      ]) {
        await expectLater(
            repo.reorderStops('t1', 0, bad), throwsArgumentError,
            reason: '$bad');
      }
      day0 = (await repo.getStopsByTrip('t1')).where((s) => s.dayIndex == 0);
      expect(day0.map((s) => s.id), ['c', 'a', 'b'], reason: '失敗時順序不變');
    });

    group('updateStopMovingDay（transaction 內移動到新 Day）', () {
      /// 某天的 sort_order（依順序）
      Future<List<int>> orders(int day) async => [
            for (final s in await repo.getStopsByTrip('t1'))
              if (s.dayIndex == day) s.sortOrder,
          ];

      setUp(() async {
        await repo.addStop(stop('a', 't1')); // Day 1: a
        await repo.addStop(stop('b', 't1')); // Day 1: b
        for (final id in ['x', 'y', 'z']) {
          await repo.addStop(stop(id, 't1', day: 1)); // Day 2: x y z
        }
      });

      test('移到新 Day：排在最後，該天 sort_order 不重複', () async {
        final a = (await repo.getStopsByTrip('t1')).firstWhere((s) => s.id == 'a');

        final moved = await repo.updateStopMovingDay(
            a.copyWith(dayIndex: 1, sortOrder: 0, name: '改名'));

        expect(moved.sortOrder, 3, reason: '傳入的 sortOrder 被忽略，排在 x y z 之後');
        final day2 = (await repo.getStopsByTrip('t1')).where((s) => s.dayIndex == 1);
        expect(day2.map((s) => s.id), ['x', 'y', 'z', 'a']);
        expect(day2.last.name, '改名', reason: '其他欄位在同一次寫入中更新');
        final o = await orders(1);
        expect(o.toSet(), hasLength(o.length), reason: 'sort_order 不重複');
        expect(o.last, o.reduce((m, v) => v > m ? v : m), reason: '新地點是最後');
      });

      test('Day 沒變：sort_order 照傳入值', () async {
        final b = (await repo.getStopsByTrip('t1')).firstWhere((s) => s.id == 'b');
        final saved = await repo.updateStopMovingDay(b.copyWith(note: 'x'));
        expect(saved.sortOrder, b.sortOrder);
        expect(await orders(0), [0, 1]);
      });

      test('同時把兩個地點移到同一天：sort_order 不重複且都在最後', () async {
        final stops = await repo.getStopsByTrip('t1');
        final a = stops.firstWhere((s) => s.id == 'a');
        final b = stops.firstWhere((s) => s.id == 'b');

        final results = await Future.wait([
          repo.updateStopMovingDay(a.copyWith(dayIndex: 1)),
          repo.updateStopMovingDay(b.copyWith(dayIndex: 1)),
        ]);

        expect(results.map((s) => s.sortOrder).toSet(), {3, 4});
        expect(await orders(1), [0, 1, 2, 3, 4]);
        expect(await orders(0), isEmpty);
      });

      test('地點不存在 → StateError，不寫入任何資料', () async {
        final before = await rawRows('trip_stops');
        await expectLater(
          repo.updateStopMovingDay(stop('ghost', 't1', day: 1)),
          throwsStateError,
        );
        expect(await rawRows('trip_stops'), equals(before));
      });
    });

    test('deleteStop：地點刪除，關聯花費保留且 stopId 變為 null', () async {
      await repo.addStop(stop('a', 't1'));
      await repo.addExpense(expense('e1', 't1', stopId: 'a'));

      await repo.deleteStop('a');

      expect(await repo.getStopsByTrip('t1'), isEmpty);
      final e = (await repo.getExpensesByTrip('t1')).single;
      expect(e.stopId, isNull);
    });
  });

  group('a. 花費 CRUD', () {
    setUp(() async => repo.createTrip(trip('t1')));

    test('add / getByTrip（依時間）/ update / delete', () async {
      final late = expense('late', 't1', at: DateTime(2026, 12, 3, 20));
      final early = expense('early', 't1', at: DateTime(2026, 12, 1, 8));
      await repo.addExpense(late);
      await repo.addExpense(early);

      expect(await repo.getExpensesByTrip('t1'), [early, late]);

      final changed = early.copyWith(amount: 980.5, note: null, category: null);
      await repo.updateExpense(changed);
      expect((await repo.getExpensesByTrip('t1')).first, changed);

      await repo.deleteExpense('late');
      expect(await repo.getExpensesByTrip('t1'), [changed]);
      await expectLater(
          repo.updateExpense(expense('ghost', 't1')), throwsStateError);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // b. 從標記挑選
  // ══════════════════════════════════════════════════════════════════════════

  test('b. addStopsFromMarkers：複製欄位、markers 逐筆不變、重複加入被略過', () async {
    await seedMarkers(5);
    await repo.createTrip(trip('t1'));
    await repo.addStop(stop('manual', 't1')); // 該天已有一個地點
    final markersBefore = await rawRows('markers');
    final markers = await readMarkers();

    final first = await repo.addStopsFromMarkers('t1', 0, markers.sublist(0, 3));

    expect(first.skipped, 0);
    expect(first.added, hasLength(3));
    for (final (i, s) in first.added.indexed) {
      final m = markers[i];
      expect(s.name, m.title);
      expect(s.latitude, m.latitude);
      expect(s.longitude, m.longitude);
      expect(s.category, m.category);
      expect(s.sourceMarkerId, m.id);
      expect(s.markerId, isNull, reason: '不寫 marker_id');
      expect(s.status, StopStatus.pending);
      expect(s.sortOrder, i + 1, reason: '排在既有地點之後');
    }

    // 重複：m1、m2 已加入過；m3 在同一批出現兩次；m0 加到另一天也算重複
    final second = await repo.addStopsFromMarkers(
        't1', 0, [markers[1], markers[2], markers[3], markers[3], markers[4]]);
    expect(second.added.map((s) => s.sourceMarkerId), ['m3', 'm4']);
    expect(second.skipped, 3);

    final third = await repo.addStopsFromMarkers('t1', 1, [markers[0]]);
    expect(third.added, isEmpty);
    expect(third.skipped, 1);

    // 另一趟旅程可以加入同一個標記
    await repo.createTrip(trip('t2'));
    expect((await repo.addStopsFromMarkers('t2', 0, [markers[0]])).added,
        hasLength(1));

    // markers 逐筆、逐欄完全不變
    expect(await rawRows('markers'), equals(markersBefore));
    expect(await rawRows('trip_stops').then((r) => r.length), 1 + 5 + 1);
  });

  test('b-2. addStopsFromMarkers 中途失敗時整批不寫入（transaction）', () async {
    await seedMarkers(3);
    final markers = await readMarkers();
    await repo.createTrip(trip('t1'));

    // id 產生器固定回傳同一個值：第 1 筆成功、第 2 筆主鍵衝突
    final dupRepo = TripRepositoryImpl(TripLocalDatasourceImpl(helper),
        idGenerator: () => 'same-id');
    await expectLater(
        dupRepo.addStopsFromMarkers('t1', 0, markers), throwsA(anything));
    expect(await count('trip_stops'), 0, reason: '第 1 筆也要一起回滾');

    // 旅程不存在 → 外鍵失敗，同樣不留下任何資料
    await expectLater(
        repo.addStopsFromMarkers('no-such-trip', 0, markers), throwsA(anything));
    expect(await count('trip_stops'), 0);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // c. 刪除旅程
  // ══════════════════════════════════════════════════════════════════════════

  test('c. 刪除旅程：其地點與花費消失、其他旅程不受影響、markers 筆數不變', () async {
    await seedMarkers(3);
    final markers = await readMarkers();
    await repo.createTrip(trip('t1'));
    await repo.createTrip(trip('t2'));
    await repo.addStopsFromMarkers('t1', 0, markers);
    await repo.addStop(stop('s-t1', 't1'));
    await repo.addStop(stop('s-t2', 't2'));
    await repo.addExpense(expense('e-t1', 't1', stopId: 's-t1'));
    await repo.addExpense(expense('e-t2', 't2'));

    await repo.deleteTrip('t1');

    expect(await repo.getStopsByTrip('t1'), isEmpty);
    expect(await repo.getExpensesByTrip('t1'), isEmpty);
    expect((await rawRows('trip_stops')).map((r) => r['id']), ['s-t2']);
    expect((await rawRows('trip_expenses')).map((r) => r['id']), ['e-t2']);
    expect(await count('markers'), 3);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // d. 刪除被引用的標記
  // ══════════════════════════════════════════════════════════════════════════

  test('d. 刪除被引用的標記：地點仍在、讀取時 markerId 為 null、DB 的 marker_id 不變',
      () async {
    await seedMarkers(2);
    await repo.createTrip(trip('t1'));
    final s = await repo.addStop(stop('s1', 't1'));
    final kept = await repo.addStop(stop('s2', 't1'));
    await repo.updateStop(s.copyWith(markerId: 'm0')); // 抵達後關聯到標記 m0
    await repo.updateStop(kept.copyWith(markerId: 'm1'));
    expect((await repo.getStopsByTrip('t1')).first.markerId, 'm0');

    // 透過既有標記刪除方法刪掉 m0（標記寫入程式未修改）
    await MarkerLocalDatasourceImpl(helper).delete('m0');

    final stops = await repo.getStopsByTrip('t1');
    expect(stops.map((s) => s.id), ['s1', 's2'], reason: '地點仍在');
    expect(stops[0].markerId, isNull, reason: '標記已刪除 → 關聯視為空');
    expect(stops[1].markerId, 'm1', reason: '其他地點的關聯不受影響');

    final raw = await db.query('trip_stops',
        columns: ['marker_id'], where: 'id = ?', whereArgs: ['s1']);
    expect(raw.single['marker_id'], 'm0', reason: '資料庫內容不被改動');
  });

  // ══════════════════════════════════════════════════════════════════════════
  // e. 未知狀態字串
  // ══════════════════════════════════════════════════════════════════════════

  group('e. 未知狀態字串不拋例外，退回預設值', () {
    test('enum.fromDb', () {
      expect(TripStatus.fromDb('cancelled'), TripStatus.planning);
      expect(TripStatus.fromDb(null), TripStatus.planning);
      expect(TripStatus.fromDb('done'), TripStatus.done);
      expect(StopStatus.fromDb('teleported'), StopStatus.pending);
      expect(StopStatus.fromDb(42), StopStatus.pending);
      expect(StopStatus.fromDb('skipped'), StopStatus.skipped);
      expect(ArrivalSource.fromDb(null), isNull);
      expect(ArrivalSource.fromDb('gps'), ArrivalSource.manual);
      expect(ArrivalSource.fromDb('auto'), ArrivalSource.auto);
    });

    test('從資料庫讀取含未知狀態的列', () async {
      await db.insert('trips', {
        'id': 't1',
        'name': '未來版本寫入的旅程',
        'start_date': '2026-12-01',
        'end_date': '2026-12-02',
        'status': 'cancelled',
        'created_at': '2026-11-29T00:00:00.000',
        'updated_at': 'not-a-date',
      });
      await db.insert('trip_stops', {
        'id': 's1',
        'trip_id': 't1',
        'day_index': 0,
        'name': 'x',
        'latitude': 35,
        'longitude': 139,
        'status': 'teleported',
        'arrival_source': 'gps',
        'arrived_at': 'garbage',
      });

      final t = (await repo.getAllTrips()).single;
      expect(t.status, TripStatus.planning);
      expect(t.updatedAt, DateTime.fromMillisecondsSinceEpoch(0));

      final s = (await repo.getStopsByTrip('t1')).single;
      expect(s.status, StopStatus.pending);
      expect(s.arrivalSource, ArrivalSource.manual);
      expect(s.arrivedAt, isNull);
      expect(s.latitude, 35.0, reason: 'REAL 欄位寫入整數也能讀成 double');
    });
  });
}
