// 自動判定到達與地點狀態：畫面測試
//
//   g. 重新比對預覽：取消勾選的項目不寫入；取消不寫入；沒有配對時顯示提示
//   8. 地點列：狀態標籤、點擊開啟底部選單切換、到達時間與自動 / 手動、標記已刪除
//   e. 新增標記頁：coordinator 發生例外時標記仍成功儲存；配對成功時顯示含「撤銷」的提示
//   7. 設定頁「旅程」區塊：開關與判定距離持久化

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_table.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/pages/create_marker_page.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/settings/presentation/pages/settings_page.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/repositories/trip_repository.dart';
import 'package:travel_mark/features/trip/domain/services/arrival_matcher.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_arrival_coordinator.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

import 'support/fake_trip_repository.dart';

/// 所有方法都拋出例外：模擬 coordinator 內部出錯
class _ExplodingTripRepository implements TripRepository {
  @override
  dynamic noSuchMethod(Invocation invocation) =>
      Future<Never>.error(StateError('資料庫壞了'));
}

/// 記錄呼叫次數的 coordinator
class _SpyCoordinator extends TripArrivalCoordinator {
  _SpyCoordinator(super.ref);

  int snapshots = 0;
  int savedCalls = 0;

  @override
  Future<Set<String>?> snapshotMarkerIds() {
    snapshots++;
    return super.snapshotMarkerIds();
  }

  @override
  Future<ArrivalMatch?> onMarkerSaved(Set<String>? idsBeforeSave) {
    savedCalls++;
    return super.onMarkerSaved(idsBeforeSave);
  }
}

MarkerEntity _marker(String id, DateTime at, {String? title}) => MarkerEntity(
      id: id,
      title: title ?? '標記 $id',
      country: 'Japan',
      createdAt: at,
      latitude: 35,
      longitude: 139,
      rating: 4,
    );

