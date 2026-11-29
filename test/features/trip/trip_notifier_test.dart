// TripNotifier 測試
//
//   f. 旅程、地點、花費的每一種新增 / 修改 / 刪除成功後，
//      backup_has_unbacked_changes 都會被設為 true（與標記異動使用同一個方法）
//   以及：操作後對應的讀取 provider 會重新整理

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/data/datasources/trip_local_datasource_impl.dart';
import 'package:travel_mark/features/trip/data/repositories/trip_repository_impl.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

void main() {
  late Directory root;
  late DatabaseHelper helper;
  late ProviderContainer container;

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    root = Directory.systemTemp.createTempSync('travel_mark_trip_notifier_');
    helper = DatabaseHelper.forPath(p.join(root.path, 'travel_mark.db'),
        factory: databaseFactoryFfi);
    container = ProviderContainer(overrides: [
      tripRepositoryProvider
          .overrideWithValue(TripRepositoryImpl(TripLocalDatasourceImpl(helper))),
    ]);
  });

  tearDown(() async {
    container.dispose();
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  TripNotifier notifier() => container.read(tripNotifierProvider.notifier);

  Future<bool> flag() => PreferencesService.instance.getHasUnbackedChanges();
  Future<void> clearFlag() =>
      PreferencesService.instance.setHasUnbackedChanges(false);

  /// 先清除旗標、執行 [op]，再確認旗標被設為 true
  Future<T> expectFlagged<T>(String label, Future<T> Function() op) async {
    await clearFlag();
    expect(await flag(), isFalse);
    final result = await op();
    expect(await flag(), isTrue, reason: '$label 後應標記為尚未備份');
    return result;
  }

  MarkerEntity marker(String id) => MarkerEntity(
        id: id,
        title: '標記 $id',
        country: 'Japan',
        createdAt: DateTime(2024),
        latitude: 35,
        longitude: 139,
        rating: 3,
      );

  test('f. 每一種旅程 / 地點 / 花費異動後，備份旗標都設為 true', () async {
    final trip = await expectFlagged(
      '新增旅程',
      () => notifier().createTrip(
        name: '東京',
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 5),
      ),
    );
    await expectFlagged(
        '修改旅程', () => notifier().updateTrip(trip.copyWith(name: '大阪')));

    final s1 = await expectFlagged(
      '新增地點',
      () => notifier().addStop(
          tripId: trip.id, dayIndex: 0, name: 'A', latitude: 1, longitude: 2),
    );
    final s2 = await notifier().addStop(
        tripId: trip.id, dayIndex: 0, name: 'B', latitude: 1, longitude: 2);
    await expectFlagged(
        '修改地點', () => notifier().updateStop(s1.copyWith(name: 'A2')));
    await expectFlagged('排序地點',
        () => notifier().reorderStops(trip.id, 0, [s2.id, s1.id]));
    await expectFlagged('從標記加入地點',
        () => notifier().addStopsFromMarkers(trip.id, 0, [marker('m1')]));

    final e = await expectFlagged(
      '新增花費',
      () => notifier().addExpense(
          tripId: trip.id, amount: 100, spentAt: DateTime(2026, 12, 1)),
    );
    await expectFlagged(
        '修改花費', () => notifier().updateExpense(e.copyWith(amount: 200)));
    await expectFlagged('刪除花費',
        () => notifier().deleteExpense(tripId: trip.id, expenseId: e.id));

    await expectFlagged('刪除地點',
        () => notifier().deleteStop(tripId: trip.id, stopId: s2.id));
    await expectFlagged('刪除旅程', () => notifier().deleteTrip(trip.id));
  });

  test('updateStop：改所在 Day 時排到新那一天最後；同一天不變；已刪除拋 StateError',
      () async {
    final trip = await notifier().createTrip(
        name: 't', startDate: DateTime(2026, 12, 1), endDate: DateTime(2026, 12, 3));
    Future<String> add(int day, String name) async => (await notifier().addStop(
            tripId: trip.id, dayIndex: day, name: name, latitude: 1, longitude: 2))
        .id;
    final a = await add(0, 'a');
    await add(1, 'x');
    await add(1, 'y');
    final stops = await container.read(tripRepositoryProvider).getStopsByTrip(trip.id);
    final stopA = stops.firstWhere((s) => s.id == a);

    // 同一天：sortOrder 照傳入值
    final same = await notifier().updateStop(stopA.copyWith(name: 'a2'));
    expect(same.sortOrder, stopA.sortOrder);

    // 移到 Day 2：排在 x、y 之後（傳入的 sortOrder 被忽略）
    final moved =
        await notifier().updateStop(same.copyWith(dayIndex: 1, sortOrder: 0));
    expect(moved.sortOrder, 2);
    final day2 = (await container.read(tripRepositoryProvider).getStopsByTrip(trip.id))
        .where((s) => s.dayIndex == 1)
        .map((s) => s.name);
    expect(day2, ['x', 'y', 'a2']);

    await notifier().deleteStop(tripId: trip.id, stopId: a);
    await expectLater(notifier().updateStop(moved), throwsStateError);
  });

  test('updateStop：同時把兩個地點移到同一天，sort_order 不重複且排在最後', () async {
    final trip = await notifier().createTrip(
        name: 't', startDate: DateTime(2026, 12, 1), endDate: DateTime(2026, 12, 2));
    Future<TripStopEntity> add(int day, String name) => notifier().addStop(
        tripId: trip.id, dayIndex: day, name: name, latitude: 1, longitude: 2);
    final a = await add(0, 'a');
    final b = await add(0, 'b');
    await add(1, 'x');

    await Future.wait([
      notifier().updateStop(a.copyWith(dayIndex: 1)),
      notifier().updateStop(b.copyWith(dayIndex: 1)),
    ]);

    final day2 = (await container.read(tripRepositoryProvider).getStopsByTrip(trip.id))
        .where((s) => s.dayIndex == 1)
        .toList();
    final orders = day2.map((s) => s.sortOrder).toList();
    expect(orders.toSet(), hasLength(3), reason: 'sort_order 不可重複：$orders');
    expect(day2.first.name, 'x', reason: '原本的地點仍在最前，移入的排在後面');
  });

  test('deleteTrip：markers 逐筆不變；旅程已不存在時拋出 StateError', () async {
    final db = await helper.database;
    for (var i = 0; i < 3; i++) {
      await db.insert('markers', {
        'id': 'm$i',
        'title': '標記 $i',
        'country': 'Japan',
        'created_at': DateTime(2024).millisecondsSinceEpoch,
        'latitude': 35.0,
        'longitude': 139.0,
        'rating': 4,
      });
    }
    final markersBefore = await db.query('markers', orderBy: 'id');

    final trip = await notifier().createTrip(
        name: 't', startDate: DateTime(2026, 12, 1), endDate: DateTime(2026, 12, 2));
    await notifier().addStopsFromMarkers(trip.id, 0, [marker('m0'), marker('m1')]);

    await notifier().deleteTrip(trip.id);

    expect(await db.query('markers', orderBy: 'id'), equals(markersBefore));
    expect(await db.query('trip_stops'), isEmpty);

    await clearFlag();
    await expectLater(notifier().deleteTrip(trip.id), throwsStateError);
    expect(await flag(), isFalse, reason: '沒有實際刪除時不設定備份旗標');
  });

  test('f-2. 從標記加入但全部被略過（沒有實際異動）時不設定旗標', () async {
    final trip = await notifier().createTrip(
        name: 't', startDate: DateTime(2026, 12, 1), endDate: DateTime(2026, 12, 1));
    await notifier().addStopsFromMarkers(trip.id, 0, [marker('m1')]);

    await clearFlag();
    final result =
        await notifier().addStopsFromMarkers(trip.id, 0, [marker('m1')]);

    expect(result.skipped, 1);
    expect(await flag(), isFalse);
  });

  test('f-3. 寫入失敗時不設定旗標', () async {
    await clearFlag();
    await expectLater(
      notifier().createTrip(
          name: 'bad',
          startDate: DateTime(2026, 12, 5),
          endDate: DateTime(2026, 12, 1)),
      throwsArgumentError,
    );
    expect(await flag(), isFalse);
  });

  test('操作後對應的讀取 provider 會重新整理', () async {
    // 保持 listen，避免 autoDispose 讓 provider 被釋放
    container.listen(tripListProvider, (_, __) {});
    expect(await container.read(tripListProvider.future), isEmpty);

    final trip = await notifier().createTrip(
        name: '東京', startDate: DateTime(2026, 12, 1), endDate: DateTime(2026, 12, 3));
    expect((await container.read(tripListProvider.future)).single.id, trip.id);

    container.listen(tripStopsProvider(trip.id), (_, __) {});
    container.listen(tripExpensesProvider(trip.id), (_, __) {});
    container.listen(tripDetailProvider(trip.id), (_, __) {});
    expect(await container.read(tripStopsProvider(trip.id).future), isEmpty);

    final stop = await notifier().addStop(
        tripId: trip.id, dayIndex: 0, name: 'A', latitude: 1, longitude: 2);
    await notifier().addExpense(
        tripId: trip.id,
        stopId: stop.id,
        amount: 50,
        spentAt: DateTime(2026, 12, 1));
    expect((await container.read(tripStopsProvider(trip.id).future)).single.name,
        'A');

    // 刪除地點 → 花費的 stopId 變 null，花費 provider 也要重新整理
    await notifier().deleteStop(tripId: trip.id, stopId: stop.id);
    expect(await container.read(tripStopsProvider(trip.id).future), isEmpty);
    expect(
        (await container.read(tripExpensesProvider(trip.id).future)).single.stopId,
        isNull);

    await notifier().deleteTrip(trip.id);
    expect(await container.read(tripListProvider.future), isEmpty);
    expect(await container.read(tripDetailProvider(trip.id).future), isNull);
    expect(await container.read(tripExpensesProvider(trip.id).future), isEmpty);
  });
}
