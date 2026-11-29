// 旅程規劃畫面（第一批）測試
//
// 以記憶體版的假 TripRepository 取代資料層（覆寫 tripRepositoryProvider），
// 不碰資料庫，只驗證畫面行為與文案。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/add_stops_result.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/domain/repositories/trip_repository.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_form_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_list_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_format.dart';

// ── 記憶體版 repository ───────────────────────────────────────────────────────

class FakeTripRepository implements TripRepository {
  final trips = <String, TripEntity>{};
  final stops = <String, TripStopEntity>{};
  final deletedTripIds = <String>[];
  final updatedTrips = <TripEntity>[];

  /// 模擬「編輯途中旅程已被刪除」
  bool throwStateErrorOnUpdate = false;

  @override
  Future<void> createTrip(TripEntity trip) async => trips[trip.id] = trip;

  @override
  Future<TripEntity> updateTrip(TripEntity trip) async {
    if (throwStateErrorOnUpdate || !trips.containsKey(trip.id)) {
      throw StateError('找不到旅程 ${trip.id}');
    }
    updatedTrips.add(trip);
    return trips[trip.id] = trip;
  }

  @override
  Future<void> deleteTrip(String id) async {
    deletedTripIds.add(id);
    trips.remove(id);
    stops.removeWhere((_, s) => s.tripId == id);
  }

  @override
  Future<List<TripEntity>> getAllTrips() async => trips.values.toList()
    ..sort((a, b) => b.startDate.compareTo(a.startDate));

  @override
  Future<TripEntity?> getTripById(String id) async => trips[id];

  @override
  Future<List<TripStopEntity>> getStopsByTrip(String tripId) async =>
      stops.values.where((s) => s.tripId == tripId).toList()
        ..sort((a, b) => a.dayIndex != b.dayIndex
            ? a.dayIndex.compareTo(b.dayIndex)
            : a.sortOrder.compareTo(b.sortOrder));

  @override
  Future<TripStopEntity> addStop(TripStopEntity stop) async =>
      stops[stop.id] = stop;

  // 本批畫面用不到的方法
  @override
  Future<void> updateStop(TripStopEntity stop) async => stops[stop.id] = stop;
  @override
  Future<void> deleteStop(String stopId) async => stops.remove(stopId);
  @override
  Future<void> reorderStops(String t, int d, List<String> ids) async {}
  @override
  Future<AddStopsResult> addStopsFromMarkers(
          String t, int d, List<MarkerEntity> m) async =>
      const AddStopsResult(added: [], skipped: 0);
  @override
  Future<void> addExpense(TripExpenseEntity e) async {}
  @override
  Future<void> updateExpense(TripExpenseEntity e) async {}
  @override
  Future<void> deleteExpense(String id) async {}
  @override
  Future<List<TripExpenseEntity>> getExpensesByTrip(String t) async => [];
}

TripEntity _trip(
  String id, {
  String? name,
  DateTime? start,
  DateTime? end,
  TripStatus status = TripStatus.planning,
  String? country = 'Japan',
  double? budget = 80000,
}) =>
    TripEntity(
      id: id,
      name: name ?? '旅程 $id',
      country: country,
      startDate: start ?? DateTime(2026, 12, 1),
      endDate: end ?? DateTime(2026, 12, 3),
      budget: budget,
      currency: 'JPY',
      status: status,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );

TripStopEntity _stop(String id, String tripId, int day,
        {String? time, String? category, String? markerId, int order = 0}) =>
    TripStopEntity(
      id: id,
      tripId: tripId,
      dayIndex: day,
      name: '地點 $id',
      latitude: 35,
      longitude: 139,
      plannedTime: time,
      category: category,
      markerId: markerId,
      sortOrder: order,
      budget: 1500,
    );