Widget _localized(Widget child) => ProviderScope(
      child: MaterialApp(
        locale: const Locale('zh', 'TW'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
        home: child,
      ),
    );

void main() {
  late FakeTripRepository repo;
  late List<MarkerEntity> markers;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeMarkerNotifier.writeCalls.clear();
    repo = FakeTripRepository();
    markers = [];
    // 旅程 12/01 ~ 12/03；地點都在 (35, 139)
    repo.trips['t'] = testTrip('t', name: '東京');
    repo.stops['a'] = testStop('a', 't', 0, order: 0);
    repo.stops['b'] = testStop('b', 't', 0, order: 1);
  });

  Future<void> pumpDetail(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/trips/t',
      routes: [
        GoRoute(
          path: '/trips/:id',
          builder: (_, s) => TripDetailPage(tripId: s.pathParameters['id']!),
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repo),
        markerNotifierProvider.overrideWith(() => FakeMarkerNotifier(markers)),
        arrivalMarkerReaderProvider.overrideWithValue(() async => markers),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openRematch(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('trip-detail-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重新比對標記'));
    await tester.pumpAndSettle();
  }

  // ── g. 重新比對預覽 ─────────────────────────────────────────────────────

  group('g. 重新比對標記', () {
    setUp(() {
      markers = [
        _marker('x', DateTime(2026, 12, 1, 9), title: '早餐'),
        _marker('y', DateTime(2026, 12, 1, 10), title: '咖啡'),
        _marker('outside', DateTime(2026, 12, 9), title: '範圍外'),
      ];
    });

    testWidgets('預覽列出「地點 ← 標記（日期、距離）」；取消勾選的項目不寫入',
        (tester) async {
      await pumpDetail(tester);
      await openRematch(tester);

      expect(find.text('將以下地點設為已到達？'), findsOneWidget);
      expect(find.text('地點 a ← 早餐'), findsOneWidget);
      expect(find.text('地點 b ← 咖啡'), findsOneWidget);
      // 標記有時間 →「12/1 09:00」
      expect(find.text('12/1 09:00・0 公尺'), findsOneWidget);
      expect(find.text('12/1 10:00・0 公尺'), findsOneWidget);
      expect(find.textContaining('範圍外'), findsNothing);
      expect(repo.statusWrites, isEmpty, reason: '預覽不寫入');

      await tester.tap(find.byKey(const ValueKey('rematch-a'))); // 取消勾選 a
      await tester.pumpAndSettle();
      await tester.tap(find.text('套用 1 筆'));
      await tester.pumpAndSettle();

      expect(repo.statusWrites, ['arrived:b']);
      expect(repo.stops['a']!.status, StopStatus.pending);
      expect(repo.stops['a']!.markerId, isNull);
      expect(repo.stops['b']!.status, StopStatus.arrived);
      expect(repo.stops['b']!.markerId, 'y');
      expect(repo.stops['b']!.arrivalSource, ArrivalSource.auto);
      expect(find.text('已將 1 個地點設為已到達'), findsOneWidget);
      expect(FakeMarkerNotifier.writeCalls, isEmpty, reason: '標記只讀取');
    });

    testWidgets('全部取消勾選時無法套用；按取消不寫入', (tester) async {
      await pumpDetail(tester);
      await openRematch(tester);
      await tester.tap(find.byKey(const ValueKey('rematch-a')));
      await tester.tap(find.byKey(const ValueKey('rematch-b')));
      await tester.pumpAndSettle();
      final apply = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, '套用 0 筆'));
      expect(apply.onPressed, isNull);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.statusWrites, isEmpty);
    });

    testWidgets('沒有任何配對時顯示「沒有可比對的標記」', (tester) async {
      markers = [_marker('outside', DateTime(2026, 12, 9))];
      await pumpDetail(tester);
      await openRematch(tester);
      expect(find.text('沒有可比對的標記'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  // ── 8. 地點列狀態 ───────────────────────────────────────────────────────

  group('地點列狀態', () {
    testWidgets('點擊狀態標籤 → 底部選單切換為略過', (tester) async {
      await pumpDetail(tester);
      expect(find.text('待前往'), findsNWidgets(2));

      await tester.tap(find.byKey(const ValueKey('stop-menu-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('action-menu-extra-status')));
      await tester.pumpAndSettle();
      expect(find.text('已到達（手動）'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('stop-status-option-skipped')));
      await tester.pumpAndSettle();

      expect(repo.statusWrites, ['skipped:a']);
      expect(repo.stops['a']!.status, StopStatus.skipped);
      expect(find.text('略過'), findsOneWidget);
    });

    testWidgets('選擇目前相同的狀態不寫入', (tester) async {
      await pumpDetail(tester);
      await tester.tap(find.byKey(const ValueKey('stop-menu-a')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('action-menu-extra-status')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('stop-status-option-pending')));
      await tester.pumpAndSettle();
      expect(repo.statusWrites, isEmpty);
    });

    testWidgets('已到達：顯示到達時間與自動 / 手動；標記已刪除時加註', (tester) async {
      repo.stops['a'] = repo.stops['a']!.copyWith(
        status: StopStatus.arrived,
        arrivedAt: DateTime(2026, 12, 1, 9, 5),
        arrivalSource: ArrivalSource.auto,
        markerId: null, // 讀取時標記已不存在
      );
      repo.stops['b'] = repo.stops['b']!.copyWith(
        status: StopStatus.arrived,
        arrivedAt: DateTime(2026, 12, 1, 14, 30),
        arrivalSource: ArrivalSource.manual,
      );
      await pumpDetail(tester);

      expect(find.text('已到達'), findsNWidgets(2), reason: '維持已到達');
      expect(find.text('12/1 09:05・自動・標記已刪除', findRichText: true),
          findsOneWidget);
      expect(find.text('12/1 14:30・手動', findRichText: true), findsOneWidget);
    });

    testWidgets('只有日期（過去補記）的到達時間只顯示日期', (tester) async {
      repo.stops['a'] = repo.stops['a']!.copyWith(
        status: StopStatus.arrived,
        arrivedAt: DateTime(2026, 12, 1), // 時分秒全為 0
        arrivalSource: ArrivalSource.auto,
        markerId: 'x',
      );
      await pumpDetail(tester);
      expect(find.text('12/1・自動', findRichText: true), findsOneWidget);
    });

    testWidgets('c. 重新比對預覽：寬限日配上的項目加註「（寬限日）」，可取消勾選', (tester) async {
      markers = [
        _marker('g', DateTime(2026, 11, 30, 9), title: '前一天'),
        _marker('x', DateTime(2026, 12, 1, 9), title: '當天'),
      ];
      await pumpDetail(tester);
      await openRematch(tester);

      // 第一輪：當天 → a（同距離依 sort_order）；第二輪：前一天 → b
      expect(find.text('地點 a ← 當天'), findsOneWidget);
      expect(find.text('12/1 09:00・0 公尺'), findsOneWidget, reason: '期間內不加註');
      expect(find.text('地點 b ← 前一天'), findsOneWidget);
      expect(find.text('11/30 09:00・0 公尺（寬限日）'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('rematch-b'))); // 取消寬限項目
      await tester.pumpAndSettle();
      await tester.tap(find.text('套用 1 筆'));
      await tester.pumpAndSettle();
      expect(repo.statusWrites, ['arrived:a']);
      expect(repo.stops['b']!.status, StopStatus.pending);
    });

    testWidgets('重新比對預覽：只有日期的標記顯示「12/1」', (tester) async {
      markers = [_marker('d', DateTime(2026, 12, 1), title: '補記')];
      await pumpDetail(tester);
      await openRematch(tester);
      expect(find.text('地點 a ← 補記'), findsOneWidget);
      expect(find.text('12/1・0 公尺'), findsOneWidget);
    });

    testWidgets('自動到達且標記仍存在 → 不顯示「標記已刪除」', (tester) async {
      repo.stops['a'] = repo.stops['a']!.copyWith(
        status: StopStatus.arrived,
        arrivedAt: DateTime(2026, 12, 1, 9, 5),
        arrivalSource: ArrivalSource.auto,
        markerId: 'x',
      );
      await pumpDetail(tester);
      expect(find.text('12/1 09:05・自動', findRichText: true), findsOneWidget);
      expect(find.textContaining('標記已刪除', findRichText: true), findsNothing);
    });
  });

  // ── e. 新增標記頁 ───────────────────────────────────────────────────────

  group('新增標記頁掛接', () {
    setUpAll(sqfliteFfiInit);

    late Database db;

    setUp(() async {
      SharedPreferences.setMockInitialValues(
          {'settings_default_country': 'Japan'});
      db = await databaseFactoryFfi.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => db.execute(MarkerTable.createTableSql),
        ),
      );
      DatabaseHelper.injectForTesting(db);
      // 旅程涵蓋今天（新增標記頁預設日期為今天），地點在 (35, 139)
      final today = DateTime.now();
      repo.trips['t'] = testTrip('t',
          start: DateTime(today.year, today.month, today.day - 1),
          end: DateTime(today.year, today.month, today.day + 1));
      repo.stops
        ..clear()
        ..['today'] = testStop('today', 't', 1);
    });

    tearDown(() => DatabaseHelper.instance.closeDatabase());

    Future<void> pumpCreate(WidgetTester tester, TripRepository tripRepo,
        {List<Override> extra = const []}) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [tripRepositoryProvider.overrideWithValue(tripRepo), ...extra],
        child: MaterialApp(
          locale: const Locale('zh', 'TW'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const CreateMarkerPage())),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle(); // 等語系載入
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), '午餐');
      await tester.enterText(fields.at(2), '35');
      await tester.enterText(fields.at(3), '139');
      await tester.pumpAndSettle();
    }

    testWidgets('coordinator 發生例外時，標記仍成功儲存並顯示「地標已儲存」',
        (tester) async {
      await pumpCreate(tester, _ExplodingTripRepository());
      await tester.runAsync(() async {
        await tester.tap(find.text('儲存').first);
        // 讓 sqflite（實際 I/O）完成
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      final rows = await tester.runAsync(() => db.query('markers'));
      expect(rows!.single['title'], '午餐');
      expect(find.text('地標已儲存！'), findsOneWidget);
      expect(find.byType(CreateMarkerPage), findsNothing, reason: '正常關閉頁面');
      expect(find.text('撤銷'), findsNothing);
    });

    testWidgets('配對成功：地點設為已到達，提示含「撤銷」；撤銷後還原', (tester) async {
      await pumpCreate(tester, repo);
      await tester.runAsync(() async {
        await tester.tap(find.text('儲存').first);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      final rows = await tester.runAsync(() => db.query('markers'));
      final markerId = rows!.single['id'];
      expect(repo.stops['today']!.status, StopStatus.arrived);
      expect(repo.stops['today']!.markerId, markerId);
      // f. 旅程原為規劃中 → 順帶改為進行中，SnackBar 一併提示
      expect(repo.trips['t']!.status, TripStatus.ongoing);
      expect(find.text('已將「地點 today」設為已到達（距離約 0 公尺），並將「旅程 t」設為進行中'),
          findsOneWidget);

      await tester.tap(find.text('撤銷'));
      await tester.pumpAndSettle();
      expect(repo.stops['today']!.status, StopStatus.pending);
      expect(repo.stops['today']!.markerId, isNull);
      expect(repo.trips['t']!.status, TripStatus.planning, reason: '撤銷同時復原旅程狀態');
      expect(find.text('已撤銷到達判定'), findsOneWidget);
    });

    testWidgets('旅程已是進行中：只提示到達，不提旅程狀態', (tester) async {
      repo.trips['t'] = repo.trips['t']!.copyWith(status: TripStatus.ongoing);
      await pumpCreate(tester, repo);
      await tester.runAsync(() async {
        await tester.tap(find.text('儲存').first);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
      expect(find.text('已將「地點 today」設為已到達（距離約 0 公尺）'), findsOneWidget);
      await tester.tap(find.text('撤銷'));
      await tester.pumpAndSettle();
      expect(repo.trips['t']!.status, TripStatus.ongoing, reason: '原本就是進行中，不動');
    });

    testWidgets('儲存失敗時不判定（不呼叫 onMarkerSaved）', (tester) async {
      late _SpyCoordinator spy;
      await pumpCreate(tester, repo, extra: [
        // FakeMarkerNotifier.add 一律拋出 → 模擬儲存失敗
        markerNotifierProvider.overrideWith(() => FakeMarkerNotifier(const [])),
        tripArrivalCoordinatorProvider
            .overrideWith((ref) => spy = _SpyCoordinator(ref)),
      ]);
      await tester.runAsync(() async {
        await tester.tap(find.text('儲存').first);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      expect(spy.snapshots, 1, reason: '儲存前會先取 id');
      expect(spy.savedCalls, 0, reason: '儲存失敗不判定');
      expect(repo.statusWrites, isEmpty);
      expect(find.byType(CreateMarkerPage), findsOneWidget, reason: '留在本頁');
      expect(find.textContaining('撤銷'), findsNothing);
    });

    testWidgets('設定關閉時不判定，顯示「地標已儲存」', (tester) async {
      SharedPreferences.setMockInitialValues({
        'settings_default_country': 'Japan',
        'trip_auto_arrival_enabled': false,
      });
      await pumpCreate(tester, repo);
      await tester.runAsync(() async {
        await tester.tap(find.text('儲存').first);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();
      expect(repo.stops['today']!.status, StopStatus.pending);
      expect(find.text('地標已儲存！'), findsOneWidget);
    });
  });

  // ── 7. 設定頁 ───────────────────────────────────────────────────────────

  testWidgets('設定頁「旅程」：預設開啟、150 公尺；變更後持久化', (tester) async {
    await tester.pumpWidget(_localized(const SettingsPage()));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('判定距離'), 300);
    await tester.pumpAndSettle();

    final toggle = find.byKey(const ValueKey('settings-auto-arrival'));
    expect(tester.widget<SwitchListTile>(toggle).value, isTrue);
    expect(find.text('150 公尺'), findsOneWidget);

    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('150 公尺'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('300 公尺').last);
    await tester.pumpAndSettle();

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('trip_auto_arrival_enabled'), isFalse);
    expect(prefs.getInt('trip_arrival_threshold_meters'), 300);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
  });
}
