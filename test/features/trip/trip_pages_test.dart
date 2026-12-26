// 旅程規劃畫面測試（列表、表單、詳情）
//
// 以記憶體版的假 TripRepository 取代資料層（覆寫 tripRepositoryProvider），
// 不碰資料庫，只驗證畫面行為與文案。

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/widgets/category_icon.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_category.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_form_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_list_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_format.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_widgets.dart';

import 'support/fake_trip_repository.dart';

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
      child: MaterialApp.router(routerConfig: router),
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
      final t = testTrip('t', start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 2));
      expect(tripTabCount(t, []), 2);
      expect(tripTabCount(t, [testStop('s', 't', 4)]), 5);
      expect(tripDayDate(t, 2), DateTime(2026, 12, 3));
    });

    test('stopsBeyondDayCount 依天數回報超出的地點數', () {
      final stops = [
        testStop('a', 't', 0),
        testStop('b', 't', 3),
        testStop('c', 't', 2),
        testStop('d', 't', 3),
      ];
      expect(stopsBeyondDayCount(stops, 4), isEmpty);
      expect(stopsBeyondDayCount(stops, 2), {2: 1, 3: 2});
      expect(stopsBeyondDayCount(stops, 2).keys.toList(), [2, 3]);
    });

    test('金額格式：幣別符號、千分位、依幣別小數位四捨五入', () {
      expect(formatTripMoney(12345.5, 'JPY'), '¥12,346', reason: 'JPY 0 位');
      expect(formatTripMoney(80000, 'TWD'), 'NT\$80,000');
      expect(formatTripMoney(12345.5, 'TWD'), 'NT\$12,345.5');
      expect(formatTripMoney(12.345, 'USD'), 'US\$12.35');
      expect(formatTripMoney(1234.5, 'MYR'), 'MYR 1,234.5', reason: '無符號的幣別');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // TripListPage
  // ══════════════════════════════════════════════════════════════════════════

  group('TripListPage', () {
    testWidgets('空白狀態：只顯示說明，「新增旅程」只有右下一個按鈕', (tester) async {
      final router = await pumpApp(tester, '/trips');

      expect(find.text('規劃你的下一趟旅程'), findsOneWidget);
      expect(find.text('點右下「新增旅程」，安排每天要去的地方。'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsNothing, reason: '空白狀態不放按鈕');
      expect(find.text('新增旅程'), findsOneWidget, reason: '只有一個新增入口');

      await tester.tap(find.byKey(const ValueKey('trip-new-fab')));
      await tester.pumpAndSettle();
      expect(find.byType(TripFormPage), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '旅程名稱'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(TripListPage), findsOneWidget);
    });

    testWidgets('旅程紀錄卡片：名稱、日期、國家、狀態進度、到達數、總花費，並依開始日期新到舊',
        (tester) async {
      repo.trips['old'] = testTrip('old',
          name: '舊旅程', start: DateTime(2025, 5, 1), end: DateTime(2025, 5, 2),
          status: TripStatus.done);
      repo.trips['new'] = testTrip('new',
          name: '新旅程', status: TripStatus.ongoing);
      repo.stops['s1'] = testStop('s1', 'new', 0, status: StopStatus.arrived);
      repo.stops['s2'] = testStop('s2', 'new', 1);
      repo.expenses['e1'] = TripExpenseEntity(id: 'e1', tripId: 'new',
          amount: 1200, category: 'food', spentAt: DateTime(2026, 12, 1, 12));

      await pumpApp(tester, '/trips');

      String text(String key) =>
          tester.widget<Text>(find.byKey(ValueKey(key))).data!;
      expect(find.text('新旅程'), findsOneWidget);
      expect(find.text('2026/12/01 – 2026/12/03'), findsOneWidget);
      expect(find.textContaining('日本'), findsNWidgets(2));
      expect(find.byType(TripStatusBar), findsNothing, reason: '不再使用左側色條');
      expect(text('trip-record-headline-new'), startsWith('進行中 · '));
      expect(text('trip-record-headline-old'), '已完成',
          reason: '沒有地點時無法計算達成率，只顯示狀態');
      expect(text('trip-record-arrived-new'), '已到達 1/2 個地點');
      expect(text('trip-record-arrived-old'), '尚未安排地點');
      expect(text('trip-record-spent-new'), '總花費 ¥1,200');
      expect(text('trip-record-spent-old'), '總花費 ¥0');

      final newY = tester.getTopLeft(find.text('新旅程')).dy;
      final oldY = tester.getTopLeft(find.text('舊旅程')).dy;
      expect(newY, lessThan(oldY), reason: '開始日期較新的排前面');
    });

    testWidgets('日期解析為 1970-01-01 時顯示「日期未設定」', (tester) async {
      repo.trips['t'] = testTrip('t', start: DateTime.fromMillisecondsSinceEpoch(0));
      await pumpApp(tester, '/trips');
      expect(find.text('日期未設定'), findsOneWidget);
    });

    testWidgets('⋮ 刪除：共用對話框文案正確，取消不刪、確認才刪', (tester) async {
      repo.trips['t'] = testTrip('t', name: '東京');
      await pumpApp(tester, '/trips');

      // 左滑刪除已移除，改由卡片尾端「⋮」→ 刪除
      Future<void> openDelete() async {
        await tester.tap(find.byKey(const ValueKey('trip-card-menu-t')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('action-menu-delete')));
        await tester.pumpAndSettle();
      }

      await openDelete();
      expect(find.text('刪除旅程'), findsOneWidget, reason: '對話框標題');
      expect(
        find.text('確定要刪除「東京」嗎？\n'
            '會一併刪除此旅程的所有地點與花費，不會刪除任何標記。\n'
            '此操作無法復原。'),
        findsOneWidget,
      );
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.deletedTripIds, isEmpty);
      expect(find.text('東京'), findsOneWidget);

      await openDelete();
      await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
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
      repo.trips['t'] = testTrip('t', name: '東京', budget: 12000);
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
      repo.trips['t'] = testTrip('t',
          start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 5));
      repo.stops['a'] = testStop('a', 't', 0);
      repo.stops['b'] = testStop('b', 't', 3);
      repo.stops['c'] = testStop('c', 't', 4);
      repo.stops['d'] = testStop('d', 't', 4, order: 1);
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
      repo.trips['t'] = testTrip('t', name: '東京');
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
      repo.trips['t'] = testTrip('t', name: '東京', status: TripStatus.ongoing);
      repo.stops['a'] = testStop('a', 't', 0, time: '09:30', category: 'food');
      // 標記已被刪除：資料層讀出 markerId 為 null，照常顯示
      repo.stops['b'] = testStop('b', 't', 0, markerId: null, order: 1);
      await pumpApp(tester, '/trips/t');

      expect(find.text('進行中'), findsOneWidget);
      expect(find.text('¥80,000'), findsOneWidget);
      expect(find.text('Day 1'), findsOneWidget);
      expect(find.text('Day 3'), findsOneWidget);
      expect(find.text('Day 4'), findsNothing);
      expect(find.text('花費'), findsOneWidget, reason: 'Day 分頁之後的花費分頁');
      expect(find.text('12/01'), findsOneWidget);
      expect(find.text('12/03'), findsOneWidget);

      expect(find.text('地點 a'), findsOneWidget);
      expect(find.text('09:30'), findsOneWidget);
      // 種類圖示方塊（1.9.0 起取代 emoji）
      expect(
          find.byWidgetPredicate(
              (w) => w is CategoryTile && w.category == MarkerCategory.food),
          findsOneWidget);
      expect(find.text('地點 b'), findsOneWidget);
      // 時間只在有設定時顯示（沒有時間的地點不顯示佔位符號）
      expect(find.text('--:--'), findsNothing);
      expect(find.text('¥1,500'), findsNWidgets(2));

      await tester.tap(find.text('Day 2'));
      await tester.pumpAndSettle();
      expect(find.text('這一天還沒有行程'), findsOneWidget);
    });

    testWidgets('日期未設定：顯示「日期未設定」，仍可看到所有地點', (tester) async {
      repo.trips['t'] = testTrip('t',
          start: DateTime.fromMillisecondsSinceEpoch(0),
          end: DateTime.fromMillisecondsSinceEpoch(0));
      repo.stops['a'] = testStop('a', 't', 1);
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
