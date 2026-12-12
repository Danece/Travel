// 記帳畫面測試
//
// - TripDetailPage：常駐「記一筆」、表單存檔後留在原頁並顯示「已記錄 ¥1,200」、
//   預設關聯地點、金額驗證、花費分頁（分組、小計、預算、超支）、地點小計、
//   編輯 / 刪除（確認）、花費已不存在時顯示提示不閃退
// - g. 首頁捷徑：無進行中旅程時顯示「記一筆」；多個時標示要先選行程；
//   單一進行中旅程時點擊可直接記帳（選行程的完整分支見 quick_expense_test.dart）

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/widgets/home_expense_shortcut.dart';

import 'support/fake_trip_repository.dart';

void main() {
  late FakeTripRepository repo;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = FakeTripRepository();
    // 旅程 12/01 ~ 12/03，JPY，預算 80,000
    repo.trips['t'] = testTrip('t', name: '東京');
    repo.stops['a'] = testStop('a', 't', 0, order: 0, budget: null);
    repo.stops['b'] = testStop('b', 't', 0, order: 1, budget: null);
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
        markerNotifierProvider.overrideWith(() => FakeMarkerNotifier(const [])),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  Future<void> openExpenseTab(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('tab-expenses')));
    await tester.pumpAndSettle();
  }

  // 唯一的新增入口「新增」→ 記一筆
  Future<void> tapFab(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('fab-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-menu-expense')));
    await tester.pumpAndSettle();
  }

  TripExpenseEntity expense(String id, double amount, DateTime at,
          {String? stop, String? note, String category = 'food'}) =>
      TripExpenseEntity(
          id: id,
          tripId: 't',
          amount: amount,
          spentAt: at,
          stopId: stop,
          note: note,
          category: category);

  group('記一筆', () {
    testWidgets('唯一的新增入口「新增」常駐（Day 分頁與花費分頁）', (tester) async {
      await pumpDetail(tester);
      expect(find.byKey(const ValueKey('fab-add')), findsOneWidget);
      await openExpenseTab(tester);
      expect(find.byKey(const ValueKey('fab-add')), findsOneWidget);
      expect(find.byKey(const ValueKey('fab-add-expense')), findsNothing,
          reason: '舊的「記一筆」浮動按鈕已移除');
    });

    testWidgets('輸入金額、選分類 → 存檔後留在原頁並顯示「已記錄 ¥1,200」',
        (tester) async {
      await pumpDetail(tester);
      await tapFab(tester);

      // 金額欄位自動聚焦
      final amount = find.byKey(const ValueKey('expense-amount'));
      final field = tester.widget<TextField>(
          find.descendant(of: amount, matching: find.byType(TextField)));
      expect(field.autofocus, isTrue);
      expect(field.keyboardType,
          const TextInputType.numberWithOptions(decimal: false),
          reason: 'JPY 沒有小數');

      await tester.enterText(amount, '1200');
      await tester.tap(find.byKey(const ValueKey('expense-cat-transport')));
      await tester.enterText(find.byKey(const ValueKey('expense-note')), '地鐵');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();

      expect(find.text('已記錄 ¥1,200'), findsOneWidget);
      expect(find.byType(TripDetailPage), findsOneWidget, reason: '留在原頁');
      final saved = repo.expenses.values.single;
      expect(saved.amount, 1200);
      expect(saved.category, 'transport');
      expect(saved.note, '地鐵');
      expect(saved.stopId, isNull, reason: '今天沒有已到達的地點');
    });

    testWidgets('預設關聯今天最近一個已到達的地點', (tester) async {
      final now = DateTime.now();
      repo.stops['a'] = repo.stops['a']!.copyWith(
          status: StopStatus.arrived,
          arrivedAt: now.subtract(const Duration(minutes: 30)));
      repo.stops['b'] = repo.stops['b']!.copyWith(
          status: StopStatus.arrived,
          arrivedAt: now.subtract(const Duration(minutes: 5)));
      await pumpDetail(tester);
      await tapFab(tester);

      expect(find.text('Day 1・地點 b'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('expense-amount')), '500');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();
      expect(repo.expenses.values.single.stopId, 'b');
    });

    testWidgets('金額驗證：0、超出小數位不可存檔', (tester) async {
      await pumpDetail(tester);
      await tapFab(tester);
      final amount = find.byKey(const ValueKey('expense-amount'));

      await tester.enterText(amount, '0');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();
      expect(find.text('金額必須大於 0'), findsOneWidget);

      await tester.enterText(amount, '12.5');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();
      expect(find.text('此幣別不可有小數'), findsOneWidget);

      await tester.enterText(amount, '');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();
      expect(find.text('請輸入金額'), findsOneWidget);
      expect(repo.expenses, isEmpty);
    });
  });

  group('花費分頁', () {
    testWidgets('依日期分組與小計；摘要顯示總花費 / 預算與進度條', (tester) async {
      repo.expenses
        ..['e1'] = expense('e1', 1200, DateTime(2026, 12, 1, 12), note: '拉麵', stop: 'a')
        ..['e2'] = expense('e2', 800, DateTime(2026, 12, 1, 18), category: 'ticket')
        ..['e3'] = expense('e3', 3000, DateTime(2026, 12, 2, 10), category: 'shopping');
      await pumpDetail(tester);
      await openExpenseTab(tester);

      expect(find.byKey(const ValueKey('expense-total')), findsOneWidget);
      expect(find.text('¥5,000'), findsOneWidget);
      expect(find.text('／ 預算 ¥80,000'), findsOneWidget);
      expect(find.byKey(const ValueKey('expense-progress')), findsOneWidget);
      expect(find.byKey(const ValueKey('expense-over')), findsNothing);

      expect(find.text('2026/12/02'), findsOneWidget);
      expect(find.text('2026/12/01'), findsOneWidget);
      expect(find.text('¥3,000'), findsNWidgets(2), reason: '12/02 小計與單筆');
      expect(find.text('¥2,000'), findsOneWidget, reason: '12/01 小計');
      expect(find.text('拉麵'), findsOneWidget);
      expect(find.text('12:00・地點 a'), findsOneWidget, reason: '時間與關聯地點');
      expect(find.text('門票'), findsOneWidget, reason: '無備註時顯示分類');
      // 12/02 的組排在 12/01 之前
      expect(tester.getTopLeft(find.text('2026/12/02')).dy,
          lessThan(tester.getTopLeft(find.text('2026/12/01')).dy));
    });

    testWidgets('超出預算：警示並標示超出金額', (tester) async {
      repo.expenses['e1'] = expense('e1', 80001, DateTime(2026, 12, 1, 12));
      await pumpDetail(tester);
      await openExpenseTab(tester);
      expect(find.text('超出預算 ¥1'), findsOneWidget);
    });

    testWidgets('未設定預算：只顯示總花費', (tester) async {
      repo.trips['t'] = testTrip('t', budget: null);
      repo.expenses['e1'] = expense('e1', 100, DateTime(2026, 12, 1, 12));
      await pumpDetail(tester);
      await openExpenseTab(tester);
      expect(find.byKey(const ValueKey('expense-total')), findsOneWidget);
      expect(find.byKey(const ValueKey('expense-progress')), findsNothing);
      expect(find.textContaining('預算 '), findsNothing);
    });

    testWidgets('沒有花費時顯示提示與 0 元總計', (tester) async {
      await pumpDetail(tester);
      await openExpenseTab(tester);
      expect(find.text('還沒有任何花費'), findsOneWidget);
      expect(find.text('¥0'), findsOneWidget);
    });

    testWidgets('地點列顯示該地點的花費小計（沒有花費的地點不顯示）', (tester) async {
      repo.expenses
        ..['e1'] = expense('e1', 1200, DateTime(2026, 12, 1, 12), stop: 'a')
        ..['e2'] = expense('e2', 300, DateTime(2026, 12, 1, 13), stop: 'a');
      await pumpDetail(tester);
      expect(find.text('花費 ¥1,500'), findsOneWidget);
      expect(find.byKey(const ValueKey('stop-expense-b')), findsNothing);
    });
  });

  group('編輯與刪除', () {
    setUp(() {
      repo.expenses['e1'] =
          expense('e1', 1200, DateTime(2026, 12, 1, 12), note: '拉麵');
    });

    Future<void> openE1(WidgetTester tester) async {
      await pumpDetail(tester);
      await openExpenseTab(tester);
      await tester.tap(find.text('拉麵'));
      await tester.pumpAndSettle();
    }

    testWidgets('點擊編輯：帶入原值，修改後更新', (tester) async {
      await openE1(tester);
      expect(find.text('編輯花費'), findsOneWidget);
      expect(find.widgetWithText(TextFormField, '1200'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('expense-amount')), '1500');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();
      expect(repo.expenses['e1']!.amount, 1500);
      expect(find.text('已更新花費'), findsOneWidget);
    });

    testWidgets('刪除需確認：取消不刪、確認才刪', (tester) async {
      await openE1(tester);
      await tester.tap(find.byKey(const ValueKey('expense-sheet-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('action-menu-delete')));
      await tester.pumpAndSettle();
      // 共用刪除確認對話框
      expect(find.text('刪除花費'), findsWidgets);
      expect(find.text('確定要刪除嗎？\n只會刪除這一筆花費。\n此操作無法復原。'),
          findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.expenses, contains('e1'));

      await tester.tap(find.byKey(const ValueKey('expense-sheet-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('action-menu-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
      await tester.pumpAndSettle();
      expect(repo.expenses, isEmpty);
      expect(find.text('已刪除花費'), findsOneWidget);
    });

    testWidgets('編輯時花費已被刪除 → 顯示「這筆花費已不存在」，不閃退', (tester) async {
      await openE1(tester);
      repo.expenses.remove('e1'); // 在別處被刪除
      await tester.enterText(find.byKey(const ValueKey('expense-amount')), '999');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();
      expect(find.text('這筆花費已不存在'), findsOneWidget);
      expect(find.byType(TripDetailPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('刪除時花費已不存在 → 顯示「這筆花費已不存在」', (tester) async {
      await openE1(tester);
      repo.expenses.remove('e1');
      await tester.tap(find.byKey(const ValueKey('expense-sheet-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('action-menu-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
      await tester.pumpAndSettle();
      expect(find.text('這筆花費已不存在'), findsOneWidget);
    });
  });

  // ── g. 首頁捷徑 ─────────────────────────────────────────────────────────

  group('g. 首頁「記一筆」捷徑', () {
    final today = DateTime(2026, 12, 10, 9);

    Future<void> pumpShortcut(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [tripRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(body: HomeExpenseShortcut(clock: () => today)),
        ),
      ));
      await tester.pumpAndSettle();
    }

    // v1.8 UX 批次 A：沒有進行中旅程時改為顯示「記一筆」並在點擊時提示
    // （分支細節見 quick_expense_test.dart）
    testWidgets('沒有進行中的旅程 → 顯示「記一筆」（點擊時提示）', (tester) async {
      repo.trips['done'] = testTrip('done', status: TripStatus.done);
      await pumpShortcut(tester);
      expect(find.byKey(const ValueKey('home-expense-shortcut')), findsOneWidget);
      expect(find.text('記一筆'), findsOneWidget);
    });

    testWidgets('多個進行中 → 標示要先選擇行程', (tester) async {
      repo.trips['old'] = testTrip('old',
          name: '京都', status: TripStatus.ongoing, start: DateTime(2026, 11, 20),
          end: DateTime(2026, 12, 20));
      repo.trips['new'] = testTrip('new',
          name: '東京五日遊', status: TripStatus.ongoing,
          start: DateTime(2026, 12, 8), end: DateTime(2026, 12, 12));
      await pumpShortcut(tester);
      expect(find.text('記一筆 · 選擇行程（2 個進行中）'), findsOneWidget);
    });

    testWidgets('點擊直接記帳，存檔後留在首頁並顯示提示', (tester) async {
      repo.trips['t'] = testTrip('t',
          name: '東京五日遊', status: TripStatus.ongoing,
          start: DateTime(2026, 12, 8), end: DateTime(2026, 12, 12));
      await pumpShortcut(tester);
      await tester.tap(find.byKey(const ValueKey('home-expense-shortcut')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('expense-amount')), '1200');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();

      expect(find.text('已記錄 ¥1,200'), findsOneWidget);
      expect(find.byKey(const ValueKey('home-expense-shortcut')), findsOneWidget);
      final saved = repo.expenses.values.single;
      expect(saved.tripId, 't');
      expect(saved.spentAt, today, reason: '時間預設為現在');
    });
  });
}
