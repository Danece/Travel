// 旅程規劃畫面第二批測試：從標記挑選、從地圖新增、地點編輯、拖曳排序
//
// 資料層以記憶體版 FakeTripRepository 取代；標記以 FakeMarkerNotifier 提供，
// 它的任何寫入方法被呼叫都會失敗，用來確認旅程畫面只讀取標記。
// 地圖選點以注入的假函式取代（測試環境無法顯示 Google Map）。

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/models/map_picker_result.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/domain/entities/add_stops_result.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/pages/stop_edit_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/widgets/marker_pick_sheet.dart';

import 'support/fake_trip_repository.dart';

void main() {
  late FakeTripRepository repo;
  late List<MarkerEntity> markers;
  late List<MapPickerResult?> pickResults; // 依序回傳給每次選點
  late int pickCalls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeMarkerNotifier.writeCalls.clear();
    repo = FakeTripRepository();
    markers = [
      testMarker('m1', title: '淺草寺'),
      testMarker('m2', title: '東京鐵塔'),
      testMarker('m3', title: '景福宮', country: 'South Korea'),
      testMarker('m4', title: '已加入的標記'),
    ];
    pickResults = [];
    pickCalls = 0;
    // 3 天的旅程；m4 已加入第 1 天
    repo.trips['t'] = testTrip('t', name: '東京');
    repo.stops['s-m4'] =
        testStop('s-m4', 't', 0, sourceMarkerId: 'm4', order: 0);
  });

  Future<MapPickerResult?> fakePick(BuildContext _) async {
    pickCalls++;
    return pickResults.isEmpty ? null : pickResults.removeAt(0);
  }

  Future<void> pumpDetail(WidgetTester tester) async {
    final router = GoRouter(
      initialLocation: '/trips/t',
      routes: [
        GoRoute(
          path: '/trips/:id',
          builder: (_, s) => TripDetailPage(
              tripId: s.pathParameters['id']!, pickLocation: fakePick),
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
  }

  Future<void> openDay(WidgetTester tester, int dayNumber) async {
    await tester.tap(find.text('Day $dayNumber'));
    await tester.pumpAndSettle();
  }

  /// 底部彈窗中，標題為 [title] 的標記列
  Finder pickTile(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(CheckboxListTile));

  // ══════════════════════════════════════════════════════════════════════════
  // 1. 從已有標記挑選
  // ══════════════════════════════════════════════════════════════════════════

  group('選已有標記', () {
    testWidgets('列出標記；已加入的顯示「已加入」且不可選', (tester) async {
      await pumpDetail(tester);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMarkers')));
      await tester.pumpAndSettle();

      expect(find.text('從已有標記挑選'), findsOneWidget);
      for (final m in markers) {
        expect(pickTile(m.title), findsOneWidget);
      }
      final added = tester.widget<CheckboxListTile>(pickTile('已加入的標記'));
      expect(added.onChanged, isNull, reason: '已加入的標記不可選');
      expect(added.value, isTrue);
      expect(
          find.descendant(of: pickTile('已加入的標記'), matching: find.text('已加入')),
          findsOneWidget);

      // 未選任何標記時按鈕停用
      final confirm = tester.widget<FilledButton>(find.ancestor(
          of: find.text('加入 0 個地點'), matching: find.byType(FilledButton)));
      expect(confirm.onPressed, isNull);
    });

    testWidgets('標題搜尋有 300ms debounce；國家篩選', (tester) async {
      await pumpDetail(tester);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMarkers')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), '東京');
      await tester.pump(const Duration(milliseconds: 200));
      expect(pickTile('淺草寺'), findsOneWidget, reason: '300ms 內尚未篩選');
      await tester.pump(const Duration(milliseconds: 150));
      expect(pickTile('淺草寺'), findsNothing);
      expect(pickTile('東京鐵塔'), findsOneWidget);

      await tester.enterText(find.byType(TextField), '');
      await tester.pump(const Duration(milliseconds: 350));
      expect(pickTile('淺草寺'), findsOneWidget);

      // 國家篩選：只看韓國
      await tester.tap(find.text('全部國家'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('韓國').last);
      await tester.pumpAndSettle();
      expect(pickTile('景福宮'), findsOneWidget);
      expect(pickTile('淺草寺'), findsNothing);
      expect(pickTile('東京鐵塔'), findsNothing);
    });

    testWidgets('多選後加入「目前選中的 Day」，顯示結果，且只讀取標記', (tester) async {
      await pumpDetail(tester);
      await openDay(tester, 2);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMarkers')));
      await tester.pumpAndSettle();
      expect(find.text('加入到 Day 2'), findsOneWidget);

      await tester.tap(pickTile('淺草寺'));
      await tester.tap(pickTile('景福宮'));
      await tester.pump();
      await tester.tap(find.text('加入 2 個地點'));
      await tester.pumpAndSettle();

      final (tripId, day, ids) = repo.addFromMarkersCalls.single;
      expect((tripId, day), ('t', 1), reason: '加入目前選中的 Day 2');
      expect(ids, ['m1', 'm3']);
      expect(find.text('已加入 2 個地點'), findsOneWidget);
      // Day 2 列出新地點，並標示「來自標記」
      expect(find.text('淺草寺'), findsOneWidget);
      expect(find.text('景福宮'), findsOneWidget);
      expect(find.text('來自標記'), findsNWidgets(2));
      expect(FakeMarkerNotifier.writeCalls, isEmpty, reason: '不得呼叫標記寫入方法');
    });

    testWidgets('部分已存在被略過 → 「已加入 N 個地點（略過 M 個已存在）」', (tester) async {
      await pumpDetail(tester);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMarkers')));
      await tester.pumpAndSettle();
      await tester.tap(pickTile('淺草寺'));
      await tester.tap(pickTile('東京鐵塔'));
      await tester.pump();

      // 彈窗開著時，m1 被別處加入（畫面尚未重新整理）
      repo.stops['race'] = testStop('race', 't', 2, sourceMarkerId: 'm1');
      await tester.tap(find.text('加入 2 個地點'));
      await tester.pumpAndSettle();

      expect(find.text('已加入 1 個地點（略過 1 個已存在）'), findsOneWidget);
    });

    test('全部略過的訊息', () {
      final l10n = AppLocalizations(const Locale('zh', 'TW'));
      expect(
        markerPickResultMessage(
            const AddStopsResult(added: [], skipped: 3), l10n),
        '所選標記都已在此旅程中',
      );
      expect(
        markerPickResultMessage(
            AddStopsResult(added: [testStop('x', 't', 0)], skipped: 2), l10n),
        '已加入 1 個地點（略過 2 個已存在）',
      );
    });

    test('filterPickableMarkers：標題不分大小寫、國家篩選', () {
      final list = [
        testMarker('a', title: 'Tokyo Tower'),
        testMarker('b', title: 'Kyoto', country: 'Japan'),
        testMarker('c', title: 'Seoul Tower', country: 'South Korea'),
      ];
      expect(
          filterPickableMarkers(list, query: 'tower', country: null)
              .map((m) => m.id),
          ['a', 'c']);
      expect(
          filterPickableMarkers(list, query: ' tower ', country: 'South Korea')
              .map((m) => m.id),
          ['c']);
      expect(filterPickableMarkers(list, query: '', country: null), hasLength(3));
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 2. 從地圖新增
  // ══════════════════════════════════════════════════════════════════════════

  group('從地圖新增', () {
    testWidgets('選點後開啟新增頁：座標已填、名稱空白、國家僅供參考；存到目前 Day', (tester) async {
      pickResults = [
        const MapPickerResult(
            latLng: LatLng(35.71, 139.79), detectedCountry: '日本'),
      ];
      await pumpDetail(tester);
      await openDay(tester, 3);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMap')));
      await tester.pumpAndSettle();

      expect(find.text('新增地點'), findsOneWidget);
      expect(find.textContaining('35.710000, 139.790000'), findsOneWidget);
      expect(find.text('偵測到的國家：日本（僅供參考，不會寫入）'), findsOneWidget);
      final name = find.widgetWithText(TextFormField, '地點名稱');
      expect(tester.widget<TextFormField>(name).controller!.text, isEmpty);

      // 驗證：名稱必填、預算不可為負
      await tester.enterText(find.widgetWithText(TextFormField, '預算（選填）'), '-5');
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();
      expect(find.text('請輸入地點名稱'), findsOneWidget);
      expect(find.text('預算不可為負數'), findsOneWidget);

      await tester.enterText(name, '淺草寺');
      await tester.enterText(find.widgetWithText(TextFormField, '預算（選填）'), '2000');
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();

      final added = repo.stops.values.singleWhere((s) => s.name == '淺草寺');
      expect(added.dayIndex, 2, reason: '加入目前選中的 Day 3');
      expect((added.latitude, added.longitude), (35.71, 139.79));
      expect(added.budget, 2000);
      expect(added.category, 'attraction');
      expect(added.sourceMarkerId, isNull);
      // 回到詳情頁，Day 3 顯示新地點
      expect(find.text('淺草寺'), findsOneWidget);
    });

    testWidgets('在地圖上搜尋並選了地點 → 名稱預填該地點，可直接儲存', (tester) async {
      pickResults = [
        const MapPickerResult(
            latLng: LatLng(35.7148, 139.7967),
            detectedCountry: '日本',
            placeName: '淺草寺'),
      ];
      await pumpDetail(tester);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMap')));
      await tester.pumpAndSettle();

      final name = find.widgetWithText(TextFormField, '地點名稱');
      expect(tester.widget<TextFormField>(name).controller!.text, '淺草寺');
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();
      final added = repo.stops.values.singleWhere((s) => s.name == '淺草寺');
      expect((added.latitude, added.longitude), (35.7148, 139.7967));
    });

    testWidgets('取消選點 → 不開啟新增頁', (tester) async {
      await pumpDetail(tester);
      await tester.tap(find.byKey(const ValueKey('fab-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMap')));
      await tester.pumpAndSettle();
      expect(pickCalls, 1);
      expect(find.byType(StopEditPage), findsNothing);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 3. 地點編輯
  // ══════════════════════════════════════════════════════════════════════════

  group('地點編輯', () {
    setUp(() {
      repo.stops.clear();
      repo.stops['a'] = testStop('a', 't', 0, order: 0, time: '09:00');
      repo.stops['b'] = testStop('b', 't', 0, order: 1);
      repo.stops['c'] = testStop('c', 't', 1, order: 0);
    });

    Future<void> openStop(WidgetTester tester, String name) async {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(find.text('編輯地點'), findsOneWidget);
    }

    testWidgets('點地點進入編輯；改所在 Day → 排在新那一天最後', (tester) async {
      await pumpDetail(tester);
      await openStop(tester, '地點 a');

      expect(find.widgetWithText(TextFormField, '地點 a'), findsOneWidget);
      expect(find.text('09:00'), findsOneWidget);

      await tester.tap(find.textContaining('Day 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Day 2').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();

      expect(repo.stops['a']!.dayIndex, 1);
      expect(repo.stops['a']!.sortOrder, 1, reason: '排在 Day 2 既有的 c 之後');
      expect(repo.stops['a']!.plannedTime, '09:00', reason: '未修改的欄位保留');
    });

    testWidgets('座標可點擊重新選點', (tester) async {
      pickResults = [const MapPickerResult(latLng: LatLng(34.5, 135.5))];
      await pumpDetail(tester);
      await openStop(tester, '地點 b');

      await tester.tap(find.byKey(const ValueKey('stop-location')));
      await tester.pumpAndSettle();
      expect(find.textContaining('34.500000, 135.500000'), findsOneWidget);

      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();
      expect((repo.stops['b']!.latitude, repo.stops['b']!.longitude),
          (34.5, 135.5));
    });

    testWidgets('刪除地點：確認文案正確，取消不刪、確認才刪', (tester) async {
      await pumpDetail(tester);
      await openStop(tester, '地點 b');

      await tester.tap(find.byKey(const ValueKey('stop-edit-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('action-menu-delete')));
      await tester.pumpAndSettle();
      expect(
          find.text('確定要刪除「地點 b」嗎？\n'
              '關聯此地點的花費會保留，但不再關聯任何地點；不會刪除任何標記。\n'
              '此操作無法復原。'),
          findsOneWidget);
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(repo.stops.containsKey('b'), isTrue);

      await tester.tap(find.byKey(const ValueKey('stop-edit-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('action-menu-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('delete-confirm-ok')));
      await tester.pumpAndSettle();

      expect(repo.stops.containsKey('b'), isFalse);
      expect(find.text('地點 b'), findsNothing, reason: '回到詳情頁且已移除');
      expect(FakeMarkerNotifier.writeCalls, isEmpty);
    });

    testWidgets('儲存時地點已不存在（StateError）→ 提示並返回', (tester) async {
      await pumpDetail(tester);
      await openStop(tester, '地點 a');

      repo.stops.remove('a'); // 在別處被刪除
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();

      expect(find.text('這個地點已不存在'), findsOneWidget);
      expect(find.byType(StopEditPage), findsNothing);
    });

    testWidgets('編輯頁狀態只顯示、不提供變更（在列表的「⋮」變更）', (tester) async {
      repo.stops['a'] = repo.stops['a']!.copyWith(status: StopStatus.arrived);
      await pumpDetail(tester);
      expect(find.text('已到達'), findsOneWidget, reason: '列表顯示狀態');

      await openStop(tester, '地點 a');
      // 狀態列在表單最下方，先捲動到可見
      await tester.scrollUntilVisible(find.text('要變更狀態，請在地點列表點該地點的「⋮」→「變更狀態」'), 200,
          scrollable: find.byType(Scrollable).last);
      expect(find.text('已到達'), findsOneWidget);
      expect(find.text('要變更狀態，請在地點列表點該地點的「⋮」→「變更狀態」'), findsOneWidget);
      expect(find.byType(SegmentedButton<StopStatus>), findsNothing);
      expect(find.byType(DropdownButtonFormField<StopStatus>), findsNothing);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 4. 拖曳排序、地點列顯示
  // ══════════════════════════════════════════════════════════════════════════

  group('詳情頁地點列表', () {
    testWidgets('長按拖曳排序後呼叫 reorderStops，畫面順序更新', (tester) async {
      repo.stops.clear();
      for (final (i, id) in ['a', 'b', 'c'].indexed) {
        repo.stops[id] = testStop(id, 't', 0, order: i);
      }
      await pumpDetail(tester);

      // 長按「地點 a」後往下拖到最後
      final gesture = await tester.startGesture(
          tester.getCenter(find.text('地點 a')));
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
      await gesture.moveBy(const Offset(0, 300));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();

      final (tripId, day, ids) = repo.reorderCalls.single;
      expect((tripId, day), ('t', 0));
      expect(ids, ['b', 'c', 'a']);
      final ys = [
        for (final n in ['地點 b', '地點 c', '地點 a'])
          tester.getTopLeft(find.text(n)).dy,
      ];
      expect(ys[0] < ys[1] && ys[1] < ys[2], isTrue, reason: '畫面順序 b, c, a');
    });

    testWidgets('來自標記的地點顯示「來自標記」，其他不顯示', (tester) async {
      repo.stops['manual'] = testStop('manual', 't', 0, order: 1);
      await pumpDetail(tester);

      expect(
          find.descendant(
              of: find.ancestor(
                  of: find.text('地點 s-m4'), matching: find.byType(ListTile)),
              matching: find.text('來自標記')),
          findsOneWidget);
      expect(
          find.descendant(
              of: find.ancestor(
                  of: find.text('地點 manual'), matching: find.byType(ListTile)),
              matching: find.text('來自標記')),
          findsNothing);
    });
  });
}
