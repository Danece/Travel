// 旅程刪除入口測試：詳情頁「更多」選單、編輯表單底部按鈕、列表卡片 ⋮ 選單
//
// - 三個入口都能刪除；取消不刪除
// - 成功：詳情頁 / 表單返回列表並顯示「已刪除旅程」
// - 旅程已不存在（StateError）：顯示「這趟旅程已不存在」並返回列表，不閃退
// - 刪除期間按鈕不可重複點擊
// - 不會呼叫任何標記寫入方法（markers 筆數不變另以真實資料庫在 notifier 測試驗證）

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_form_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_list_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

import 'support/fake_trip_repository.dart';

// 共用刪除確認對話框的內文（標題「刪除旅程」）
const _confirmText = '確定要刪除「東京」嗎？\n'
    '會一併刪除此旅程的所有地點與花費，不會刪除任何標記。\n'
    '此操作無法復原。';

void main() {
  late FakeTripRepository repo;
  final markers = [testMarker('m1'), testMarker('m2')];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeMarkerNotifier.writeCalls.clear();
    repo = FakeTripRepository();
    repo.trips['t'] = testTrip('t', name: '東京');
    repo.stops['s'] = testStop('s', 't', 0, sourceMarkerId: 'm1');
  });

  /// 從 [location] 開始；列表在路由堆疊底層，詳情與表單都可 pop 回列表
  Future<GoRouter> pumpApp(WidgetTester tester, String location) async {
    final router = GoRouter(
      initialLocation: '/trips',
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
      overrides: [
        tripRepositoryProvider.overrideWithValue(repo),
        markerNotifierProvider.overrideWith(() => FakeMarkerNotifier(markers)),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    if (location != '/trips') {
      router.push(location);
      await tester.pumpAndSettle();
    }
    return router;
  }

  Future<void> openDetailMenuDelete(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('trip-detail-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除旅程').last);
    await tester.pumpAndSettle();
  }

  Future<void> confirm(WidgetTester tester) async {
    expect(find.text(_confirmText), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
    await tester.pumpAndSettle();
  }

  void expectOnListPage() {
    expect(find.byType(TripListPage), findsOneWidget);
    expect(find.byType(TripDetailPage), findsNothing);
    expect(find.byType(TripFormPage), findsNothing);
  }

  void expectMarkersUntouched() {
    expect(FakeMarkerNotifier.writeCalls, isEmpty, reason: '不得呼叫標記寫入方法');
    expect(markers, hasLength(2));
  }

  // ══════════════════════════════════════════════════════════════════════════
  // a. 詳情頁「更多」選單
  // ══════════════════════════════════════════════════════════════════════════

  group('詳情頁更多選單', () {
    testWidgets('選單包含「編輯旅程」「刪除旅程」；編輯可進入表單', (tester) async {
      await pumpApp(tester, '/trips/t');
      await tester.tap(find.byKey(const ValueKey('trip-detail-menu')));
      await tester.pumpAndSettle();
      expect(find.text('編輯旅程'), findsWidgets);
      expect(find.text('刪除旅程'), findsOneWidget);

      await tester.tap(find.text('編輯旅程').last);
      await tester.pumpAndSettle();
      expect(find.byType(TripFormPage), findsOneWidget);
    });

    testWidgets('取消 → 不刪除，留在詳情頁', (tester) async {
      await pumpApp(tester, '/trips/t');
      await openDetailMenuDelete(tester);
      expect(find.text(_confirmText), findsOneWidget);

      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      expect(repo.trips.containsKey('t'), isTrue);
      expect(repo.deleteCalls, 0);
      expect(find.byType(TripDetailPage), findsOneWidget);
    });

    testWidgets('確認 → 刪除並返回列表，顯示「已刪除旅程」', (tester) async {
      await pumpApp(tester, '/trips/t');
      await openDetailMenuDelete(tester);
      await confirm(tester);

      expect(repo.trips, isEmpty);
      expect(repo.stops, isEmpty, reason: '旅程的地點一併刪除');
      expectOnListPage();
      expect(find.text('已刪除旅程'), findsOneWidget);
      expect(find.text('規劃你的下一趟旅程'), findsOneWidget);
      expectMarkersUntouched();
    });

    testWidgets('旅程已不存在 → 顯示「這趟旅程已不存在」並返回列表，不閃退', (tester) async {
      await pumpApp(tester, '/trips/t');
      repo.trips.remove('t'); // 在別處被刪除，畫面尚未重新整理

      await openDetailMenuDelete(tester);
      await confirm(tester);

      expect(tester.takeException(), isNull);
      expectOnListPage();
      expect(find.text('這趟旅程已不存在'), findsOneWidget);
    });

    testWidgets('刪除期間選單停用（顯示轉圈），不可重複刪除', (tester) async {
      repo.deleteGate = Completer<void>();
      await pumpApp(tester, '/trips/t');
      await openDetailMenuDelete(tester);
      await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      final menu = tester.widget<PopupMenuButton<Object?>>(find.descendant(
          of: find.byKey(const ValueKey('trip-detail-menu')),
          matching: find.byWidgetPredicate((w) => w is PopupMenuButton)));
      expect(menu.enabled, isFalse);
      // AppBar 不再有獨立的編輯圖示
      expect(find.widgetWithIcon(IconButton, Icons.edit_outlined), findsNothing);
      expect(repo.deleteCalls, 1);

      repo.deleteGate!.complete();
      await tester.pumpAndSettle();
      expect(repo.deleteCalls, 1);
      expectOnListPage();
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // b. 編輯表單底部按鈕
  // ══════════════════════════════════════════════════════════════════════════

  group('編輯表單刪除按鈕', () {
    Finder deleteButton() => find.byKey(const ValueKey('trip-form-delete'));

    Future<void> scrollToDelete(WidgetTester tester) async {
      await tester.scrollUntilVisible(deleteButton(), 200,
          scrollable: find.byType(Scrollable).first);
    }

    testWidgets('只有編輯模式有刪除按鈕，新增模式沒有', (tester) async {
      await pumpApp(tester, '/trips/new');
      // 捲到表單最底部
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
      await tester.pumpAndSettle();
      expect(find.text('備註'), findsOneWidget, reason: '已在表單底部');
      expect(deleteButton(), findsNothing);
      expect(find.text('刪除旅程'), findsNothing);
    });

    testWidgets('取消 → 不刪除；確認 → 刪除並返回列表，顯示「已刪除旅程」', (tester) async {
      await pumpApp(tester, '/trips/t/edit');
      await scrollToDelete(tester);

      await tester.tap(deleteButton());
      await tester.pumpAndSettle();
      expect(find.text(_confirmText), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.trips.containsKey('t'), isTrue);

      await tester.tap(deleteButton());
      await tester.pumpAndSettle();
      await confirm(tester);

      expect(repo.trips, isEmpty);
      expectOnListPage();
      expect(find.text('已刪除旅程'), findsOneWidget);
      expectMarkersUntouched();
    });

    testWidgets('旅程已不存在 → 顯示「這趟旅程已不存在」並返回列表', (tester) async {
      await pumpApp(tester, '/trips/t/edit');
      await scrollToDelete(tester);
      repo.trips.remove('t');

      await tester.tap(deleteButton());
      await tester.pumpAndSettle();
      await confirm(tester);

      expect(tester.takeException(), isNull);
      expectOnListPage();
      expect(find.text('這趟旅程已不存在'), findsOneWidget);
    });

    testWidgets('刪除期間刪除與儲存按鈕停用', (tester) async {
      repo.deleteGate = Completer<void>();
      await pumpApp(tester, '/trips/t/edit');
      await scrollToDelete(tester);

      await tester.tap(deleteButton());
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
      await tester.pump();

      expect(tester.widget<TextButton>(deleteButton()).onPressed, isNull);
      expect(
          tester.widget<TextButton>(find.widgetWithText(TextButton, '儲存'))
              .onPressed,
          isNull);

      repo.deleteGate!.complete();
      await tester.pumpAndSettle();
      expect(repo.deleteCalls, 1);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // c. 列表卡片 ⋮ 選單（已移除左滑刪除）
  // ══════════════════════════════════════════════════════════════════════════

  group('列表卡片選單', () {
    Future<void> openCardMenu(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('trip-card-menu-t')));
      await tester.pumpAndSettle();
    }

    testWidgets('⋮ →「編輯」進入編輯表單', (tester) async {
      await pumpApp(tester, '/trips');
      await openCardMenu(tester);
      await tester.tap(find.text('編輯'));
      await tester.pumpAndSettle();
      expect(find.byType(TripFormPage), findsOneWidget);
    });

    testWidgets('⋮ →「刪除」：取消不刪；確認後卡片消失並顯示「已刪除旅程」', (tester) async {
      await pumpApp(tester, '/trips');

      await openCardMenu(tester);
      await tester.tap(find.text('刪除'));
      await tester.pumpAndSettle();
      expect(find.text(_confirmText), findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.deleteCalls, 0);
      expect(find.text('東京'), findsOneWidget);

      await openCardMenu(tester);
      await tester.tap(find.text('刪除'));
      await tester.pumpAndSettle();
      await confirm(tester);

      expect(repo.trips, isEmpty);
      expect(find.text('東京'), findsNothing);
      expect(find.text('已刪除旅程'), findsOneWidget);
      expectMarkersUntouched();
    });

    testWidgets('⋮ →「刪除」時旅程已不存在 → 提示且不閃退', (tester) async {
      await pumpApp(tester, '/trips');
      repo.trips.remove('t');

      await openCardMenu(tester);
      await tester.tap(find.text('刪除'));
      await tester.pumpAndSettle();
      await confirm(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('這趟旅程已不存在'), findsOneWidget);
      expect(find.text('東京'), findsNothing);
    });

    testWidgets('已移除左滑刪除：左滑不出現確認框、不刪除', (tester) async {
      await pumpApp(tester, '/trips');
      expect(find.byType(Dismissible), findsNothing);
      await tester.drag(find.text('東京'), const Offset(-600, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('delete-confirm-dialog')), findsNothing);
      expect(repo.deleteCalls, 0);
      // UX 批次 C：左右滑動改為切換「旅程規劃 / 旅程紀錄」分頁；旅程仍在
      expect(repo.trips.containsKey('t'), isTrue);
    });
  });
}
