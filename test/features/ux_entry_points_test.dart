// UX 批次 B：操作入口一致性（介面層）
//
// 各頁「⋮」選單的項目與順序、移除的入口確實不存在、刪除先確認再執行（取消不刪）、
// 沒有分享的頁面不顯示分享、旅程詳情「新增」選單三個項目的順序與各自導向、
// 停靠點列的「⋮」與拖曳排序互不觸發、狀態標籤只顯示。
// 資料層以記憶體版 FakeTripRepository 與記錄呼叫的標記 notifier 取代。

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/models/map_picker_result.dart';
import 'package:travel_mark/features/marker/presentation/pages/marker_detail_page.dart';
import 'package:travel_mark/features/marker/presentation/pages/marker_page.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/pages/stop_edit_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_list_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

import 'trip/support/fake_trip_repository.dart';

/// 打開的「⋮」選單項目，依畫面由上到下（action-menu-xxx 的 xxx）
List<String> menuOrder(WidgetTester tester) {
  final items = find.byWidgetPredicate((w) =>
      w is PopupMenuItem &&
      w.key is ValueKey<String> &&
      (w.key as ValueKey<String>).value.startsWith('action-menu-'));
  final entries = [
    for (final e in items.evaluate())
      (
        tester.getTopLeft(find.byWidget(e.widget)).dy,
        (e.widget.key as ValueKey<String>).value.substring('action-menu-'.length),
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final e in entries) e.$2];
}

/// AppBar 內只有 [menuKey] 這個「⋮」（PopupMenuButton 本身會產生一個 IconButton）
void expectOnlyMenuInAppBar(WidgetTester tester, String menuKey) {
  final buttons =
      find.descendant(of: find.byType(AppBar), matching: find.byType(IconButton));
  expect(buttons, findsOneWidget);
  expect(
      find.descendant(
          of: find.byKey(ValueKey(menuKey)), matching: find.byType(IconButton)),
      findsOneWidget);
}

Future<void> openMenu(WidgetTester tester, String key) async {
  await tester.tap(find.byKey(ValueKey(key)));
  await tester.pumpAndSettle();
}

Future<void> tapItem(WidgetTester tester, String id) async {
  await tester.tap(find.byKey(ValueKey('action-menu-$id')));
  await tester.pumpAndSettle();
}

Future<void> tapConfirm(WidgetTester tester, {required bool ok}) async {
  await tester.tap(find.byKey(
      ValueKey(ok ? 'delete-confirm-ok' : 'delete-confirm-cancel')));
  await tester.pumpAndSettle();
}

/// 記錄刪除呼叫的標記 notifier（不碰資料庫）
class _RecordingMarkers extends MarkerNotifier {
  _RecordingMarkers(this.list);
  final List<MarkerEntity> list;
  final removed = <String>[];

  @override
  Future<List<MarkerEntity>> build() async => List.of(list);

  @override
  Future<void> remove(String id) async {
    removed.add(id);
    list.removeWhere((m) => m.id == id);
    ref.invalidateSelf();
  }
}

const _delegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

