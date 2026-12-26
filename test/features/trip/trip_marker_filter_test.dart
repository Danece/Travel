// 「選已有標記」種類篩選測試
//
// - 單一種類、多種類（之間為「或」）、與搜尋及國家組合（之間為「且」）
// - 篩選後被隱藏的已選取標記仍保持選取，「加入 N 個地點」計入全部已選取
// - 清除篩選、無結果、已加入的標記仍顯示「已加入」
// - 篩選只在本機進行：不呼叫 MarkerNotifier.search 或任何標記寫入方法

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/widgets/category_icon.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_category.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/widgets/marker_pick_sheet.dart';

import 'support/fake_trip_repository.dart';

void main() {
  late FakeTripRepository repo;
  final markers = [
    testMarker('m1', title: '淺草寺', category: 'attraction'),
    testMarker('m2', title: '拉麵店', category: 'food'),
    testMarker('m3', title: '燒肉店', country: 'South Korea', category: 'food'),
    testMarker('m4', title: '百貨公司', category: 'shopping'),
    testMarker('m5', title: '已加入的餐廳', category: 'food'),
  ];

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FakeMarkerNotifier.writeCalls.clear();
    repo = FakeTripRepository();
    repo.trips['t'] = testTrip('t');
    repo.stops['s-m5'] = testStop('s-m5', 't', 0, sourceMarkerId: 'm5');
  });

  Future<void> openSheet(WidgetTester tester) async {
    // 加大畫面，讓清單中的標記都能被建立
    tester.view.physicalSize = const Size(900, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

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
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fab-add')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('add-menu-stopFromMarkers')));
    await tester.pumpAndSettle();
  }

  Finder tile(String title) => find.ancestor(
      of: find.text(title), matching: find.byType(CheckboxListTile));

  Finder chip(MarkerCategory c) => find.byKey(ValueKey('pick-category-${c.name}'));

  /// 種類列是水平捲動的 lazy ListView，後面的 chip 需要捲動後才會建立
  final chipScrollable = find.descendant(
      of: find.byKey(const ValueKey('pick-category-chips')),
      matching: find.byType(Scrollable));

  Finder allChip() => find.widgetWithText(FilterChip, '全部');

  /// 把種類列捲回最前面（「全部」在第一個）
  Future<void> scrollChipsToStart(WidgetTester tester) async {
    await tester.drag(chipScrollable, const Offset(2000, 0));
    await tester.pumpAndSettle();
  }

  /// 捲動種類列直到 [f] 可見
  Future<void> revealChip(WidgetTester tester, Finder f) async {
    await scrollChipsToStart(tester);
    await tester.scrollUntilVisible(f, 60, scrollable: chipScrollable);
    await tester.pumpAndSettle();
  }

  Future<void> tapChip(WidgetTester tester, Finder f) async {
    await revealChip(tester, f);
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<bool> allChipSelected(WidgetTester tester) async {
    await scrollChipsToStart(tester);
    return tester.widget<FilterChip>(allChip()).selected;
  }

  /// 目前清單中可見的標記標題
  Set<String> visibleTitles() => {
        for (final m in markers)
          if (tile(m.title).evaluate().isNotEmpty) m.title,
      };

  testWidgets('種類列：「全部」加上所有 MarkerCategory，含圖示與中文名稱', (tester) async {
    await openSheet(tester);

    expect(allChip(), findsOneWidget);
    for (final c in MarkerCategory.values) {
      await revealChip(tester, chip(c));
      // 1.9.0：emoji 改為自繪種類圖示
      expect(find.descendant(of: chip(c), matching: find.text(c.label)),
          findsOneWidget);
      final icon = find.descendant(of: chip(c), matching: find.byType(CategoryIcon));
      expect(icon, findsOneWidget);
      expect(tester.widget<CategoryIcon>(icon).category, c);
    }
    // 預設「全部」選中、沒有「清除篩選」、符合 5 筆
    expect(await allChipSelected(tester), isTrue);
    expect(find.text('清除篩選'), findsNothing);
    expect(find.text('符合 5 筆'), findsOneWidget);
  });

  testWidgets('單一種類：只顯示美食；已加入的仍顯示「已加入」', (tester) async {
    await openSheet(tester);
    await tapChip(tester, chip(MarkerCategory.food));

    expect(visibleTitles(), {'拉麵店', '燒肉店', '已加入的餐廳'});
    expect(find.text('符合 3 筆'), findsOneWidget);
    expect(
        find.descendant(of: tile('已加入的餐廳'), matching: find.text('已加入')),
        findsOneWidget);
    expect(tester.widget<CheckboxListTile>(tile('已加入的餐廳')).onChanged, isNull);
    expect(await allChipSelected(tester), isFalse);
  });

  testWidgets('多種類之間為「或」', (tester) async {
    await openSheet(tester);
    await tapChip(tester, chip(MarkerCategory.food));
    await tapChip(tester, chip(MarkerCategory.shopping));

    expect(visibleTitles(), {'拉麵店', '燒肉店', '已加入的餐廳', '百貨公司'});
    expect(find.text('符合 4 筆'), findsOneWidget);

    // 再點一次取消美食
    await tapChip(tester, chip(MarkerCategory.food));
    expect(visibleTitles(), {'百貨公司'});
  });

  testWidgets('種類與搜尋、國家之間為「且」', (tester) async {
    await openSheet(tester);
    await tapChip(tester, chip(MarkerCategory.food));

    // + 國家：韓國
    await tester.tap(find.text('全部國家'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('韓國').last);
    await tester.pumpAndSettle();
    expect(visibleTitles(), {'燒肉店'});

    // 國家改回全部，+ 搜尋「拉麵」
    await tester.tap(find.textContaining('韓國').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('全部國家').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '拉麵');
    await tester.pump(MarkerPickSheet.debounce + const Duration(milliseconds: 50));
    expect(visibleTitles(), {'拉麵店'});

    // 搜尋符合但種類不符 → 無結果
    await tester.enterText(find.byType(TextField), '淺草');
    await tester.pump(MarkerPickSheet.debounce + const Duration(milliseconds: 50));
    expect(visibleTitles(), isEmpty);
    expect(find.text('沒有符合條件的標記'), findsOneWidget);
    expect(find.text('符合 0 筆'), findsOneWidget);
  });

  testWidgets('被篩掉的已選取標記保持選取，加入數量計入全部已選取', (tester) async {
    await openSheet(tester);
    await tester.tap(tile('淺草寺')); // 景點
    await tester.pump();
    expect(find.text('加入 1 個地點'), findsOneWidget);

    // 只看美食：淺草寺被隱藏，但仍算在已選取
    await tapChip(tester, chip(MarkerCategory.food));
    expect(tile('淺草寺'), findsNothing);
    expect(find.text('加入 1 個地點'), findsOneWidget);

    await tester.tap(tile('拉麵店'));
    await tester.pump();
    expect(find.text('加入 2 個地點'), findsOneWidget);

    // 清除篩選後淺草寺仍是勾選狀態
    await tester.tap(find.text('清除篩選'));
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(tile('淺草寺')).value, isTrue);

    // 再篩回美食後加入：兩個都送出
    await tapChip(tester, chip(MarkerCategory.food));
    await tester.tap(find.text('加入 2 個地點'));
    await tester.pumpAndSettle();
    final (_, _, ids) = repo.addFromMarkersCalls.single;
    expect(ids.toSet(), {'m1', 'm2'});
    expect(find.text('已加入 2 個地點'), findsOneWidget);
  });

  testWidgets('清除篩選：清空搜尋、國家、種類，按鈕隨之消失', (tester) async {
    await openSheet(tester);

    // 只輸入搜尋（尚未過 debounce）也會出現「清除篩選」
    await tester.enterText(find.byType(TextField), '拉');
    await tester.pump();
    expect(find.text('清除篩選'), findsOneWidget);
    await tester.pump(MarkerPickSheet.debounce);

    await tapChip(tester, chip(MarkerCategory.food));
    await tester.tap(find.text('全部國家'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('日本').last);
    await tester.pumpAndSettle();
    expect(visibleTitles(), {'拉麵店'});

    await tester.tap(find.text('清除篩選'));
    await tester.pumpAndSettle();

    expect(visibleTitles(), markers.map((m) => m.title).toSet());
    expect(find.text('符合 5 筆'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(find.text('全部國家'), findsOneWidget);
    expect(await allChipSelected(tester), isTrue);
    expect(find.text('清除篩選'), findsNothing);
  });

  testWidgets('「全部」會清除已選的種類', (tester) async {
    await openSheet(tester);
    await tapChip(tester, chip(MarkerCategory.food));
    expect(find.text('符合 3 筆'), findsOneWidget);
    await tapChip(tester, allChip());
    expect(find.text('符合 5 筆'), findsOneWidget);
  });

  testWidgets('篩選只在本機進行，不呼叫任何標記寫入方法或 search', (tester) async {
    await openSheet(tester);
    await tapChip(tester, chip(MarkerCategory.food));
    await tester.enterText(find.byType(TextField), '店');
    await tester.pump(MarkerPickSheet.debounce + const Duration(milliseconds: 50));
    await tester.tap(find.text('清除篩選'));
    await tester.pumpAndSettle();
    expect(FakeMarkerNotifier.writeCalls, isEmpty);
  });

  group('filterPickableMarkers', () {
    test('種類：空集合不限；多種類為或；與搜尋、國家為且；未知種類視為景點', () {
      final list = [
        ...markers,
        testMarker('x', title: '未知', category: 'unknown-category'),
      ];
      List<String> ids({
        String q = '',
        String? country,
        Set<MarkerCategory> cats = const {},
      }) =>
          filterPickableMarkers(list, query: q, country: country, categories: cats)
              .map((m) => m.id)
              .toList();

      expect(ids(), hasLength(6));
      expect(ids(cats: {MarkerCategory.food}), ['m2', 'm3', 'm5']);
      expect(ids(cats: {MarkerCategory.food, MarkerCategory.shopping}),
          ['m2', 'm3', 'm4', 'm5']);
      expect(ids(cats: {MarkerCategory.food}, country: 'South Korea'), ['m3']);
      expect(ids(cats: {MarkerCategory.food}, q: '拉麵'), ['m2']);
      expect(ids(cats: {MarkerCategory.attraction}), ['m1', 'x'],
          reason: '未知種類經 fromString 正規化為景點');
    });

    test('國家：資料同時含「台灣」「Taiwan」「臺灣」時，選 Taiwan 三種都找得到', () {
      final list = [
        testMarker('zh', country: '台灣'),
        testMarker('en', country: 'Taiwan'),
        testMarker('variant', country: '臺灣'),
        testMarker('jp', country: 'Japan'),
      ];
      expect(
        filterPickableMarkers(list, query: '', country: 'Taiwan')
            .map((m) => m.id),
        ['zh', 'en', 'variant'],
      );
    });
  });

  testWidgets('國家選項：不同寫法只出現一次，以國旗＋中文顯示，選取後兩批都在', (tester) async {
    markers
      ..add(testMarker('tw-zh', title: '九份', country: '台灣', category: 'nature'))
      ..add(testMarker('tw-en', title: '太魯閣', country: 'Taiwan', category: 'nature'));
    addTearDown(() => markers.removeWhere((m) => m.id.startsWith('tw-')));
    await openSheet(tester);

    await tester.tap(find.text('全部國家'));
    await tester.pumpAndSettle();

    // 選項值（DropdownButton 會在按鈕與選單中各建一份選項，所以看「值的集合」）
    final optionValues = tester
        .widgetList<DropdownMenuItem<String?>>(
            find.byType(DropdownMenuItem<String?>))
        .map((i) => i.value)
        .toSet();
    expect(optionValues, {null, 'Japan', 'South Korea', 'Taiwan'},
        reason: '「台灣」「Taiwan」合併成一個選項（英文鍵 Taiwan）');
    expect(find.text('Taiwan'), findsNothing, reason: '中文介面顯示中文名稱');
    await tester.tap(find.text('🇹🇼 台灣').last);
    await tester.pumpAndSettle();
    expect(visibleTitles(), {'九份', '太魯閣'});
  });

  group('filterPickableMarkers（國家正規化）', () {
    test('國家條件以正規化後的英文鍵比對', () {
      final list = [testMarker('a', country: '南韓'), testMarker('b', country: 'South Korea')];
      expect(
        filterPickableMarkers(list, query: '', country: 'South Korea').map((m) => m.id),
        ['a', 'b'],
      );
    });
  });
}
