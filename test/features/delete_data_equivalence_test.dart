// UX 批次 B：刪除的資料行為與改版前完全相同
//
// 做法：兩個內容相同的真實資料庫（sqflite_common_ffi 暫存檔）
//   A：經由新的入口（⋮ 選單 → 共用確認對話框 → 刪除）
//   B：直接呼叫改版前入口所呼叫的同一個方法（TripNotifier / MarkerNotifier）
// 比對四張表（markers、trips、trip_stops、trip_expenses）逐筆一致，
// 以及「尚未備份」旗標、照片檔案的處理都相同。
// 測試資料庫為暫存檔，不碰任何實機資料。

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/core/utils/photo_path_resolver.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_local_datasource_impl.dart';
import 'package:travel_mark/features/marker/data/repositories/marker_repository_impl.dart';
import 'package:travel_mark/features/marker/presentation/pages/marker_detail_page.dart';
import 'package:travel_mark/features/marker/presentation/pages/marker_page.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/data/datasources/trip_local_datasource_impl.dart';
import 'package:travel_mark/features/trip/data/repositories/trip_repository_impl.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_list_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

const _tables = ['markers', 'trips', 'trip_stops', 'trip_expenses'];

void main() {
  late Directory root;
  late Directory docs;
  late String photoPath;

  setUpAll(sqfliteFfiInit);

  /// 讓真實的非同步工作（資料庫 I/O）完成，並更新畫面
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<DatabaseHelper> openDb(String name) async {
    final helper = DatabaseHelper.forPath(p.join(root.path, name, 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final db = await helper.database;
    // 標記 m1（有一張照片，位於 photos 資料夾）、m2
    for (final (id, photos) in [
      ('m1', [photoPath]),
      ('m2', <String>[]),
    ]) {
      await db.insert('markers', {
        'id': id,
        'title': '標記 $id',
        'country': 'Japan',
        'created_at': DateTime(2026, 12, 1).millisecondsSinceEpoch,
        'latitude': 35.0,
        'longitude': 139.0,
        'rating': 5,
        'photo_paths': jsonEncode(photos),
      });
    }
    await db.insert('trips', {
      'id': 't',
      'name': '東京',
      'country': 'Japan',
      'start_date': '2026-12-01',
      'end_date': '2026-12-03',
      'status': 'ongoing',
      'currency': 'JPY',
      'created_at': '2026-11-01T00:00:00.000',
      'updated_at': '2026-11-01T00:00:00.000',
    });
    // a：自動到達並綁定 m1、來源為 m1；b、c 待前往
    for (final (id, day, order, extra) in [
      (
        'a',
        0,
        0,
        <String, Object?>{
          'status': 'arrived',
          'marker_id': 'm1',
          'source_marker_id': 'm1',
          'arrived_at': '2026-12-01T10:00:00.000',
          'arrival_source': 'auto',
        }
      ),
      ('b', 0, 1, <String, Object?>{}),
      ('c', 1, 0, <String, Object?>{}),
    ]) {
      await db.insert('trip_stops', {
        'id': id,
        'trip_id': 't',
        'day_index': day,
        'name': '地點 $id',
        'latitude': 35.0,
        'longitude': 139.0,
        'sort_order': order,
        ...extra,
      });
    }
    for (final (id, stop) in [('e1', 'a'), ('e2', 'b'), ('e3', null)]) {
      await db.insert('trip_expenses', {
        'id': id,
        'trip_id': 't',
        'stop_id': stop,
        'amount': 1000.0,
        'category': 'food',
        'spent_at': '2026-12-01T12:00:00.000',
      });
    }
    return helper;
  }

  Future<Map<String, List<Map<String, Object?>>>> snapshot(
          DatabaseHelper h) async =>
      {
        for (final t in _tables) t: await (await h.database).query(t, orderBy: 'id'),
      };

  List<Override> overridesFor(DatabaseHelper h) => [
        tripRepositoryProvider
            .overrideWithValue(TripRepositoryImpl(TripLocalDatasourceImpl(h))),
        markerRepositoryProvider
            .overrideWithValue(MarkerRepositoryImpl(MarkerLocalDatasourceImpl(h))),
      ];

  /// 改版前的入口所呼叫的方法，直接在資料庫 B 上執行；回傳結果與「尚未備份」旗標
  Future<(Map<String, List<Map<String, Object?>>>, bool)> oldPath(
      WidgetTester tester,
      DatabaseHelper b,
      Future<void> Function(ProviderContainer c) action) async {
    late Map<String, List<Map<String, Object?>>> snap;
    late bool flag;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues(
          {'backup_has_unbacked_changes': false});
      final c = ProviderContainer(overrides: overridesFor(b));
      await action(c);
      c.dispose();
      snap = await snapshot(b);
      flag = await PreferencesService.instance.getHasUnbackedChanges();
    });
    return (snap, flag);
  }

  Future<(Map<String, List<Map<String, Object?>>>, bool)> newState(
      WidgetTester tester, DatabaseHelper a) async {
    late Map<String, List<Map<String, Object?>>> snap;
    late bool flag;
    await tester.runAsync(() async {
      snap = await snapshot(a);
      flag = await PreferencesService.instance.getHasUnbackedChanges();
    });
    return (snap, flag);
  }

  /// 建立兩個相同的資料庫；回傳 (A, B)
  Future<(DatabaseHelper, DatabaseHelper)> setUpDbs(WidgetTester tester) async {
    late DatabaseHelper a, b;
    await tester.runAsync(() async {
      root = Directory.systemTemp.createTempSync('travel_mark_delete_eq_');
      docs = Directory(p.join(root.path, 'docs'))..createSync();
      final photos = Directory(p.join(docs.path, 'photos'))..createSync();
      photoPath = p.join(photos.path, 'p1.jpg');
      File(photoPath).writeAsBytesSync([1, 2, 3]);
      PhotoPathResolver.initForTest(photos.path);
      a = await openDb('a');
      b = await openDb('b');
    });
    // 照片刪檔判斷用的文件資料夾
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => docs.path);
    SharedPreferences.setMockInitialValues({'backup_has_unbacked_changes': false});
    return (a, b);
  }

  Future<void> tearDownDbs(WidgetTester tester, List<DatabaseHelper> dbs) async {
    await tester.runAsync(() async {
      for (final h in dbs) {
        await h.closeDatabase();
      }
      if (root.existsSync()) root.deleteSync(recursive: true);
    });
  }

  Future<void> pumpTrips(
      WidgetTester tester, DatabaseHelper a, String initial) async {
    final router = GoRouter(initialLocation: initial, routes: [
      GoRoute(path: '/trips', builder: (_, __) => const TripListPage()),
      GoRoute(
          path: '/trips/:id',
          builder: (_, s) => TripDetailPage(tripId: s.pathParameters['id']!)),
    ]);
    await tester.pumpWidget(ProviderScope(
      overrides: overridesFor(a),
      child: MaterialApp.router(routerConfig: router),
    ));
    await settle(tester);
  }

  Future<void> deleteVia(WidgetTester tester, String menuKey) async {
    await tester.tap(find.byKey(ValueKey(menuKey)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('action-menu-delete')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('delete-confirm-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
    await settle(tester);
  }

  Future<void> expectSame(
    WidgetTester tester,
    DatabaseHelper a,
    (Map<String, List<Map<String, Object?>>>, bool) old,
  ) async {
    final (snapA, flagA) = await newState(tester, a);
    final (snapB, flagB) = old;
    for (final t in _tables) {
      expect(snapA[t], snapB[t], reason: '$t 與改版前不同');
    }
    expect(flagA, flagB, reason: '尚未備份旗標與改版前不同');
    expect(flagA, isTrue);
  }

  testWidgets('刪除停靠點（地點列 ⋮）：與改版前 deleteStop 結果相同', (tester) async {
    final (a, b) = await setUpDbs(tester);
    await pumpTrips(tester, a, '/trips/t');
    await deleteVia(tester, 'stop-menu-a');

    final old = await oldPath(tester, b,
        (c) => c.read(tripNotifierProvider.notifier).deleteStop(tripId: 't', stopId: 'a'));
    await expectSame(tester, a, old);
    // 關聯花費保留、stop_id 清空；標記不受影響
    final (snap, _) = old;
    expect(snap['trip_expenses']!.firstWhere((e) => e['id'] == 'e1')['stop_id'],
        isNull);
    expect(snap['markers'], hasLength(2));
    await tearDownDbs(tester, [a, b]);
  });

  testWidgets('刪除花費（花費列 ⋮）：與改版前 deleteExpense 結果相同', (tester) async {
    final (a, b) = await setUpDbs(tester);
    await pumpTrips(tester, a, '/trips/t');
    await tester.tap(find.byKey(const ValueKey('tab-expenses')));
    await tester.pumpAndSettle();
    await deleteVia(tester, 'expense-menu-e2');

    final old = await oldPath(
        tester,
        b,
        (c) => c
            .read(tripNotifierProvider.notifier)
            .deleteExpense(tripId: 't', expenseId: 'e2'));
    await expectSame(tester, a, old);
    await tearDownDbs(tester, [a, b]);
  });

  testWidgets('刪除旅程（清單 ⋮）：與改版前 deleteTrip 結果相同（連同地點與花費）',
      (tester) async {
    final (a, b) = await setUpDbs(tester);
    await pumpTrips(tester, a, '/trips');
    await deleteVia(tester, 'trip-card-menu-t');

    final old = await oldPath(
        tester, b, (c) => c.read(tripNotifierProvider.notifier).deleteTrip('t'));
    await expectSame(tester, a, old);
    final (snap, _) = old;
    expect(snap['trip_stops'], isEmpty);
    expect(snap['trip_expenses'], isEmpty);
    expect(snap['markers'], hasLength(2), reason: '不刪任何標記');
    await tearDownDbs(tester, [a, b]);
  });

  Future<void> pumpMarkers(
      WidgetTester tester, DatabaseHelper a, Widget home) async {
    await tester.pumpWidget(ProviderScope(
      overrides: overridesFor(a),
      child: MaterialApp(home: home),
    ));
    await settle(tester);
  }

  testWidgets('刪除標記（列表 ⋮）：與改版前 remove 結果相同；照片檔不動', (tester) async {
    final (a, b) = await setUpDbs(tester);
    await pumpMarkers(tester, a, const MarkerPage());
    await deleteVia(tester, 'marker-card-menu-m1');

    final old = await oldPath(
        tester, b, (c) => c.read(markerNotifierProvider.notifier).remove('m1'));
    await expectSame(tester, a, old);
    final (snap, _) = old;
    // 旅程中來自 / 綁定此標記的地點保留，marker_id 原樣保留（讀取時才視為關聯已刪除）
    final stopA = snap['trip_stops']!.firstWhere((s) => s['id'] == 'a');
    expect(stopA['marker_id'], 'm1');
    expect(File(photoPath).existsSync(), isTrue, reason: '刪除標記不刪照片檔（與改版前相同）');
    await tearDownDbs(tester, [a, b]);
  });

  testWidgets('刪除標記（詳情 ⋮）：與改版前 remove 結果相同', (tester) async {
    final (a, b) = await setUpDbs(tester);
    late Map<String, Object?> m2Row;
    await tester.runAsync(() async {
      m2Row = (await (await a.database)
              .query('markers', where: 'id = ?', whereArgs: ['m2']))
          .single;
    });
    final m2 = (await tester.runAsync(() => MarkerRepositoryImpl(
                MarkerLocalDatasourceImpl(a))
            .getAllMarkers()))!
        .firstWhere((m) => m.id == m2Row['id']);
    await pumpMarkers(
      tester,
      a,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => MarkerDetailPage(marker: m2))),
          child: const Text('open'),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await settle(tester);
    await deleteVia(tester, 'marker-detail-menu');
    expect(find.byType(MarkerDetailPage), findsNothing, reason: '刪除後返回');

    final old = await oldPath(
        tester, b, (c) => c.read(markerNotifierProvider.notifier).remove('m2'));
    await expectSame(tester, a, old);
    await tearDownDbs(tester, [a, b]);
  });

  testWidgets('長按照片刪除（共用對話框）：資料移除該照片、photos 內的檔案刪除；取消不動',
      (tester) async {
    final (a, b) = await setUpDbs(tester);
    final m1 = (await tester.runAsync(() =>
            MarkerRepositoryImpl(MarkerLocalDatasourceImpl(a)).getAllMarkers()))!
        .firstWhere((m) => m.id == 'm1');
    await pumpMarkers(tester, a, MarkerDetailPage(marker: m1));

    Future<void> longPressPhoto() async {
      await tester.longPress(find.byType(PageView));
      await tester.pumpAndSettle();
      expect(find.text('刪除照片'), findsOneWidget);
    }

    // 取消：資料與檔案都不動
    await longPressPhoto();
    await tester.tap(find.byKey(const ValueKey('delete-confirm-cancel')));
    await settle(tester);
    expect(File(photoPath).existsSync(), isTrue);

    // 確認：photo_paths 移除該張、photos 資料夾內的檔案刪除
    await longPressPhoto();
    await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
    await settle(tester);

    final (snap, flag) = await newState(tester, a);
    final row = snap['markers']!.firstWhere((m) => m['id'] == 'm1');
    expect(jsonDecode(row['photo_paths']! as String), isEmpty);
    expect(File(photoPath).existsSync(), isFalse);
    expect(flag, isTrue);
    await tearDownDbs(tester, [a, b]);
  });
}
