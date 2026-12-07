// 自動判定到達與手動狀態：整合測試（sqflite_common_ffi 暫存資料庫）
//
//   c. 配對後 trip_stops 正確，markers 逐筆內容完全不變
//   d. 撤銷：正常還原；使用者已手動改為略過後再撤銷，不動任何資料
//   e. coordinator 發生例外時，標記仍成功儲存
//   f. 設定關閉時不比對
//   h. 手動切換狀態的欄位清除行為
//   另含：只允許從 pending 標記到達、備份旗標、找出剛儲存的標記

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_local_datasource_impl.dart';
import 'package:travel_mark/features/marker/data/repositories/marker_repository_impl.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/data/datasources/trip_local_datasource_impl.dart';
import 'package:travel_mark/features/trip/data/repositories/trip_repository_impl.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/domain/repositories/trip_repository.dart';
import 'package:travel_mark/features/trip/domain/services/arrival_matcher.dart';
import 'package:travel_mark/features/trip/domain/services/arrival_time.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_arrival_coordinator.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_arrival_settings_provider.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

const _lat = 24.75;
const _lng = 121.75;

/// 所有方法都拋出例外的 repository：模擬 coordinator 內部出錯
class _ExplodingTripRepository implements TripRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<Never>.error(StateError('資料庫壞了'));
}

