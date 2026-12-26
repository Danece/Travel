// 旅程分享圖片：單張卡片（TripShareCardWidget）
//
// - 寬度固定 360
// - 規劃版：封面、Day 標題、停靠點與國家；不畫達成率與到達狀態
// - 回顧版：封面達成率；開啟到達狀態時顯示 已到達 / 略過 / 未到達
// - 花費：只在最後一張且開關開啟時畫；關閉時整區不存在、不含任何金額
// - 續頁：細條標題、「（續）」、頁碼

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/services/trip_share_data.dart';
import 'package:travel_mark/features/trip/domain/services/trip_share_paging.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_share_text.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_share_card.dart';

import 'support/fake_trip_repository.dart';

void main() {
  final l10n = AppLocalizations(const Locale('zh', 'TW'));
  late FakeTripRepository repo;

  setUp(() {
    repo = FakeTripRepository();
    // 12/01 ~ 12/03，日本
    repo.trips['t'] = testTrip('t', name: '東京五日遊');
    repo.stops
      ..['a'] = testStop('a', 't', 0, status: StopStatus.arrived, order: 0)
      ..['b'] = testStop('b', 't', 0, status: StopStatus.skipped, order: 1)
      ..['c'] = testStop('c', 't', 1, order: 0)
      ..['d'] = testStop('d', 't', 2, status: StopStatus.arrived, order: 0)
      ..['e'] = testStop('e', 't', 2, order: 1);
    repo.expenses['e1'] = TripExpenseEntity(
        id: 'e1',
        tripId: 't',
        amount: 1200,
        category: 'food',
        spentAt: DateTime(2026, 12, 1, 12));
  });

  Future<TripShareData> load({bool expenses = false}) async =>
      (await TripShareDataBuilder(repo).build('t', includeExpenses: expenses))!;

  Future<void> pumpCard(
    WidgetTester tester,
    TripShareData data, {
    TripShareCardPage? page,
    TripShareMode mode = TripShareMode.plan,
    bool arrival = true,
    bool expenses = false,
  }) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: Center(
            child: TripShareCardWidget(
              data: data,
              page: page ?? paginateTripShare(data).first,
              l10n: l10n,
              mode: mode,
              showArrival: arrival,
              showExpenses: expenses,
            ),
          ),
        ),
      ),
    ));
  }

  final money = find.textContaining('¥');
  final statusChips = [
    find.text('已到達'),
    find.text('略過'),
    find.text('未到達'),
  ];

  testWidgets('寬度固定 360', (tester) async {
    await pumpCard(tester, await load());
    expect(tester.getSize(find.byType(TripShareCardWidget)).width, 360);
  });

  testWidgets('規劃版：封面、Day 標題、停靠點與國家，沒有達成率與狀態', (tester) async {
    await pumpCard(tester, await load());
    expect(find.text('東京五日遊'), findsOneWidget);
    expect(find.text('2026/12/01 – 2026/12/03・共 3 天'), findsOneWidget);
    expect(find.text('Day 1・12/1'), findsOneWidget);
    expect(find.text('Day 3・12/3'), findsOneWidget);
    expect(find.text('地點 a'), findsOneWidget);
    expect(find.text('日本'), findsNWidgets(5));
    expect(find.text('旅途'), findsOneWidget, reason: '底部品牌改為「旅途」');
    expect(find.byKey(const ValueKey('share-card-completion')), findsNothing);
    for (final chip in statusChips) {
      expect(chip, findsNothing, reason: '規劃版不畫到達狀態');
    }
    expect(find.text('1 / 1'), findsNothing, reason: '只有一張時不顯示頁碼');
  });

  testWidgets('回顧版 + 到達狀態：達成率與 已到達 / 略過 / 未到達', (tester) async {
    await pumpCard(tester, await load(), mode: TripShareMode.recap);
    // 5 個地點：已到達 2、略過 1 → 2 / 4
    expect(find.text('2/4 達成・50%'), findsOneWidget);
    expect(find.text('已到達'), findsNWidgets(2));
    expect(find.text('略過'), findsOneWidget);
    expect(find.text('未到達'), findsNWidgets(2));
  });

  testWidgets('回顧版關閉到達狀態：有達成率，沒有狀態標籤', (tester) async {
    await pumpCard(tester, await load(),
        mode: TripShareMode.recap, arrival: false);
    expect(find.text('2/4 達成・50%'), findsOneWidget);
    for (final chip in statusChips) {
      expect(chip, findsNothing);
    }
  });

  testWidgets('花費關閉：整區不存在，卡片不含任何金額', (tester) async {
    // 資料有花費但開關關閉
    await pumpCard(tester, await load(expenses: true), expenses: false);
    expect(find.byKey(const ValueKey('share-card-expenses')), findsNothing);
    expect(money, findsNothing);

    // 資料沒有花費（builder 未讀取）時，即使開關開啟也不畫
    await pumpCard(tester, await load(), expenses: true);
    expect(find.byKey(const ValueKey('share-card-expenses')), findsNothing);
    expect(money, findsNothing);
    expect(find.textContaining('80,000'), findsNothing, reason: '旅程預算不帶入');
    expect(find.textContaining('1,500'), findsNothing, reason: '地點預算不帶入');
  });

  testWidgets('花費開啟：最後一張畫總額與分類', (tester) async {
    await pumpCard(tester, await load(expenses: true), expenses: true);
    expect(find.byKey(const ValueKey('share-card-expenses')), findsOneWidget);
    expect(find.text('總花費 ¥1,200'), findsOneWidget);
    expect(find.text('餐飲'), findsOneWidget);
    expect(find.text('¥1,200（100%）'), findsOneWidget);
  });

  testWidgets('多張：花費只在最後一張；續頁有細條標題、（續）與頁碼', (tester) async {
    for (var i = 0; i < 10; i++) {
      repo.stops['x$i'] = testStop('x$i', 't', 0, order: 10 + i);
    }
    final data = await load(expenses: true);
    final pages = paginateTripShare(data);
    expect(pages, hasLength(2));

    await pumpCard(tester, data, page: pages.first, expenses: true);
    expect(find.byKey(const ValueKey('share-card-expenses')), findsNothing);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('2026/12/01 – 2026/12/03・共 3 天'), findsOneWidget);

    await pumpCard(tester, data, page: pages.last, expenses: true);
    expect(find.byKey(const ValueKey('share-card-expenses')), findsOneWidget);
    expect(find.text('東京五日遊'), findsOneWidget, reason: '細條標題');
    expect(find.text('2026/12/01 – 2026/12/03・共 3 天'), findsNothing,
        reason: '封面只在第一張');
    expect(find.text('Day 1・12/1（續）'), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
  });
}