void main() {
  late FakeTripRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = FakeTripRepository();
  });

  /// 以真實的 /trips 路由結構建立 App，從 [location] 開始
  Future<GoRouter> pumpApp(WidgetTester tester, String location) async {
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/trips',
          builder: (_, __) => const TripListPage(),
          routes: [
            GoRoute(path: 'new', builder: (_, __) => const TripFormPage()),
            GoRoute(
              path: ':id',
              builder: (_, s) => TripDetailPage(tripId: s.pathParameters['id']!),
              routes: [
                GoRoute(
                  path: 'edit',
                  builder: (_, s) =>
                      TripFormPage(tripId: s.pathParameters['id']!),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [tripRepositoryProvider.overrideWithValue(repo)],
      child: MaterialApp.router(
        routerConfig: router,
        // 本機 Flutter SDK 的 ink_sparkle 著色器無法解碼（與實機相同的工具鏈問題），
        // 測試改用不需要著色器的 InkRipple，避免與受測行為無關的例外
        theme: ThemeData(splashFactory: InkRipple.splashFactory),
      ),
    ));
    await tester.pumpAndSettle();
    return router;
  }

  String currentPath(GoRouter r) =>
      r.routerDelegate.currentConfiguration.uri.path;

  // ══════════════════════════════════════════════════════════════════════════
  // 純函式
  // ══════════════════════════════════════════════════════════════════════════

  group('trip_format', () {
    test('天數、分頁數與日期未設定', () {
      expect(tripDayCountFromDates(DateTime(2026, 12, 1), DateTime(2026, 12, 3)), 3);
      expect(tripDayCountFromDates(DateTime(2026, 12, 1), DateTime(2026, 12, 1)), 1);
      // 跨月、跨年
      expect(tripDayCountFromDates(DateTime(2026, 12, 30), DateTime(2027, 1, 2)), 4);
      final epoch = DateTime.fromMillisecondsSinceEpoch(0);
      expect(isUnsetDate(epoch), isTrue);
      expect(tripDayCountFromDates(epoch, DateTime(2026, 12, 3)), 1);

      // 有地點超出日期範圍時，分頁數會延伸到該天
      final t = _trip('t', start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 2));
      expect(tripTabCount(t, []), 2);
      expect(tripTabCount(t, [_stop('s', 't', 4)]), 5);
      expect(tripDayDate(t, 2), DateTime(2026, 12, 3));
    });

    test('stopsBeyondDayCount 依天數回報超出的地點數', () {
      final stops = [
        _stop('a', 't', 0),
        _stop('b', 't', 3),
        _stop('c', 't', 2),
        _stop('d', 't', 3),
      ];
      expect(stopsBeyondDayCount(stops, 4), isEmpty);
      expect(stopsBeyondDayCount(stops, 2), {2: 1, 3: 2});
      expect(stopsBeyondDayCount(stops, 2).keys.toList(), [2, 3]);
    });

    test('金額格式', () {
      expect(formatTripMoney(12345.5, 'JPY'), '12,345.5 JPY');
      expect(formatTripMoney(80000, 'TWD'), '80,000 TWD');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // TripListPage
  // ══════════════════════════════════════════════════════════════════════════

  group('TripListPage', () {
    testWidgets('空白狀態：標題、說明、新增按鈕可前往新增頁', (tester) async {
      final router = await pumpApp(tester, '/trips');

      expect(find.text('規劃你的下一趟旅程'), findsOneWidget);
      expect(find.text('建立一趟旅程，安排每天要去的地方。'), findsOneWidget);

      await tester.tap(find.widgetWithText(ElevatedButton, '新增旅程'));
      await tester.pumpAndSettle();
      expect(find.byType(TripFormPage), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '旅程名稱'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(TripListPage), findsOneWidget);
    });

    testWidgets('卡片顯示名稱、日期、國家、狀態、地點數量，並依開始日期新到舊',
        (tester) async {
      repo.trips['old'] = _trip('old',
          name: '舊旅程', start: DateTime(2025, 5, 1), end: DateTime(2025, 5, 2),
          status: TripStatus.done);
      repo.trips['new'] = _trip('new',
          name: '新旅程', status: TripStatus.ongoing);
      repo.stops['s1'] = _stop('s1', 'new', 0);
      repo.stops['s2'] = _stop('s2', 'new', 1);

      await pumpApp(tester, '/trips');

      expect(find.text('新旅程'), findsOneWidget);
      expect(find.text('2026/12/01 – 2026/12/03'), findsOneWidget);
      expect(find.textContaining('日本'), findsNWidgets(2));
      expect(find.text('進行中'), findsOneWidget);
      expect(find.text('已完成'), findsOneWidget);
      expect(find.text('2 個地點'), findsOneWidget);
      expect(find.text('0 個地點'), findsOneWidget);

      final newY = tester.getTopLeft(find.text('新旅程')).dy;
      final oldY = tester.getTopLeft(find.text('舊旅程')).dy;
      expect(newY, lessThan(oldY), reason: '開始日期較新的排前面');
    });

    testWidgets('日期解析為 1970-01-01 時顯示「日期未設定」', (tester) async {
      repo.trips['t'] = _trip('t', start: DateTime.fromMillisecondsSinceEpoch(0));
      await pumpApp(tester, '/trips');
      expect(find.text('日期未設定'), findsOneWidget);
    });

    testWidgets('左滑刪除：確認文案正確，取消不刪、確認才刪', (tester) async {
      repo.trips['t'] = _trip('t', name: '東京');
      await pumpApp(tester, '/trips');

      Future<void> swipe() async {
        await tester.drag(find.text('東京'), const Offset(-600, 0));
        await tester.pumpAndSettle();
      }

      await swipe();
      expect(
        find.text('刪除旅程「東京」？只會刪除此旅程的計畫與花費，不會刪除任何標記。'),
        findsOneWidget,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.deletedTripIds, isEmpty);
      expect(find.text('東京'), findsOneWidget);

      await swipe();
      await tester.tap(find.widgetWithText(FilledButton, '刪除'));
      await tester.pumpAndSettle();
      expect(repo.deletedTripIds, ['t']);
      expect(find.text('東京'), findsNothing);
      expect(find.text('規劃你的下一趟旅程'), findsOneWidget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // TripFormPage
  // ══════════════════════════════════════════════════════════════════════════

  group('TripFormPage', () {
    testWidgets('新增：名稱與日期必填', (tester) async {
      await pumpApp(tester, '/trips/new');

      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();

      expect(find.text('請輸入旅程名稱'), findsOneWidget);
      // 日期欄位：未選擇時欄位內與錯誤訊息都顯示「請選擇旅程日期」
      expect(find.text('請選擇旅程日期'), findsNWidgets(2));
      expect(repo.trips, isEmpty);
    });

    testWidgets('預算不可為負數、必須是數字；預設幣別 TWD、狀態規劃中', (tester) async {
      await pumpApp(tester, '/trips/new');
      expect(find.text('TWD'), findsOneWidget);

      final budget = find.widgetWithText(TextFormField, '總預算（選填）');
      await tester.enterText(budget, '-100');
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();
      expect(find.text('預算不可為負數'), findsOneWidget);

      await tester.enterText(budget, 'abc');
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();
      expect(find.text('請輸入數字'), findsOneWidget);

      final segmented = tester.widget<SegmentedButton<TripStatus>>(
          find.byType(SegmentedButton<TripStatus>));
      expect(segmented.selected, {TripStatus.planning});
    });

    testWidgets('編輯：帶入原本的值，儲存後回到上一頁', (tester) async {
      repo.trips['t'] = _trip('t', name: '東京', budget: 12000);
      final router = await pumpApp(tester, '/trips/t');
      router.push('/trips/t/edit');
      await tester.pumpAndSettle();

      expect(find.widgetWithText(TextFormField, '東京'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '12000'), findsOneWidget);
      expect(find.textContaining('2026/12/01 – 2026/12/03'), findsOneWidget);

      await tester.enterText(find.widgetWithText(TextFormField, '東京'), '大阪');
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();

      expect(repo.trips['t']!.name, '大阪');
      expect(currentPath(router), '/trips/t');
    });

    testWidgets('編輯：縮短日期會讓地點超出 → 阻擋儲存並提示，地點不動', (tester) async {
      // 原本 5 天；第 4、5 天有地點
      repo.trips['t'] = _trip('t',
          start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 5));
      repo.stops['a'] = _stop('a', 't', 0);
      repo.stops['b'] = _stop('b', 't', 3);
      repo.stops['c'] = _stop('c', 't', 4);
      repo.stops['d'] = _stop('d', 't', 4, order: 1);
      await pumpApp(tester, '/trips/t/edit');

      // 透過日期選擇器把結束日改成 12/2（只剩 2 天）
      await tester.tap(find.textContaining('2026/12/01 – 2026/12/05'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined).last); // 切到輸入模式
      await tester.pumpAndSettle();
      final fields = find.byType(TextField);
      await tester.enterText(fields.at(fields.evaluate().length - 2), '12/01/2026');
      await tester.enterText(fields.last, '12/02/2026');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.textContaining('2026/12/01 – 2026/12/02'), findsOneWidget);

      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();

      expect(
        find.text('第 4 天已有 1 個地點，請先移動或刪除後再縮短日期\n'
            '第 5 天已有 2 個地點，請先移動或刪除後再縮短日期'),
        findsOneWidget,
      );
      expect(repo.updatedTrips, isEmpty, reason: '不可儲存');
      expect(repo.stops, hasLength(4), reason: '不可刪除或搬移地點');
      expect(repo.stops['c']!.dayIndex, 4);
    });

    testWidgets('儲存時旅程已被刪除（StateError）→ 提示並回到列表', (tester) async {
      repo.trips['t'] = _trip('t', name: '東京');
      final router = await pumpApp(tester, '/trips/t/edit');
      repo.throwStateErrorOnUpdate = true;

      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();

      expect(find.text('這趟旅程已不存在'), findsOneWidget);
      expect(currentPath(router), '/trips');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // TripDetailPage
  // ══════════════════════════════════════════════════════════════════════════

  group('TripDetailPage', () {
    testWidgets('頂部資訊、Day 分頁與日期、地點列表、空白日提示', (tester) async {
      repo.trips['t'] = _trip('t', name: '東京', status: TripStatus.ongoing);
      repo.stops['a'] = _stop('a', 't', 0, time: '09:30', category: 'food');
      // 標記已被刪除：資料層讀出 markerId 為 null，照常顯示
      repo.stops['b'] = _stop('b', 't', 0, markerId: null, order: 1);
      await pumpApp(tester, '/trips/t');

      expect(find.text('進行中'), findsOneWidget);
      expect(find.text('80,000 JPY'), findsOneWidget);
      expect(find.text('Day 1'), findsOneWidget);
      expect(find.text('Day 3'), findsOneWidget);
      expect(find.text('Day 4'), findsNothing);
      expect(find.text('12/01'), findsOneWidget);
      expect(find.text('12/03'), findsOneWidget);

      expect(find.text('地點 a'), findsOneWidget);
      expect(find.text('09:30'), findsOneWidget);
      expect(find.text('🍜'), findsOneWidget);
      expect(find.text('地點 b'), findsOneWidget);
      expect(find.text('--:--'), findsOneWidget);
      expect(find.text('1,500 JPY'), findsNWidgets(2));

      await tester.tap(find.text('Day 2'));
      await tester.pumpAndSettle();
      expect(find.text('這一天還沒有行程'), findsOneWidget);
    });

    testWidgets('點地點只顯示提示；底部兩個按鈕停用並標註下一批提供', (tester) async {
      repo.trips['t'] = _trip('t');
      repo.stops['a'] = _stop('a', 't', 0);
      await pumpApp(tester, '/trips/t');

      await tester.tap(find.text('地點 a'));
      await tester.pump();
      expect(find.text('編輯功能下一批提供'), findsOneWidget);

      for (final label in ['從地圖新增', '選已有標記']) {
        final button = tester.widget<OutlinedButton>(
            find.ancestor(of: find.text(label), matching: find.byType(OutlinedButton)));
        expect(button.onPressed, isNull, reason: '$label 應停用');
      }
      expect(find.text('下一批提供'), findsNWidgets(2));
    });

    testWidgets('日期未設定：顯示「日期未設定」，仍可看到所有地點', (tester) async {
      repo.trips['t'] = _trip('t',
          start: DateTime.fromMillisecondsSinceEpoch(0),
          end: DateTime.fromMillisecondsSinceEpoch(0));
      repo.stops['a'] = _stop('a', 't', 1);
      await pumpApp(tester, '/trips/t');

      expect(find.text('日期未設定'), findsWidgets);
      expect(find.text('Day 2'), findsOneWidget, reason: '地點在第 2 天，分頁要延伸');
    });

    testWidgets('旅程不存在 → 顯示「這趟旅程已不存在」', (tester) async {
      await pumpApp(tester, '/trips/ghost');
      expect(find.text('這趟旅程已不存在'), findsOneWidget);
    });
  });
}