void main() {
  late Directory root;
  late DatabaseHelper helper;
  late Database db;
  late TripRepositoryImpl repo;
  late MarkerRepositoryImpl markerRepo;
  late ProviderContainer container;
  late DateTime now;
  var markerReads = 0;

  setUpAll(sqfliteFfiInit);

  ProviderContainer makeContainer({TripRepository? tripRepo}) =>
      ProviderContainer(overrides: [
        tripRepositoryProvider.overrideWithValue(tripRepo ?? repo),
        markerRepositoryProvider.overrideWithValue(markerRepo),
        arrivalMarkerReaderProvider.overrideWithValue(() {
          markerReads++;
          return markerRepo.getAllMarkers();
        }),
        // 「今天」固定為 now（12/02 18:30）
        arrivalClockProvider.overrideWithValue(() => now),
      ]);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('travel_mark_arrival_');
    helper = DatabaseHelper.forPath(p.join(root.path, 'travel_mark.db'),
        factory: databaseFactoryFfi);
    db = await helper.database;
    now = DateTime(2026, 12, 2, 18, 30);
    markerReads = 0;
    repo = TripRepositoryImpl(TripLocalDatasourceImpl(helper), clock: () => now);
    markerRepo = MarkerRepositoryImpl(MarkerLocalDatasourceImpl(helper));
    container = makeContainer();

    // 旅程 12/01 ~ 12/03（Day 0 ~ 2），兩個地點
    await repo.createTrip(TripEntity(
      id: 't',
      name: '宜蘭',
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 3),
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    ));
    for (final (id, day, dLat) in [('s0', 0, 0.0), ('s1', 1, 0.0005)]) {
      await repo.addStop(TripStopEntity(
          id: id,
          tripId: 't',
          dayIndex: day,
          name: '地點 $id',
          latitude: _lat + dLat,
          longitude: _lng));
    }
  });

  tearDown(() async {
    container.dispose();
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  // ── 工具 ────────────────────────────────────────────────────────────────

  MarkerEntity marker(String id, DateTime at, {double dLat = 0}) =>
      MarkerEntity(
        id: id,
        title: '標記 $id',
        country: 'Taiwan',
        createdAt: at,
        latitude: _lat + dLat,
        longitude: _lng,
        rating: 4,
        note: '備註 $id',
        photoPaths: ['photos/$id.jpg'],
        category: 'food',
        weatherCondition: 'clear',
        temperature: 18.5,
      );

  Future<List<Map<String, Object?>>> rows(String table) =>
      db.query(table, orderBy: 'id');

  Future<Map<String, Object?>> stopRow(String id) async =>
      (await db.query('trip_stops', where: 'id = ?', whereArgs: [id])).single;

  Future<bool> backupFlag() =>
      PreferencesService.instance.getHasUnbackedChanges();

  Future<void> resetBackupFlag() =>
      PreferencesService.instance.setHasUnbackedChanges(false);

  TripArrivalCoordinator coordinator() =>
      container.read(tripArrivalCoordinatorProvider);

  // ── c. 配對 ─────────────────────────────────────────────────────────────

  group('c. 自動判定到達', () {
    test('配對後 trip_stops 正確，markers 逐筆內容完全不變', () async {
      // Day 1（12/02）的標記：在 s0 與 s1 之間，較靠近 s0，但 s1 才是同一天
      final m = marker('m1', DateTime(2026, 12, 2, 9, 15), dLat: 0.0002);
      await markerRepo.insertMarker(m);
      await markerRepo.insertMarker(marker('other', DateTime(2025, 1, 1)));
      final markersBefore = await rows('markers');
      final s0Before = await stopRow('s0');

      final match = await coordinator().onMarkerCreated(m);

      expect(match?.stop.id, 's1', reason: '同日優先');
      expect(match!.sameDay, isTrue);
      expect(match.distanceMeters, closeTo(33.4, 1));

      final s1 = await stopRow('s1');
      expect(s1['status'], 'arrived');
      expect(s1['marker_id'], 'm1');
      expect(s1['arrival_source'], 'auto');
      expect(DateTime.parse(s1['arrived_at']! as String), now,
          reason: '標記日期是今天 → 判定當下的完整時間');
      expect(await stopRow('s0'), s0Before, reason: '其他地點不動');
      expect(await rows('markers'), markersBefore, reason: 'markers 逐筆不變');
      expect(await backupFlag(), isTrue);
    });

    test('過去補記（標記日期不是今天）→ arrived_at 為該日期 00:00（只有日期）',
        () async {
      final m = marker('m1', DateTime(2026, 12, 1, 9, 15)); // 今天是 12/02
      await markerRepo.insertMarker(m);
      await coordinator().onMarkerCreated(m);

      final stored = (await stopRow('s0'))['arrived_at']! as String;
      final arrivedAt = DateTime.parse(stored);
      expect(arrivedAt, DateTime(2026, 12, 1));
      expect(isDateOnly(arrivedAt), isTrue);
      final entity =
          (await repo.getStopsByTrip('t')).firstWhere((s) => s.id == 's0');
      expect(isDateOnly(entity.arrivedAt!), isTrue, reason: '讀回後仍判定為只有日期');
    });

    test('今天建立：arrived_at 有時間資訊（非只有日期）', () async {
      final m = marker('m1', DateTime(2026, 12, 2, 7, 0), dLat: 0.0005);
      await markerRepo.insertMarker(m);
      await coordinator().onMarkerCreated(m);
      final entity =
          (await repo.getStopsByTrip('t')).firstWhere((s) => s.id == 's1');
      expect(entity.arrivedAt, now);
      expect(isDateOnly(entity.arrivedAt!), isFalse);
    });

    test('同一個標記再判定一次不會綁定第二個地點', () async {
      final m = marker('m1', DateTime(2026, 12, 1, 9));
      await markerRepo.insertMarker(m);
      expect((await coordinator().onMarkerCreated(m))?.stop.id, 's0');
      expect(await coordinator().onMarkerCreated(m), isNull);
      expect((await stopRow('s1'))['status'], 'pending');
    });

    test('超出門檻、日期不在旅程內 → 不寫入', () async {
      final far = marker('far', DateTime(2026, 12, 1, 9), dLat: 0.01); // 約 1.1 公里
      // 迄日 12/03，寬限到 12/04；12/05 才算範圍外
      final late = marker('late', DateTime(2026, 12, 5, 9));
      for (final m in [far, late]) {
        await markerRepo.insertMarker(m);
        expect(await coordinator().onMarkerCreated(m), isNull);
      }
      for (final s in await rows('trip_stops')) {
        expect(s['status'], 'pending');
        expect(s['marker_id'], isNull);
      }
    });

    test('只允許從 pending 標記到達；其他狀態拋 StateError 且不寫入', () async {
      await repo.setStopStatus('s0', StopStatus.skipped);
      final before = await stopRow('s0');
      await expectLater(
          repo.markStopArrived('s0', 'm1', now, ArrivalSource.auto),
          throwsStateError);
      expect(await stopRow('s0'), before);
    });
  });

  // ── 以 id 集合差辨識剛儲存的標記 ────────────────────────────────────────

  group('onMarkerSaved：以儲存前後的 id 集合差辨識', () {
    final at = DateTime(2026, 12, 1, 9, 30);

    /// 與新增標記頁相同的流程：儲存前取 id → MarkerNotifier.add → onMarkerSaved
    Future<(Set<String>?, ArrivalMatch?)> saveLikePage() async {
      final before = await coordinator().snapshotMarkerIds();
      await container.read(markerNotifierProvider.notifier).add(
          title: '午餐',
          country: 'Taiwan',
          latitude: _lat,
          longitude: _lng,
          rating: 4,
          createdAt: at);
      return (before, await coordinator().onMarkerSaved(before));
    }

    Future<String> newestIdNotIn(Set<String> ids) async =>
        (await markerRepo.getAllMarkers())
            .singleWhere((m) => !ids.contains(m.id))
            .id;

    test('新增恰好一筆 → 以該 id 判定', () async {
      final (before, match) = await saveLikePage();
      final id = await newestIdNotIn(before!);
      expect(match?.stop.id, 's0');
      expect(match!.marker.id, id);
      expect((await stopRow('s0'))['marker_id'], id);
    });

    test('同標題、同座標、同日期連續建立兩筆：第二筆判定綁定第二筆的 id', () async {
      // 第一筆建立時自動判定關閉 → 未綁定任何地點（舊做法會在此挑錯）
      await container
          .read(tripArrivalSettingsProvider.notifier)
          .setEnabled(false);
      await container.read(markerNotifierProvider.notifier).add(
          title: '午餐', country: 'Taiwan', latitude: _lat, longitude: _lng,
          rating: 4, createdAt: at);
      final firstId = (await markerRepo.getAllMarkers()).single.id;
      await container
          .read(tripArrivalSettingsProvider.notifier)
          .setEnabled(true);

      final (before, match) = await saveLikePage();
      final secondId = await newestIdNotIn(before!);
      expect(secondId, isNot(firstId));
      expect(match!.marker.id, secondId);
      expect((await stopRow('s0'))['marker_id'], secondId);
    });

    test('連續建立兩筆且第一筆已綁定：第二筆綁定第二筆 id 到另一個地點', () async {
      final (_, first) = await saveLikePage();
      final (before2, second) = await saveLikePage();
      final secondId = await newestIdNotIn(before2!);
      expect(first!.stop.id, 's0');
      expect(second!.marker.id, secondId);
      expect(second.stop.id, 's1');
      expect((await stopRow('s1'))['marker_id'], secondId);
    });

    test('新增 0 筆 → 不判定、不拋例外', () async {
      final before = await coordinator().snapshotMarkerIds();
      expect(await coordinator().onMarkerSaved(before), isNull);
      for (final s in await rows('trip_stops')) {
        expect(s['status'], 'pending');
      }
    });

    test('新增多筆（同時有其他來源寫入）→ 不判定、不拋例外', () async {
      final before = await coordinator().snapshotMarkerIds();
      await markerRepo.insertMarker(marker('x', at));
      await markerRepo.insertMarker(marker('y', at));
      expect(await coordinator().onMarkerSaved(before), isNull);
      for (final s in await rows('trip_stops')) {
        expect(s['status'], 'pending');
        expect(s['marker_id'], isNull);
      }
    });

    test('儲存前的 id 讀取失敗（null）→ 不判定', () async {
      await markerRepo.insertMarker(marker('x', at));
      expect(await coordinator().onMarkerSaved(null), isNull);
      expect((await stopRow('s0'))['status'], 'pending');
    });
  });

  // ── d. 撤銷 ─────────────────────────────────────────────────────────────

  group('d. 撤銷', () {
    late MarkerEntity m;

    setUp(() async {
      m = marker('m1', DateTime(2026, 12, 1, 9));
      await markerRepo.insertMarker(m);
    });

    test('正常還原為 pending，清空 marker_id、arrived_at、arrival_source', () async {
      final match = (await coordinator().onMarkerCreated(m))!;
      await resetBackupFlag();

      expect(await coordinator().undo(match), isTrue);
      final s0 = await stopRow('s0');
      expect(s0['status'], 'pending');
      expect(s0['marker_id'], isNull);
      expect(s0['arrived_at'], isNull);
      expect(s0['arrival_source'], isNull);
      expect(await backupFlag(), isTrue);
    });

    test('使用者已手動改為略過後再撤銷 → 不動任何資料、不設備份旗標', () async {
      final match = (await coordinator().onMarkerCreated(m))!;
      await container
          .read(tripNotifierProvider.notifier)
          .setStopStatus('s0', StopStatus.skipped);
      final allBefore = await rows('trip_stops');
      await resetBackupFlag();

      expect(await coordinator().undo(match), isFalse);
      expect(await rows('trip_stops'), allBefore);
      expect(await backupFlag(), isFalse);
    });

    test('使用者改成手動已到達後再撤銷 → 不動任何資料', () async {
      final match = (await coordinator().onMarkerCreated(m))!;
      await repo.setStopStatus('s0', StopStatus.arrived);
      final before = await stopRow('s0');
      expect(await coordinator().undo(match), isFalse);
      expect(await stopRow('s0'), before);
    });

    test('expectedMarkerId 不符 → 不動任何資料', () async {
      await coordinator().onMarkerCreated(m);
      final before = await stopRow('s0');
      expect(await repo.revertStopArrival('s0', 'someone-else'), isNull);
      expect(await stopRow('s0'), before);
    });
  });

  // ── 自動判定帶動旅程狀態（規劃中 → 進行中）──────────────────────────────

  group('f. 自動判定帶動狀態切換與撤銷復原', () {
    late MarkerEntity m;

    setUp(() async {
      m = marker('m1', DateTime(2026, 12, 2, 9), dLat: 0.0005);
      await markerRepo.insertMarker(m);
    });

    Future<TripStatus> tripStatus() async =>
        (await repo.getTripById('t'))!.status;

    test('旅程為規劃中 → 改為進行中並標記 tripStarted；撤銷時一併復原', () async {
      expect(await tripStatus(), TripStatus.planning);
      final match = (await coordinator().onMarkerCreated(m))!;
      expect(match.tripStarted, isTrue);
      expect(await tripStatus(), TripStatus.ongoing);

      expect(await coordinator().undo(match), isTrue);
      expect(await tripStatus(), TripStatus.planning);
      expect((await stopRow('s1'))['status'], 'pending');
    });

    test('旅程已是進行中 → 不切換、tripStarted 為 false；撤銷不動旅程', () async {
      final trip = (await repo.getTripById('t'))!;
      await repo.updateTrip(trip.copyWith(status: TripStatus.ongoing));
      final match = (await coordinator().onMarkerCreated(m))!;
      expect(match.tripStarted, isFalse);
      await coordinator().undo(match);
      expect(await tripStatus(), TripStatus.ongoing);
    });

    test('撤銷前使用者已把旅程改為已完成 → 撤銷只還原地點，不覆蓋旅程狀態', () async {
      final match = (await coordinator().onMarkerCreated(m))!;
      final trip = (await repo.getTripById('t'))!;
      await repo.updateTrip(trip.copyWith(status: TripStatus.done));
      expect(await coordinator().undo(match), isTrue);
      expect(await tripStatus(), TripStatus.done);
    });

    test('地點已被手動改過（撤銷無效）→ 旅程狀態也不復原', () async {
      final match = (await coordinator().onMarkerCreated(m))!;
      await repo.setStopStatus('s1', StopStatus.skipped);
      expect(await coordinator().undo(match), isFalse);
      expect(await tripStatus(), TripStatus.ongoing);
    });

    test('重新比對不會自動切換旅程狀態', () async {
      final preview = await coordinator().previewRematch('t');
      await coordinator().applyRematch(preview);
      expect(await tripStatus(), TripStatus.planning);
    });
  });

  // ── e. coordinator 例外 ─────────────────────────────────────────────────

  test('e. coordinator 發生例外時，標記仍成功儲存', () async {
    container.dispose();
    container = makeContainer(tripRepo: _ExplodingTripRepository());
    final at = DateTime(2026, 12, 1, 9);

    // 與新增標記頁相同的順序：取 id → 儲存標記 → 呼叫 coordinator
    final c = container.read(tripArrivalCoordinatorProvider);
    final before = await c.snapshotMarkerIds();
    await container.read(markerNotifierProvider.notifier).add(
        title: '午餐', country: 'Taiwan', latitude: _lat, longitude: _lng,
        rating: 4, createdAt: at);
    final match = await c.onMarkerSaved(before);

    expect(match, isNull, reason: '例外被吞掉，回傳 null');
    final saved = await markerRepo.getAllMarkers();
    expect(saved.single.title, '午餐');
    // onMarkerCreated 直接呼叫也不拋出
    expect(await container
        .read(tripArrivalCoordinatorProvider)
        .onMarkerCreated(saved.single), isNull);
  });

  // ── f. 設定關閉 ─────────────────────────────────────────────────────────

  test('f. 設定關閉時不比對、不讀取標記', () async {
    await PreferencesService.instance.setAutoArrivalEnabled(false);
    final m = marker('m1', DateTime(2026, 12, 1, 9));
    await markerRepo.insertMarker(m);
    final before = await rows('trip_stops');

    expect(await coordinator().onMarkerCreated(m), isNull);
    final ids = await coordinator().snapshotMarkerIds();
    expect(ids, isNull, reason: '關閉時不讀取標記');
    expect(await coordinator().onMarkerSaved(ids), isNull);
    expect(await coordinator().onMarkerSaved({'whatever'}), isNull);
    expect(await rows('trip_stops'), before);
    expect(markerReads, 0);
  });

  test('判定距離設定生效（50 公尺時約 55 公尺的地點不配對）', () async {
    await PreferencesService.instance.setArrivalThresholdMeters(50);
    final m = marker('m1', DateTime(2026, 12, 2, 9), dLat: 0.0005 + 0.0005);
    await markerRepo.insertMarker(m); // 距 s1 約 55 公尺
    expect(await coordinator().onMarkerCreated(m), isNull);
  });

  // ── h. 手動切換 ─────────────────────────────────────────────────────────

  group('h. 手動切換狀態', () {
    Future<void> autoArrive() async {
      final m = marker('m1', DateTime(2026, 12, 1, 9));
      await markerRepo.insertMarker(m);
      await coordinator().onMarkerCreated(m);
    }

    test('pending → 已到達：arrival_source = manual，arrived_at = 現在', () async {
      await resetBackupFlag();
      await container
          .read(tripNotifierProvider.notifier)
          .setStopStatus('s0', StopStatus.arrived);
      final s0 = await stopRow('s0');
      expect(s0['status'], 'arrived');
      expect(s0['arrival_source'], 'manual');
      expect(DateTime.parse(s0['arrived_at']! as String), now);
      expect(s0['marker_id'], isNull);
      expect(await backupFlag(), isTrue);
    });

    test('自動已到達 → 已到達（手動）：改為 manual、時間更新、保留 marker_id', () async {
      await autoArrive();
      await repo.setStopStatus('s0', StopStatus.arrived);
      final s0 = await stopRow('s0');
      expect(s0['arrival_source'], 'manual');
      expect(DateTime.parse(s0['arrived_at']! as String), now);
      expect(s0['marker_id'], 'm1');
    });

    for (final target in [StopStatus.skipped, StopStatus.pending]) {
      test('已到達 → ${target.name}：清空 marker_id、arrived_at、arrival_source',
          () async {
        await autoArrive();
        final markersBefore = await rows('markers');
        await resetBackupFlag();
        await container
            .read(tripNotifierProvider.notifier)
            .setStopStatus('s0', target);
        final s0 = await stopRow('s0');
        expect(s0['status'], target.name);
        expect(s0['marker_id'], isNull);
        expect(s0['arrived_at'], isNull);
        expect(s0['arrival_source'], isNull);
        expect(s0['name'], '地點 s0', reason: '其他欄位不動');
        expect(await rows('markers'), markersBefore);
        expect(await backupFlag(), isTrue);
      });
    }

    test('地點不存在 → StateError', () async {
      await expectLater(
          repo.setStopStatus('nope', StopStatus.skipped), throwsStateError);
    });
  });

  // ── 標記被刪除 ──────────────────────────────────────────────────────────

  test('綁定的標記被刪除：地點維持已到達，讀取時 markerId 為 null', () async {
    final m = marker('m1', DateTime(2026, 12, 1, 9));
    await markerRepo.insertMarker(m);
    await coordinator().onMarkerCreated(m);
    await markerRepo.deleteMarker('m1');

    final s0 = (await repo.getStopsByTrip('t')).firstWhere((s) => s.id == 's0');
    expect(s0.status, StopStatus.arrived);
    expect(s0.arrivalSource, ArrivalSource.auto);
    expect(s0.markerId, isNull);
    expect((await stopRow('s0'))['marker_id'], 'm1', reason: '資料庫內容不改');
  });

  // ── 重新比對（寫入）──────────────────────────────────────────────────────

  test('重新比對：預覽不寫入；只寫入傳入（勾選）的項目，markers 不變', () async {
    await markerRepo.insertMarker(marker('a', DateTime(2026, 12, 1, 9)));
    await markerRepo.insertMarker(
        marker('b', DateTime(2026, 12, 2, 9), dLat: 0.0005));
    final markersBefore = await rows('markers');
    final stopsBefore = await rows('trip_stops');

    final preview = await coordinator().previewRematch('t');
    expect([for (final m in preview) '${m.marker.id}→${m.stop.id}'],
        ['a→s0', 'b→s1']);
    expect(await rows('trip_stops'), stopsBefore, reason: '預覽不寫入');

    // 只套用第二筆
    expect(await coordinator().applyRematch([preview[1]]), 1);
    expect((await stopRow('s0'))['status'], 'pending');
    final s1 = await stopRow('s1');
    expect(s1['status'], 'arrived');
    expect(s1['marker_id'], 'b');
    expect(s1['arrival_source'], 'auto');
    expect(DateTime.parse(s1['arrived_at']! as String), now,
        reason: '標記 b 是今天（12/02）→ 判定當下時間');
    expect(await rows('markers'), markersBefore);

    // 套用過去的那一筆 → 只有日期
    expect(await coordinator().applyRematch([preview[0]]), 1);
    expect(DateTime.parse((await stopRow('s0'))['arrived_at']! as String),
        DateTime(2026, 12, 1));
  });

  group('日期寬限（起訖日前後各 1 天）', () {
    test('自動判定：起日前一天、結束日後一天可配對；前後兩天不配對', () async {
      for (final (id, at, expected) in [
        ('before2', DateTime(2026, 11, 29, 23, 59), null),
        ('after2', DateTime(2026, 12, 5, 0, 1), null),
        ('before1', DateTime(2026, 11, 30, 20), 's0'),
        ('after1', DateTime(2026, 12, 4, 8), 's1'),
      ]) {
        // after1 在 s1 附近；before1 在 s0 附近
        final m = marker(id, at, dLat: id == 'after1' ? 0.0005 : 0);
        await markerRepo.insertMarker(m);
        final r = await coordinator().onMarkerCreated(m);
        expect(r?.stop.id, expected, reason: id);
        if (r != null) expect(r.sameDay, isFalse, reason: '寬限日不算同日');
      }
      // 寬限日補記：arrived_at 為標記本身日期的 00:00
      expect(DateTime.parse((await stopRow('s0'))['arrived_at']! as String),
          DateTime(2026, 11, 30));
    });

    test('重新比對：預覽包含前後一天的標記，不含前後兩天', () async {
      await markerRepo.insertMarker(marker('before2', DateTime(2026, 11, 29, 12)));
      await markerRepo.insertMarker(marker('before1', DateTime(2026, 11, 30, 12)));
      await markerRepo.insertMarker(
          marker('after1', DateTime(2026, 12, 4, 12), dLat: 0.0005));
      await markerRepo.insertMarker(
          marker('after2', DateTime(2026, 12, 5, 12), dLat: 0.0005));
      final preview = await coordinator().previewRematch('t');
      expect([for (final m in preview) '${m.marker.id}→${m.stop.id}'],
          ['before1→s0', 'after1→s1']);
      expect(preview.every((m) => !m.sameDay), isTrue);
    });

    test('寬限日標記與 12/01 的標記競爭 s0：12/01 的拿到 s0，前一天的配到 s1', () async {
      // 同一點 s0（Day 0 = 12/01）：前一天的標記較早，但寬限日只當備援
      await markerRepo.insertMarker(marker('grace', DateTime(2026, 11, 30, 12)));
      await markerRepo.insertMarker(marker('sameday', DateTime(2026, 12, 1, 12)));
      final preview = await coordinator().previewRematch('t');
      expect([for (final m in preview) '${m.marker.id}→${m.stop.id}'],
          ['sameday→s0', 'grace→s1'], reason: '第一輪在前，第二輪在後');
      expect(preview[0].viaGrace, isFalse);
      expect(preview[1].viaGrace, isTrue);
      expect(preview[1].sameDay, isFalse);
    });

    test('同上但 s1 超出判定距離 → 前一天的標記配不到', () async {
      await PreferencesService.instance.setArrivalThresholdMeters(50); // s1 約 55 公尺
      await markerRepo.insertMarker(marker('grace', DateTime(2026, 11, 30, 12)));
      await markerRepo.insertMarker(marker('sameday', DateTime(2026, 12, 1, 12)));
      final preview = await coordinator().previewRematch('t');
      expect([for (final m in preview) '${m.marker.id}→${m.stop.id}'],
          ['sameday→s0']);
    });

    test('套用時寬限項目照常寫入（arrived_at 為標記日期 00:00）', () async {
      await markerRepo.insertMarker(marker('grace', DateTime(2026, 11, 30, 12)));
      final preview = await coordinator().previewRematch('t');
      expect(preview.single.viaGrace, isTrue);
      expect(await coordinator().applyRematch(preview), 1);
      final s0 = await stopRow('s0');
      expect(s0['marker_id'], 'grace');
      expect(DateTime.parse(s0['arrived_at']! as String), DateTime(2026, 11, 30));
    });
  });

  test('重新比對：旅程為 done 時沒有任何配對', () async {
    await markerRepo.insertMarker(marker('a', DateTime(2026, 12, 1, 9)));
    final trip = (await repo.getTripById('t'))!;
    await repo.updateTrip(trip.copyWith(status: TripStatus.done));
    expect(await coordinator().previewRematch('t'), isEmpty);
  });
}