void main() {
  late FakeTripRepository repo;
  late int pickCalls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeMarkerNotifier.writeCalls.clear();
    repo = FakeTripRepository();
    pickCalls = 0;
    repo.trips['t'] = testTrip('t', name: '東京', status: TripStatus.ongoing);
    for (final (i, id) in ['a', 'b', 'c'].indexed) {
      repo.stops[id] = testStop(id, 't', 0, order: i, budget: null);
    }
    repo.expenses['e1'] = TripExpenseEntity(
        id: 'e1',
        tripId: 't',
        stopId: 'a',
        amount: 1200,
        category: 'food',
        spentAt: DateTime(2026, 12, 1, 12));
  });

  Future<MapPickerResult?> fakePick(BuildContext _) async {
    pickCalls++;
    return const MapPickerResult(latLng: LatLng(35.6, 139.7));
  }

  Future<void> pumpTrips(WidgetTester tester, String initial) async {
    final router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: '/trips', builder: (_, __) => const TripListPage()),
        GoRoute(
          path: '/trips/:id',
          builder: (_, s) => TripDetailPage(
              tripId: s.pathParameters['id']!, pickLocation: fakePick),
        ),
        GoRoute(
            path: '/trips/:id/share',
            builder: (_, __) => const Scaffold(body: Text('分享頁'))),
        GoRoute(
            path: '/trips/:id/edit',
            builder: (_, __) => const Scaffold(body: Text('編輯頁'))),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repo),
        markerNotifierProvider.overrideWith(
            () => FakeMarkerNotifier([testMarker('m1', title: '淺草寺')])),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 旅程清單
  // ══════════════════════════════════════════════════════════════════════════

  group('旅程清單', () {
    testWidgets('⋮：編輯、分享、刪除；沒有左滑刪除', (tester) async {
      await pumpTrips(tester, '/trips');
      expect(find.byType(Dismissible), findsNothing);
      await openMenu(tester, 'trip-card-menu-t');
      expect(menuOrder(tester), ['edit', 'share', 'delete']);
      await tapItem(tester, 'share');
      expect(find.text('分享頁'), findsOneWidget);
    });

    testWidgets('刪除先確認：取消不刪、確認才刪', (tester) async {
      await pumpTrips(tester, '/trips');
      await openMenu(tester, 'trip-card-menu-t');
      await tapItem(tester, 'delete');
      expect(find.byKey(const ValueKey('delete-confirm-dialog')), findsOneWidget);
      expect(repo.deleteCalls, 0, reason: '確認前不刪除');
      await tapConfirm(tester, ok: false);
      expect(repo.deleteCalls, 0);

      await openMenu(tester, 'trip-card-menu-t');
      await tapItem(tester, 'delete');
      await tapConfirm(tester, ok: true);
      expect(repo.deletedTripIds, ['t']);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 旅程詳情
  // ══════════════════════════════════════════════════════════════════════════

  group('旅程詳情', () {
    testWidgets('AppBar 只有一個 ⋮：編輯、分享、旅後總結、重新比對標記、刪除', (tester) async {
      await pumpTrips(tester, '/trips/t');
      // AppBar 內唯一的 IconButton 就是 ⋮ 本身（沒有獨立的編輯 / 分享 / 刪除圖示）
      expectOnlyMenuInAppBar(tester, 'trip-detail-menu');
      await openMenu(tester, 'trip-detail-menu');
      expect(menuOrder(tester),
          ['edit', 'share', 'extra-summary', 'extra-rematch', 'delete']);
    });

    testWidgets('移除的入口：底部兩顆按鈕、舊的「記一筆」浮動按鈕都不存在', (tester) async {
      await pumpTrips(tester, '/trips/t');
      expect(find.text('從地圖新增'), findsNothing);
      expect(find.text('選已有標記'), findsNothing);
      expect(find.byKey(const ValueKey('fab-add-expense')), findsNothing);
      expect(find.byType(FloatingActionButton), findsOneWidget,
          reason: '每頁只有一個新增入口');
    });

    testWidgets('「新增」選單順序：記一筆、從地圖新增地點、從標記挑選', (tester) async {
      await pumpTrips(tester, '/trips/t');
      await openMenu(tester, 'fab-add');
      final ys = [
        for (final k in ['expense', 'stopFromMap', 'stopFromMarkers'])
          tester.getTopLeft(find.byKey(ValueKey('add-menu-$k'))).dy,
      ];
      expect(ys[0] < ys[1] && ys[1] < ys[2], isTrue);
      expect(find.text('記一筆'), findsWidgets);
      expect(find.text('從地圖新增地點'), findsOneWidget);
      expect(find.text('從標記挑選'), findsOneWidget);
    });

    testWidgets('「新增」→ 記一筆：開啟記帳表單', (tester) async {
      await pumpTrips(tester, '/trips/t');
      await openMenu(tester, 'fab-add');
      await tester.tap(find.byKey(const ValueKey('add-menu-expense')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('expense-amount')), findsOneWidget);
    });

    testWidgets('「新增」→ 從地圖新增地點：選點後開啟新增地點頁', (tester) async {
      await pumpTrips(tester, '/trips/t');
      await openMenu(tester, 'fab-add');
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMap')));
      await tester.pumpAndSettle();
      expect(pickCalls, 1);
      expect(find.byType(StopEditPage), findsOneWidget);
    });

    testWidgets('「新增」→ 從標記挑選：開啟標記挑選面板', (tester) async {
      await pumpTrips(tester, '/trips/t');
      await openMenu(tester, 'fab-add');
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMarkers')));
      await tester.pumpAndSettle();
      expect(find.text('淺草寺'), findsOneWidget);
      expect(find.byType(CheckboxListTile), findsWidgets);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 停靠點
  // ══════════════════════════════════════════════════════════════════════════

  group('停靠點', () {
    testWidgets('列的 ⋮：編輯、變更狀態、刪除（沒有分享）', (tester) async {
      await pumpTrips(tester, '/trips/t');
      await openMenu(tester, 'stop-menu-a');
      expect(menuOrder(tester), ['edit', 'extra-status', 'delete']);
      expect(find.byKey(const ValueKey('action-menu-share')), findsNothing);
      await tapItem(tester, 'edit');
      expect(find.byType(StopEditPage), findsOneWidget);
    });

    testWidgets('狀態標籤只顯示；變更狀態只在 ⋮', (tester) async {
      await pumpTrips(tester, '/trips/t');
      await tester.tap(find.byKey(const ValueKey('stop-status-a')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('stop-status-option-skipped')),
          findsNothing,
          reason: '點標籤不開啟狀態選單');
      // 標籤不可點：點擊落在整列上，等同點列進入編輯頁；返回詳情頁
      if (find.byType(StopEditPage).evaluate().isNotEmpty) {
        await tester.pageBack();
        await tester.pumpAndSettle();
      }

      await openMenu(tester, 'stop-menu-a');
      await tapItem(tester, 'extra-status');
      await tester.tap(find.byKey(const ValueKey('stop-status-option-skipped')));
      await tester.pumpAndSettle();
      expect(repo.stops['a']!.status, StopStatus.skipped);
    });

    testWidgets('刪除先確認：取消不刪；確認才刪，關聯花費保留但不再關聯', (tester) async {
      await pumpTrips(tester, '/trips/t');
      await openMenu(tester, 'stop-menu-a');
      await tapItem(tester, 'delete');
      expect(find.text('刪除地點'), findsWidgets);
      await tapConfirm(tester, ok: false);
      expect(repo.stops, contains('a'));

      await openMenu(tester, 'stop-menu-a');
      await tapItem(tester, 'delete');
      await tapConfirm(tester, ok: true);
      expect(repo.stops.containsKey('a'), isFalse);
      expect(repo.expenses['e1']!.stopId, isNull);
      expect(find.text('地點 a'), findsNothing);
    });

    testWidgets('點「⋮」不會進編輯頁；長按「⋮」不會開始拖曳排序', (tester) async {
      await pumpTrips(tester, '/trips/t');
      // 點 ⋮：只開選單，不觸發整列點擊
      await openMenu(tester, 'stop-menu-a');
      expect(find.byType(StopEditPage), findsNothing);
      expect(menuOrder(tester), isNotEmpty);
      await tester.tapAt(const Offset(5, 5)); // 關閉選單
      await tester.pumpAndSettle();

      // 長按 ⋮ 後往下拖：不排序
      final gesture = await tester.startGesture(
          tester.getCenter(find.byKey(const ValueKey('stop-menu-a'))));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, 300));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(repo.reorderCalls, isEmpty);
      expect(find.byType(StopEditPage), findsNothing);
    });

    testWidgets('長按列的主體仍可拖曳排序，且不會打開選單', (tester) async {
      await pumpTrips(tester, '/trips/t');
      final gesture =
          await tester.startGesture(tester.getCenter(find.text('地點 a')));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, 300));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      expect(repo.reorderCalls.single.$3, ['b', 'c', 'a']);
      expect(menuOrder(tester), isEmpty, reason: '拖曳不會打開 ⋮ 選單');
    });

    testWidgets('停靠點編輯頁：AppBar ⋮ 只有刪除（沒有獨立的垃圾桶圖示）', (tester) async {
      await pumpTrips(tester, '/trips/t');
      await tester.tap(find.text('地點 b'));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsNothing);
      await openMenu(tester, 'stop-edit-menu');
      expect(menuOrder(tester), ['delete']);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 費用
  // ══════════════════════════════════════════════════════════════════════════

  group('費用', () {
    Future<void> openExpenseTab(WidgetTester tester) async {
      await pumpTrips(tester, '/trips/t');
      await tester.tap(find.byKey(const ValueKey('tab-expenses')));
      await tester.pumpAndSettle();
    }

    testWidgets('列的 ⋮：編輯、刪除（沒有分享）；編輯開啟表單', (tester) async {
      await openExpenseTab(tester);
      await openMenu(tester, 'expense-menu-e1');
      expect(menuOrder(tester), ['edit', 'delete']);
      await tapItem(tester, 'edit');
      expect(find.byKey(const ValueKey('expense-amount')), findsOneWidget);
    });

    testWidgets('列的 ⋮ 刪除先確認：取消不刪、確認才刪', (tester) async {
      await openExpenseTab(tester);
      await openMenu(tester, 'expense-menu-e1');
      await tapItem(tester, 'delete');
      await tapConfirm(tester, ok: false);
      expect(repo.expenses, contains('e1'));

      await openMenu(tester, 'expense-menu-e1');
      await tapItem(tester, 'delete');
      await tapConfirm(tester, ok: true);
      expect(repo.expenses, isEmpty);
      expect(find.text('已刪除花費'), findsOneWidget);
    });

    testWidgets('記帳表單：新增時沒有 ⋮；編輯時 ⋮ 只有刪除', (tester) async {
      await openExpenseTab(tester);
      await openMenu(tester, 'fab-add');
      await tester.tap(find.byKey(const ValueKey('add-menu-expense')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('expense-sheet-menu')), findsNothing);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('expense-e1')));
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.delete_outline), findsNothing,
          reason: '沒有獨立的紅色垃圾桶');
      await openMenu(tester, 'expense-sheet-menu');
      expect(menuOrder(tester), ['delete']);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 標記列表與詳情
  // ══════════════════════════════════════════════════════════════════════════

  group('標記', () {
    late _RecordingMarkers notifier;

    Future<void> pumpMarkers(WidgetTester tester, Widget home,
        {Locale locale = const Locale('zh', 'TW')}) async {
      notifier = _RecordingMarkers(
          [testMarker('m1', title: '淺草寺'), testMarker('m2', title: '東京鐵塔')]);
      await tester.pumpWidget(ProviderScope(
        overrides: [markerNotifierProvider.overrideWith(() => notifier)],
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: _delegates,
          supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
          home: home,
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('列表：⋮ 編輯、分享、刪除；沒有左滑刪除、沒有獨立分享圖示', (tester) async {
      await pumpMarkers(tester, const MarkerPage());
      expect(find.byType(Dismissible), findsNothing);
      expect(find.byIcon(Icons.ios_share_outlined), findsNothing);
      await openMenu(tester, 'marker-card-menu-m1');
      expect(menuOrder(tester), ['edit', 'share', 'delete']);
    });

    testWidgets('列表：刪除先確認，取消不刪、確認才刪', (tester) async {
      await pumpMarkers(tester, const MarkerPage());
      await openMenu(tester, 'marker-card-menu-m1');
      await tapItem(tester, 'delete');
      expect(find.text('刪除標記'), findsOneWidget);
      await tapConfirm(tester, ok: false);
      expect(notifier.removed, isEmpty);

      await openMenu(tester, 'marker-card-menu-m1');
      await tapItem(tester, 'delete');
      await tapConfirm(tester, ok: true);
      expect(notifier.removed, ['m1']);
    });

    testWidgets('詳情：AppBar 只有一個 ⋮（編輯、分享、刪除），沒有獨立圖示', (tester) async {
      await pumpMarkers(tester, MarkerDetailPage(marker: testMarker('m1')));
      expectOnlyMenuInAppBar(tester, 'marker-detail-menu');
      await openMenu(tester, 'marker-detail-menu');
      expect(menuOrder(tester), ['edit', 'share', 'delete']);
    });

    testWidgets('詳情：分享等選單文字來自語系（英文介面顯示 Share）', (tester) async {
      await pumpMarkers(tester, MarkerDetailPage(marker: testMarker('m1')),
          locale: const Locale('en'));
      await openMenu(tester, 'marker-detail-menu');
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('action-menu-share')),
              matching: find.text('Share')),
          findsOneWidget);
      expect(find.textContaining('分享'), findsNothing);
    });

    testWidgets('詳情：刪除先確認，取消不刪', (tester) async {
      await pumpMarkers(tester, MarkerDetailPage(marker: testMarker('m1')));
      await openMenu(tester, 'marker-detail-menu');
      await tapItem(tester, 'delete');
      await tapConfirm(tester, ok: false);
      expect(notifier.removed, isEmpty);
    });
  });
}
