// 首頁「統計概覽」測試
//
// - HomeStatsData：國家佔比（正規化合併、前幾名 + 其他）、評分直方圖、熱門種類
// - HomeStatsOverview：有資料 / 無資料的顯示、各區塊點擊回呼、窄螢幕不溢出

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/home/domain/entities/travel_summary_entity.dart';
import 'package:travel_mark/features/home/presentation/widgets/home_stats_overview.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_category.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';

var _seq = 0;
MarkerEntity _m(String country, {int rating = 4, String category = 'attraction'}) =>
    MarkerEntity(
      id: 'm${_seq++}',
      title: 't',
      country: country,
      createdAt: DateTime(2024),
      latitude: 0,
      longitude: 0,
      rating: rating,
      category: category,
    );

/// 10 筆：日本 4（含「日本」「Japan」兩種寫法）、台灣 3、韓國 1、泰國 1、法國 1
List<MarkerEntity> _sample() => [
      _m('日本', rating: 5, category: 'food'),
      _m('Japan', rating: 5, category: 'food'),
      _m('日本', rating: 4, category: 'food'),
      _m('Japan', rating: 4, category: 'nature'),
      _m('台灣', rating: 3, category: 'food'),
      _m('Taiwan', rating: 4, category: 'nature'),
      _m('台灣', rating: 2),
      _m('韓國', rating: 1),
      _m('泰國', rating: 5),
      _m('法國', rating: 4, category: 'nature'),
    ]; // 種類：美食 4、景點 3、自然 3

void main() {
  group('HomeStatsData.from', () {
    test('國家正規化後合併，依筆數排序；超過前 4 名的併入「其他」', () {
      final d = HomeStatsData.from(_sample());
      expect(d.topCountries.map((c) => c.count), [4, 3, 1, 1]);
      expect(d.topCountries[0].share, closeTo(0.4, 1e-9));
      expect(d.topCountries[1].share, closeTo(0.3, 1e-9));
      expect(d.otherCount, 1);
      expect(d.otherShare, closeTo(0.1, 1e-9));
      // 各段佔比加總 = 100%
      final sum = d.topCountries.fold(0.0, (a, c) => a + c.share) + d.otherShare;
      expect(sum, closeTo(1, 1e-9));
      expect(d.totalCountries, 5);
    });

    test('評分直方圖與平均', () {
      final d = HomeStatsData.from(_sample());
      expect(d.ratingCounts, [1, 1, 1, 4, 3]); // 1★…5★
      expect(d.ratedCount, 10);
      expect(d.averageRating, closeTo(37 / 10, 1e-9));
    });

    test('熱門種類與佔比；同筆數時取列舉順序較前者', () {
      final d = HomeStatsData.from(_sample());
      expect(d.topCategory, MarkerCategory.food);
      expect(d.topCategoryCount, 4);
      expect(percentOf(d.topCategoryShare), 40);

      final tie = HomeStatsData.from(
          [_m('日本', category: 'nature'), _m('日本', category: 'food')]);
      expect(tie.topCategory, MarkerCategory.food); // food 在 nature 之前
    });

    test('有統計摘要時，總數 / 國家數 / 平均以摘要為準', () {
      final d = HomeStatsData.from(
        _sample(),
        summary: TravelSummaryEntity(
          totalMarkers: 10,
          totalCountries: 5,
          averageRating: 3.66,
          lastUpdated: DateTime(2024),
        ),
      );
      expect(d.totalMarkers, 10);
      expect(d.totalCountries, 5);
      expect(d.averageRating, 3.66);
    });

    test('沒有標記：全部為 0，熱門種類為 null', () {
      final d = HomeStatsData.from(const []);
      expect(d.isEmpty, isTrue);
      expect(d.topCountries, isEmpty);
      expect(d.otherShare, 0);
      expect(d.topCategory, isNull);
      expect(d.topCategoryShare, 0);
      expect(d.averageRating, 0);
    });
  });

  group('HomeStatsOverview', () {
    Future<void> pump(WidgetTester tester, HomeStatsData data,
        {double width = 400, Map<String, int>? taps}) async {
      void hit(String k) => taps?[k] = (taps[k] ?? 0) + 1;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: HomeStatsOverview(
                data: data,
                onFootprintsTap: data.isEmpty ? null : () => hit('footprints'),
                onCountriesTap: data.isEmpty ? null : () => hit('countries'),
                onRatingTap: data.isEmpty ? null : () => hit('rating'),
                onCategoryTap: data.isEmpty ? null : () => hit('category'),
              ),
            ),
          ),
        ),
      ));
    }

    testWidgets('顯示總數、國家數、國家佔比圖例、平均評分與熱門種類', (tester) async {
      await pump(tester, HomeStatsData.from(_sample()));
      expect(find.text('10'), findsOneWidget);
      expect(find.text('遍及 5 個國家'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget, reason: '顯示 3 面國旗 + 其餘 2 國');
      expect(find.textContaining('40%'), findsWidgets);
      expect(find.text('其他 10%'), findsOneWidget);
      expect(find.text('3.7'), findsOneWidget);
      expect(find.text('美食'), findsOneWidget);
      expect(find.text('佔全部 40%'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('各區塊點擊對應的回呼（國旗區不會同時觸發主卡）', (tester) async {
      final taps = <String, int>{};
      await pump(tester, HomeStatsData.from(_sample()), taps: taps);
      await tester.tap(find.byKey(const ValueKey('stats-countries')));
      await tester.tap(find.text('遍及 5 個國家'));
      await tester.tap(find.byKey(const ValueKey('stats-rating')));
      await tester.tap(find.byKey(const ValueKey('stats-category')));
      await tester.pump();
      expect(taps, {'countries': 1, 'footprints': 1, 'rating': 1, 'category': 1});
    });

    testWidgets('沒有資料：顯示提示、數值為 --，不可點擊', (tester) async {
      final taps = <String, int>{};
      await pump(tester, HomeStatsData.from(const []), taps: taps);
      expect(find.text('0'), findsOneWidget);
      expect(find.text('新增第一筆足跡，這裡就會出現你的旅行統計'), findsOneWidget);
      expect(find.text('--'), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('stats-rating')));
      await tester.pump();
      expect(taps, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('窄螢幕（320dp）不溢出', (tester) async {
      await pump(tester, HomeStatsData.from(_sample()), width: 320);
      expect(tester.takeException(), isNull);
    });
  });
}
