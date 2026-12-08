// 旅程分享圖片：分頁規則
//
// - 每張最多 8 個停靠點；一天跨張時下一張標「（續）」
// - 沒有安排的天占 1 個名額
// - 第一張 isFirst（封面）、最後一張 isLast（花費區）
// - 沒有任何天時仍有一張

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/services/trip_share_data.dart';
import 'package:travel_mark/features/trip/domain/services/trip_share_paging.dart';
import 'package:travel_mark/features/trip/domain/services/trip_summary.dart';

/// 依每天的停靠點數建立分享資料（停靠點名稱為「d{天}-{順序}」）
TripShareData _data(List<int> stopsPerDay) => TripShareData(
      tripName: '測試',
      startDate: DateTime(2026, 12, 1),
      endDate: DateTime(2026, 12, 1 + stopsPerDay.length - 1),
      dayCount: stopsPerDay.length,
      tripStatus: TripStatus.planning,
      days: [
        for (final (d, n) in stopsPerDay.indexed)
          TripShareDay(
            dayIndex: d,
            date: DateTime(2026, 12, 1 + d),
            stops: [
              for (var i = 1; i <= n; i++)
                TripShareStop(
                    order: i,
                    name: 'd${d + 1}-$i',
                    countryLabel: null,
                    status: StopStatus.pending),
            ],
          ),
      ],
      completion: computeCompletion(const [], excludeSkipped: true),
      expenses: null,
    );

/// 每張卡片的摘要：[(第幾天, 停靠點數, 是否續), ...]
List<List<(int, int, bool)>> _shape(List<TripShareCardPage> pages) => [
      for (final p in pages)
        [
          for (final d in p.days)
            (d.day.dayIndex + 1, d.stops.length, d.continued)
        ]
    ];

void main() {
  test('沒有任何天：仍產生一張只有封面的卡片', () {
    final pages = paginateTripShare(_data(const []));
    expect(pages, hasLength(1));
    expect(pages.single.days, isEmpty);
    expect(pages.single.isFirst && pages.single.isLast, isTrue);
  });

  test('沒有停靠點的 3 天：一張，每天各占 1 個名額', () {
    final pages = paginateTripShare(_data([0, 0, 0]));
    expect(_shape(pages), [
      [(1, 0, false), (2, 0, false), (3, 0, false)]
    ]);
  });

  test('剛好 8 個：一張', () {
    expect(_shape(paginateTripShare(_data([8]))), [
      [(1, 8, false)]
    ]);
  });

  test('9 個同一天：跨到第二張並標續，順序接續', () {
    final pages = paginateTripShare(_data([9]));
    expect(_shape(pages), [
      [(1, 8, false)],
      [(1, 1, true)],
    ]);
    expect(pages[1].days.single.stops.single.order, 9);
  });

  test('20 個同一天：8 / 8 / 4，第二、三張都標續', () {
    expect(_shape(paginateTripShare(_data([20]))), [
      [(1, 8, false)],
      [(1, 8, true)],
      [(1, 4, true)],
    ]);
  });

  test('多天跨張：第三天被切開，下一張重複標題並標續', () {
    expect(_shape(paginateTripShare(_data([3, 3, 3]))), [
      [(1, 3, false), (2, 3, false), (3, 2, false)],
      [(3, 1, true)],
    ]);
  });

  test('一天剛好在邊界開始：下一張不標續', () {
    expect(_shape(paginateTripShare(_data([8, 3]))), [
      [(1, 8, false)],
      [(2, 3, false)],
    ]);
  });

  test('沒有安排的天占 1 個名額', () {
    expect(_shape(paginateTripShare(_data([7, 0, 1]))), [
      [(1, 7, false), (2, 0, false)],
      [(3, 1, false)],
    ]);
  });

  test('第一張含封面、最後一張含花費；index / total 正確', () {
    final pages = paginateTripShare(_data([5, 5, 5]));
    expect(pages, hasLength(2));
    expect([for (final p in pages) (p.index, p.total, p.isFirst, p.isLast)],
        [(0, 2, true, false), (1, 2, false, true)]);
  });

  test('各種數量：每張不超過 8、所有停靠點依序出現且只出現一次', () {
    for (final counts in [
      [1],
      [8, 8],
      [9, 0, 17],
      [2, 2, 2, 2, 2],
      [0, 30, 0, 1],
      [50],
    ]) {
      final data = _data(counts);
      final pages = paginateTripShare(data);
      for (final p in pages) {
        expect(p.stopCount, lessThanOrEqualTo(kTripShareStopsPerCard),
            reason: '$counts');
      }
      final flattened = [
        for (final p in pages)
          for (final d in p.days)
            for (final s in d.stops) s.name
      ];
      final expected = [
        for (final d in data.days)
          for (final s in d.stops) s.name
      ];
      expect(flattened, expected, reason: '$counts');
    }
  });

  test('長行程：50 個停靠點 → 7 張，超過提示門檻 6 張', () {
    final pages = paginateTripShare(_data([50]));
    expect(pages, hasLength(7));
    expect(pages.length > kTripShareLongTripCards, isTrue);
  });
}
