// 旅程清單分頁（UX 批次 C）
//
// - 兩個分頁：旅程規劃（規劃中）、旅程紀錄（進行中、已完成）
// - 第一次載入：有進行中的旅程就開在旅程紀錄，否則開在旅程規劃
// - 「新增旅程」只在旅程規劃分頁右下顯示
// - 規劃卡片：沒有狀態色條；倒數（今天 / 明天 / N 天 / 已過 / 未設定）與準備度
// - 規劃中依出發日由近到遠，日期未設定的排最後
// - 旅程紀錄卡片：進行中第幾天、已完成達成率、到達進度、總花費
// - 標題列與系統返回鍵：回到首頁（沒有上一頁時也一樣）
// - 倒數與準備度的計算（daysUntilDeparture、tripReadiness）

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/widgets/thick/thick.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_list_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_format.dart';

import 'support/fake_trip_repository.dart';

void main() {
  final today = DateTime(2026, 12, 10, 9);
  late FakeTripRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = FakeTripRepository();
  });

  /// [fromHome]：從首頁 push 進入（有上一頁）；否則直接開在 /trips（沒有上一頁）
  Future<void> pump(WidgetTester tester, {bool fromHome = false}) async {
    final router = GoRouter(
      initialLocation: fromHome ? '/' : '/trips',
      routes: [
        GoRoute(
          path: '/',
          builder: (c, __) => Scaffold(
            body: TextButton(
              onPressed: () => GoRouter.of(c).push('/trips'),
              child: const Text('home'),
            ),
          ),
        ),
        GoRoute(
          path: '/trips',
          builder: (_, __) => TripListPage(clock: () => today),
          routes: [
            GoRoute(
                path: 'new',
                builder: (_, __) => const Scaffold(body: Text('new-trip'))),
            GoRoute(
              path: ':id',
              builder: (_, s) =>
                  Scaffold(body: Text('detail ${s.pathParameters['id']}')),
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
    if (fromHome) {
      await tester.tap(find.text('home'));
      await tester.pumpAndSettle();
    }
  }

  Future<void> openTab(WidgetTester tester, String tab) async {
    await tester.tap(find.byKey(ValueKey('trip-tab-$tab')));
    await tester.pumpAndSettle();
  }

  final fab = find.byKey(const ValueKey('trip-new-fab'));

  group('分頁', () {
    testWidgets('規劃中只在旅程規劃；進行中、已完成只在旅程紀錄', (tester) async {
      repo.trips['plan'] = testTrip('plan', name: '大阪',
          start: DateTime(2026, 12, 20), end: DateTime(2026, 12, 22));
      repo.trips['on'] = testTrip('on', name: '東京', status: TripStatus.ongoing);
      repo.trips['done'] =
          testTrip('done', name: '京都', status: TripStatus.done);
      await pump(tester);

      // 有進行中 → 預設開在旅程紀錄
      expect(find.text('東京'), findsOneWidget);
      expect(find.text('京都'), findsOneWidget);
      expect(find.text('大阪'), findsNothing);
      expect(fab, findsNothing, reason: '旅程紀錄不顯示新增旅程');

      await openTab(tester, 'planning');
      expect(find.text('大阪'), findsOneWidget);
      expect(find.text('東京'), findsNothing);
      expect(find.text('京都'), findsNothing);
      expect(fab, findsOneWidget);
    });

    testWidgets('沒有進行中 → 預設開在旅程規劃', (tester) async {
      repo.trips['plan'] = testTrip('plan', name: '大阪');
      repo.trips['done'] =
          testTrip('done', name: '京都', status: TripStatus.done);
      await pump(tester);
      expect(find.text('大阪'), findsOneWidget);
      expect(fab, findsOneWidget);
    });

    testWidgets('「新增旅程」前往新增頁', (tester) async {
      await pump(tester);
      await tester.tap(fab);
      await tester.pumpAndSettle();
      expect(find.text('new-trip'), findsOneWidget);
    });

    testWidgets('旅程紀錄沒有資料時顯示專屬說明（無按鈕）', (tester) async {
      repo.trips['plan'] = testTrip('plan', name: '大阪');
      await pump(tester);
      await openTab(tester, 'records');
      expect(find.text('還沒有旅程紀錄'), findsOneWidget);
      expect(find.text('旅程狀態改為進行中或已完成後，會出現在這裡。'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsNothing);
    });

    testWidgets('進行中與已完成卡片都有「記一筆」；規劃卡片沒有', (tester) async {
      repo.trips['plan'] = testTrip('plan', name: '大阪');
      repo.trips['on'] = testTrip('on', name: '東京', status: TripStatus.ongoing);
      repo.trips['done'] =
          testTrip('done', name: '京都', status: TripStatus.done);
      await pump(tester);
      expect(find.byKey(const ValueKey('trip-card-expense-on')), findsOneWidget);
      expect(
          find.byKey(const ValueKey('trip-card-expense-done')), findsOneWidget);
      await openTab(tester, 'planning');
      expect(
          find.byKey(const ValueKey('trip-card-expense-plan')), findsNothing);
    });
  });

  group('規劃卡片', () {
    testWidgets('沒有狀態色條；顯示倒數、準備度，點擊進詳情', (tester) async {
      // 12/12 ~ 12/15 共 4 天；第 1、3 天有地點（第 1 天兩個只算一天）
      repo.trips['p'] = testTrip('p', name: '大阪',
          start: DateTime(2026, 12, 12), end: DateTime(2026, 12, 15));
      repo.stops
        ..['a'] = testStop('a', 'p', 0)
        ..['b'] = testStop('b', 'p', 0, order: 1)
        ..['c'] = testStop('c', 'p', 2);
      await pump(tester);

      expect(find.byKey(const ValueKey('trip-plan-card-p')), findsOneWidget);
      expect(
          find.byWidgetPredicate((w) =>
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value.startsWith('trip-status-bar')),
          findsNothing,
          reason: '規劃卡片不用左側色條');
      expect(find.text('還有 2 天出發'), findsOneWidget);
      expect(find.text('已安排 2/4 天'), findsOneWidget);
      expect(find.text('3 個地點'), findsOneWidget);
      final bar = tester.widget<ThickProgressBar>(find.descendant(
          of: find.byKey(const ValueKey('trip-plan-card-p')),
          matching: find.byType(ThickProgressBar)));
      expect(bar.value, 0.5);

      await tester.tap(find.text('大阪'));
      await tester.pumpAndSettle();
      expect(find.text('detail p'), findsOneWidget);
    });

    testWidgets('倒數文案：今天、明天、已過、未設定；依出發日近到遠、未設定排最後',
        (tester) async {
      repo.trips
        ..['unset'] = testTrip('unset', name: '未定',
            start: DateTime.fromMillisecondsSinceEpoch(0),
            end: DateTime.fromMillisecondsSinceEpoch(0))
        ..['tomorrow'] = testTrip('tomorrow', name: '明天',
            start: DateTime(2026, 12, 11), end: DateTime(2026, 12, 12))
        ..['today'] = testTrip('today', name: '今天',
            start: DateTime(2026, 12, 10), end: DateTime(2026, 12, 12))
        ..['past'] = testTrip('past', name: '過期',
            start: DateTime(2026, 12, 7), end: DateTime(2026, 12, 8));
      await pump(tester);

      String countdown(String id) => tester
          .widget<Text>(find.byKey(ValueKey('trip-countdown-$id')))
          .data!;
      expect(countdown('today'), '今天出發');
      expect(countdown('tomorrow'), '明天出發');
      expect(countdown('past'), '已過出發日 3 天');

      double y(String name) => tester.getTopLeft(find.text(name)).dy;
      expect(y('過期'), lessThan(y('今天')));
      expect(y('今天'), lessThan(y('明天')));
      // 最後一張可能在畫面外（清單是延遲建立的），先捲到它
      await tester.scrollUntilVisible(
          find.byKey(const ValueKey('trip-countdown-unset')), 200,
          scrollable: find.descendant(
              of: find.byKey(const PageStorageKey('trip-list-planning')),
              matching: find.byType(Scrollable)));
      expect(countdown('unset'), '尚未設定日期');
      expect(y('明天'), lessThan(y('未定')), reason: '日期未設定排最後');
    });
  });

  group('旅程紀錄卡片', () {
    testWidgets('進行中顯示第幾天；已完成顯示達成率；到達進度與總花費', (tester) async {
      // 今天 12/10：12/9 ~ 12/12 → 第 2 天／共 4 天
      repo.trips['on'] = testTrip('on', name: '東京', status: TripStatus.ongoing,
          start: DateTime(2026, 12, 9), end: DateTime(2026, 12, 12));
      repo.trips['done'] = testTrip('done', name: '京都', status: TripStatus.done,
          start: DateTime(2026, 11, 1), end: DateTime(2026, 11, 3));
      repo.stops
        ..['a'] = testStop('a', 'done', 0, status: StopStatus.arrived)
        ..['b'] = testStop('b', 'done', 0, status: StopStatus.arrived, order: 1)
        ..['c'] = testStop('c', 'done', 1, status: StopStatus.arrived)
        ..['d'] = testStop('d', 'done', 2, status: StopStatus.skipped);
      await pump(tester);

      String text(String key) =>
          tester.widget<Text>(find.byKey(ValueKey(key))).data!;
      expect(find.byKey(const ValueKey('trip-record-card-on')), findsOneWidget);
      expect(text('trip-record-headline-on'), '進行中 · 第 2 天／共 4 天');
      expect(text('trip-record-headline-done'), '已完成 · 達成率 75%');
      expect(text('trip-record-arrived-done'), '已到達 3/4 個地點');
      expect(text('trip-record-arrived-on'), '尚未安排地點');
      expect(text('trip-record-spent-on'), '總花費 ¥0');
      final bar = tester.widget<ThickProgressBar>(find.descendant(
          of: find.byKey(const ValueKey('trip-record-card-done')),
          matching: find.byType(ThickProgressBar)));
      expect(bar.value, 0.75);
    });
  });

  group('返回首頁', () {
    testWidgets('從首頁進來：標題列返回鍵回到首頁', (tester) async {
      await pump(tester, fromHome: true);
      expect(find.byType(TripListPage), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('trip-list-home')));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(find.byType(TripListPage), findsNothing);
    });

    testWidgets('沒有上一頁（例如刪除旅程後）：標題列返回鍵仍回到首頁', (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('trip-list-home')));
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('沒有上一頁：系統返回鍵回到首頁，不離開 App', (tester) async {
      await pump(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });
  });

  group('計算', () {
    test('daysUntilDeparture', () {
      DateTime d(int day) => DateTime(2026, 12, day);
      expect(daysUntilDeparture(testTrip('t', start: d(10), end: d(11)), today),
          0);
      expect(daysUntilDeparture(testTrip('t', start: d(25), end: d(26)), today),
          15);
      expect(daysUntilDeparture(testTrip('t', start: d(1), end: d(2)), today),
          -9);
      expect(
          daysUntilDeparture(
              testTrip('t', start: DateTime.fromMillisecondsSinceEpoch(0)),
              today),
          isNull);
    });

    test('tripReadiness：同一天多個地點算一天；超出日期範圍不計', () {
      final trip = testTrip('t',
          start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 3));
      final stops = [
        testStop('a', 't', 0),
        testStop('b', 't', 0, order: 1),
        testStop('c', 't', 2),
        testStop('d', 't', 5), // 超出 3 天
      ];
      expect(tripReadiness(trip, stops), (plannedDays: 2, totalDays: 3));
      expect(tripReadiness(trip, const []), (plannedDays: 0, totalDays: 3));
    });
  });
}
