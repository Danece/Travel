// 旅後總結頁畫面測試
//
// - 空資料：零地點、零花費、沒有計畫外到訪，都顯示友善文案，畫面不出現 NaN / Infinity
// - 達成率與「略過的地點不計入」開關
// - 花費：總額、超支警示、分類橫條（占比加總 100%）、平均每日
// - 未達成地點可直接切換狀態；計畫外到訪可展開清單
// - 旅程詳情：已完成的旅程顯示摘要卡，選單「查看總結」可進入總結頁

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_summary_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_arrival_coordinator.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

import 'support/fake_trip_repository.dart';

void main() {
  late FakeTripRepository repo;
  late List<MarkerEntity> markers;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = FakeTripRepository();
    markers = [];
    // 12/01 ~ 12/03，JPY，預算 80,000
    repo.trips['t'] = testTrip('t', name: '東京五日遊', status: TripStatus.done);
  });

  Future<void> pump(WidgetTester tester, {String location = '/trips/t/summary'}) async {
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/trips/:id',
          builder: (_, s) => TripDetailPage(tripId: s.pathParameters['id']!),
          routes: [
            GoRoute(
              path: 'summary',
              builder: (_, s) =>
                  TripSummaryPage(tripId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: 'share',
              builder: (_, s) =>
                  Scaffold(body: Text('share ${s.pathParameters['id']}')),
            ),
          ],
        ),
        GoRoute(
          path: '/marker/:id',
          builder: (_, s) => Scaffold(
              body: Text('marker-detail ${(s.extra! as MarkerEntity).title}')),
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repo),
        markerNotifierProvider.overrideWith(() => FakeMarkerNotifier(const [])),
        arrivalMarkerReaderProvider.overrideWithValue(() async => markers),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  /// 畫面上所有文字都不含 NaN / Infinity
  void expectNoNaN() {
    final texts = find.byType(Text).evaluate().map((e) {
      final w = e.widget as Text;
      return w.data ?? w.textSpan?.toPlainText() ?? '';
    }).join('\n');
    expect(texts, isNot(contains('NaN')));
    expect(texts, isNot(contains('Infinity')));
  }

  /// 捲動到元件出現，再把它捲到可視區頂端，避免點擊落在邊緣
  Future<void> scrollTo(WidgetTester tester, Finder f) async {
    await tester.scrollUntilVisible(f, 200,
        scrollable: find.byType(Scrollable).first);
    // 捲到畫面中央：避免目標停在底部被右下「分享」按鈕蓋住
    await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
    await tester.pumpAndSettle();
  }

  testWidgets('右下「分享」按鈕：開啟分享旅程頁', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('summary-share')));
    await tester.pumpAndSettle();
    expect(find.text('share t'), findsOneWidget);
  });

  testWidgets('空資料：零地點、零花費、無計畫外到訪都有友善文案', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('summary-no-stops')), findsOneWidget);
    expect(find.text('尚未安排地點'), findsNWidgets(2), reason: '達成率與未達成清單');
    expect(find.byKey(const ValueKey('summary-no-expenses')), findsOneWidget);
    expect(find.text('¥0'), findsOneWidget);
    expect(find.text('預算剩餘 ¥80,000'), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey('summary-no-unplanned')));
    expect(find.text('旅程期間沒有計畫外的到訪'), findsOneWidget);
    expect(find.text('平均每日 ¥0（共 3 天）'), findsOneWidget);
    await scrollTo(tester, find.byKey(const ValueKey('summary-day-2')));
    expect(find.text('沒有地點'), findsNWidgets(3));
    expectNoNaN();
  });

  testWidgets('全部略過時，切換「不計入」顯示友善文案而非 NaN', (tester) async {
    repo.stops['a'] = testStop('a', 't', 0, status: StopStatus.skipped);
    await pump(tester);
    expect(find.text('0%'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('summary-exclude-skipped')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('summary-all-skipped')), findsOneWidget);
    expectNoNaN();
  });

  group('有資料', () {
    setUp(() {
      repo.stops
        ..['a'] = testStop('a', 't', 0, status: StopStatus.arrived, order: 0)
        ..['b'] = testStop('b', 't', 0, status: StopStatus.skipped, order: 1)
        ..['c'] = testStop('c', 't', 1, order: 0)
        ..['d'] = testStop('d', 't', 2, status: StopStatus.arrived,
            markerId: 'bound', order: 0);
      repo.expenses
        ..['e1'] = TripExpenseEntity(id: 'e1', tripId: 't', amount: 60000,
            category: 'food', spentAt: DateTime(2026, 12, 1, 12))
        ..['e2'] = TripExpenseEntity(id: 'e2', tripId: 't', amount: 30000,
            category: 'shopping', spentAt: DateTime(2026, 12, 2, 15));
      markers = [
        MarkerEntity(id: 'free', title: '路邊咖啡', country: 'Japan',
            createdAt: DateTime(2026, 12, 2, 10, 30), latitude: 0, longitude: 0,
            rating: 4),
        MarkerEntity(id: 'bound', title: '已綁定', country: 'Japan',
            createdAt: DateTime(2026, 12, 3, 9), latitude: 0, longitude: 0,
            rating: 4),
        MarkerEntity(id: 'outside', title: '旅程外', country: 'Japan',
            createdAt: DateTime(2026, 12, 9), latitude: 0, longitude: 0,
            rating: 4),
      ];
    });

    testWidgets('達成率與「略過的地點不計入」', (tester) async {
      await pump(tester);
      expect(find.text('50%'), findsOneWidget);
      expect(find.text('已到達 2 / 4 個地點'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('summary-exclude-skipped')));
      await tester.pumpAndSettle();
      expect(find.text('67%'), findsOneWidget);
      expect(find.text('已到達 2 / 3 個地點'), findsOneWidget);
    });

    testWidgets('花費：超支警示、分類占比、平均每日', (tester) async {
      await pump(tester);
      expect(find.text('¥90,000'), findsOneWidget);
      expect(find.text('超出預算 ¥10,000'), findsOneWidget);
      final diff = tester.widget<Text>(find.byKey(const ValueKey('summary-budget-diff')));
      expect(diff.style?.color,
          Theme.of(tester.element(find.byType(TripSummaryPage))).colorScheme.error);
      expect(find.text('¥60,000・67%'), findsOneWidget);
      expect(find.text('¥30,000・33%'), findsOneWidget);
      await scrollTo(tester, find.byKey(const ValueKey('summary-average')));
      expect(find.text('平均每日 ¥30,000（共 3 天）'), findsOneWidget);
    });

    // UX 批次 B：狀態切換只保留旅程詳情的地點「⋮」，總結頁的標籤只顯示
    testWidgets('未達成地點：狀態標籤只顯示，點擊不再改狀態', (tester) async {
      await pump(tester);
      final row = find.byKey(const ValueKey('summary-unachieved-c'));
      await scrollTo(tester, row);
      expect(find.byKey(const ValueKey('summary-unachieved-b')), findsOneWidget,
          reason: '略過的也列出');
      expect(find.byKey(const ValueKey('summary-unachieved-a')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('stop-status-c')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stop-status-option-arrived')),
          findsNothing,
          reason: '不開啟狀態選單');
      expect(repo.stops['c']!.status, StopStatus.pending);
      expect(row, findsOneWidget);
    });

    testWidgets('計畫外到訪：只算旅程期間、未綁定的標記；展開後可進入標記詳情', (tester) async {
      await pump(tester);
      final tile = find.byKey(const ValueKey('summary-unplanned'));
      await scrollTo(tester, tile);
      expect(find.text('旅程期間有 1 個標記沒有對應任何地點'), findsOneWidget);
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('路邊咖啡'), findsOneWidget);
      expect(find.text('12/2 10:30'), findsOneWidget);
      await tester.tap(find.text('路邊咖啡'));
      await tester.pumpAndSettle();
      expect(find.text('marker-detail 路邊咖啡'), findsOneWidget);
      expect(FakeMarkerNotifier.writeCalls, isEmpty, reason: '只讀取標記');
    });

    testWidgets('每日到達明細', (tester) async {
      await pump(tester);
      await scrollTo(tester, find.byKey(const ValueKey('summary-day-2')));
      expect(find.text('已到達 1 / 2'), findsOneWidget);
      expect(find.text('已到達 0 / 1'), findsOneWidget);
      expect(find.text('已到達 1 / 1'), findsOneWidget);
    });

    testWidgets('旅程詳情：已完成的旅程顯示摘要卡，點擊進入總結', (tester) async {
      await pump(tester, location: '/trips/t');
      final card = find.byKey(const ValueKey('trip-done-summary'));
      expect(card, findsOneWidget);
      expect(find.text('達成率 50%'), findsOneWidget);
      expect(find.text('總花費 ¥90,000'), findsOneWidget);
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.byType(TripSummaryPage), findsOneWidget);
    });
  });

  testWidgets('進行中的旅程不顯示摘要卡；選單「查看總結」可進入', (tester) async {
    repo.trips['t'] = repo.trips['t']!.copyWith(status: TripStatus.ongoing);
    await pump(tester, location: '/trips/t');
    expect(find.byKey(const ValueKey('trip-done-summary')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('trip-detail-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('查看總結'));
    await tester.pumpAndSettle();
    expect(find.byType(TripSummaryPage), findsOneWidget);
  });

  testWidgets('已完成的旅程改回進行中後，總結仍可查看（數字即時計算）', (tester) async {
    repo.stops['a'] = testStop('a', 't', 0, status: StopStatus.arrived);
    repo.trips['t'] = repo.trips['t']!.copyWith(status: TripStatus.ongoing);
    await pump(tester);
    expect(find.text('100%'), findsOneWidget);
  });
}
