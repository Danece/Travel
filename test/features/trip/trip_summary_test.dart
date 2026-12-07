// 旅後總結與狀態提示（純函式）
//   a. 達成率：全達成、全未達成、略過計入與不計入、零地點
//   b. 花費統計：預算內、超支、零花費、無預算、分類占比加總為 100%
//   c. 計畫外到訪：日期邊界（起日與結束日當天）、已綁定的不計入
//   d. 提示規則：各狀態與日期組合、「不再提醒」生效、已完成不再提示
//   以及每日到達明細、未達成清單

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/expense_category.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/domain/services/trip_summary.dart';

TripEntity _trip(String id,
        {TripStatus status = TripStatus.planning,
        DateTime? start,
        DateTime? end,
        double? budget,
        String currency = 'TWD'}) =>
    TripEntity(
      id: id,
      name: '旅程 $id',
      startDate: start ?? DateTime(2026, 12, 1),
      endDate: end ?? DateTime(2026, 12, 3),
      status: status,
      budget: budget,
      currency: currency,
      createdAt: DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );

TripStopEntity _stop(String id, StopStatus status, {int day = 0, int order = 0}) =>
    TripStopEntity(
        id: id,
        tripId: 't',
        dayIndex: day,
        name: id,
        latitude: 0,
        longitude: 0,
        status: status,
        sortOrder: order);

TripExpenseEntity _e(String id, double amount, DateTime at, [String? cat]) =>
    TripExpenseEntity(
        id: id, tripId: 't', amount: amount, spentAt: at, category: cat);

MarkerEntity _m(String id, DateTime at) => MarkerEntity(
    id: id,
    title: id,
    country: 'Japan',
    createdAt: at,
    latitude: 0,
    longitude: 0,
    rating: 3);

void main() {
  // ── a. 達成率 ───────────────────────────────────────────────────────────

  group('a. 達成率', () {
    test('全達成 → 100%', () {
      final s = computeCompletion(
          [_stop('a', StopStatus.arrived), _stop('b', StopStatus.arrived)]);
      expect(s.rate, 1);
      expect(s.percent, 100);
    });

    test('全未達成 → 0%（不是 null）', () {
      final s = computeCompletion(
          [_stop('a', StopStatus.pending), _stop('b', StopStatus.pending)]);
      expect(s.rate, 0);
      expect(s.percent, 0);
    });

    final mixed = [
      _stop('a', StopStatus.arrived),
      _stop('b', StopStatus.arrived),
      _stop('c', StopStatus.skipped),
      _stop('d', StopStatus.pending),
    ];

    test('略過計入（預設）：2 / 4 = 50%', () {
      final s = computeCompletion(mixed);
      expect(s.denominator, 4);
      expect(s.percent, 50);
      expect((s.arrived, s.pending, s.skipped), (2, 1, 1));
    });

    test('略過不計入：2 / 3 ≈ 67%', () {
      final s = computeCompletion(mixed, excludeSkipped: true);
      expect(s.denominator, 3);
      expect(s.percent, 67);
    });

    test('零地點 → rate 為 null、不會除以零', () {
      for (final exclude in [false, true]) {
        final s = computeCompletion(const [], excludeSkipped: exclude);
        expect(s.hasStops, isFalse);
        expect(s.rate, isNull);
        expect(s.percent, isNull);
      }
    });

    test('全部略過且不計入 → rate 為 null；計入時為 0%', () {
      final all = [_stop('a', StopStatus.skipped), _stop('b', StopStatus.skipped)];
      expect(computeCompletion(all, excludeSkipped: true).rate, isNull);
      expect(computeCompletion(all).percent, 0);
    });

    test('未達成清單：待前往與略過，依 Day、順序排列', () {
      final list = unachievedStops([
        _stop('d1-late', StopStatus.pending, day: 1, order: 2),
        _stop('ok', StopStatus.arrived),
        _stop('d0', StopStatus.skipped, day: 0, order: 5),
        _stop('d1-early', StopStatus.pending, day: 1, order: 0),
      ]);
      expect([for (final s in list) s.id], ['d0', 'd1-early', 'd1-late']);
    });
  });

  // ── b. 花費統計 ─────────────────────────────────────────────────────────

  group('b. 花費統計', () {
    final day1 = DateTime(2026, 12, 1, 12);
    final day3 = DateTime(2026, 12, 3, 9);

    test('預算內：差額為正、平均每日以旅程天數（3 天）計算', () {
      final s = computeExpenseStats(
          [_e('a', 1000, day1, 'food'), _e('b', 500, day3, 'transport')],
          _trip('t', budget: 2000));
      expect(s.total, 1500);
      expect(s.budgetDiff, 500);
      expect(s.isOver, isFalse);
      expect(s.tripDays, 3);
      expect(s.averagePerDay, 500, reason: '1500 ÷ 3 天，不是 ÷ 有花費的 2 天');
    });

    test('超支：差額為負', () {
      final s = computeExpenseStats(
          [_e('a', 0.1, day1), _e('b', 0.2, day1)], _trip('t', budget: 0.25));
      expect(s.total, 0.3);
      expect(s.budgetDiff, -0.05);
      expect(s.isOver, isTrue);
    });

    test('零花費：總額 0、沒有分類、每日都是 0、平均 0（不是 NaN）', () {
      final s = computeExpenseStats(const [], _trip('t', budget: 1000));
      expect(s.hasExpenses, isFalse);
      expect(s.total, 0);
      expect(s.categories, isEmpty);
      expect([for (final d in s.daily) d.amount], [0, 0, 0]);
      expect(s.averagePerDay, 0);
      expect(s.budgetDiff, 1000);
    });

    test('無預算：差額為 null、不算超支', () {
      final s = computeExpenseStats([_e('a', 100, day1)], _trip('t'));
      expect(s.budgetDiff, isNull);
      expect(s.isOver, isFalse);
    });

    test('分類占比加總恰為 100%（三等分也一樣）', () {
      final s = computeExpenseStats([
        _e('a', 100, day1, 'food'),
        _e('b', 100, day1, 'transport'),
        _e('c', 100, day1, 'ticket'),
      ], _trip('t'));
      expect(s.categories.map((c) => c.percent).reduce((a, b) => a + b), 100);
      expect([for (final c in s.categories) c.percent]..sort(), [33, 33, 34]);
    });

    test('分類占比：依金額排序、未知分類併入其他、比例與百分比', () {
      final s = computeExpenseStats([
        _e('a', 700, day1, 'food'),
        _e('b', 200, day1, 'mystery'),
        _e('c', 100, day1),
        _e('d', 0.5, day1, 'ticket'),
      ], _trip('t'));
      expect([for (final c in s.categories) c.category],
          [ExpenseCategory.food, ExpenseCategory.other, ExpenseCategory.ticket]);
      expect(s.categories[1].amount, 300);
      expect(s.categories.map((c) => c.percent).reduce((a, b) => a + b), 100);
      expect(s.categories.first.ratio, closeTo(0.7, 0.001));
    });

    test('每日花費：旅程每一天都列出，旅程外的花費日期也補上', () {
      final s = computeExpenseStats([
        _e('a', 100, day1),
        _e('b', 50, DateTime(2026, 12, 5, 8)), // 旅程結束後
      ], _trip('t'));
      expect([for (final d in s.daily) (d.date.day, d.amount)],
          [(1, 100.0), (2, 0.0), (3, 0.0), (5, 50.0)]);
    });

    test('旅程日期未設定 → 天數 0、平均每日為 null', () {
      final s = computeExpenseStats([_e('a', 100, day1)],
          _trip('t', start: DateTime(1970), end: DateTime(1970)));
      expect(s.tripDays, 0);
      expect(s.averagePerDay, isNull);
    });

    test('distributePercents：全 0 → 全 0；單一 → 100', () {
      expect(distributePercents([0, 0]), [0, 0]);
      expect(distributePercents([5]), [100]);
      expect(distributePercents([1, 1, 1, 1, 1, 1, 1]).reduce((a, b) => a + b), 100);
    });
  });

  // ── c. 計畫外到訪 ───────────────────────────────────────────────────────

  group('c. 計畫外到訪', () {
    final trip = _trip('t'); // 12/01 ~ 12/03

    test('起日 00:00 與結束日 23:59 都算；前後一天不算（不含寬限）', () {
      final r = unplannedVisits([
        _m('start', DateTime(2026, 12, 1)),
        _m('end', DateTime(2026, 12, 3, 23, 59, 59)),
        _m('before', DateTime(2026, 11, 30, 23, 59)),
        _m('after', DateTime(2026, 12, 4)),
      ], trip, const {});
      expect([for (final m in r) m.id], ['start', 'end']);
    });

    test('已綁定任何地點的標記不計入；結果依時間排序', () {
      final r = unplannedVisits([
        _m('late', DateTime(2026, 12, 2, 18)),
        _m('bound', DateTime(2026, 12, 2, 9)),
        _m('early', DateTime(2026, 12, 1, 9)),
      ], trip, {'bound'});
      expect([for (final m in r) m.id], ['early', 'late']);
    });
  });

  test('每日到達明細：每天列出，超出天數的地點也補上', () {
    final r = dailyArrivals([
      _stop('a', StopStatus.arrived, day: 0),
      _stop('b', StopStatus.pending, day: 0),
      _stop('c', StopStatus.arrived, day: 4),
    ], 3);
    expect([for (final d in r) (d.dayIndex, d.arrived, d.planned)],
        [(0, 1, 2), (1, 0, 0), (2, 0, 0), (3, 0, 0), (4, 1, 1)]);
  });

  // ── d. 提示規則 ─────────────────────────────────────────────────────────

  group('d. pickTripStatusPrompt', () {
    TripPromptKind? kind(TripEntity t, DateTime today,
            [Set<String> dismissed = const {}]) =>
        pickTripStatusPrompt([t], today, dismissed)?.kind;

    test('規劃中：起日當天到結束日當天提示開始；之前、之後不提示', () {
      final t = _trip('t');
      expect(kind(t, DateTime(2026, 11, 30, 23, 59)), isNull);
      expect(kind(t, DateTime(2026, 12, 1, 0, 0)), TripPromptKind.start);
      expect(kind(t, DateTime(2026, 12, 3, 23, 59)), TripPromptKind.start);
      expect(kind(t, DateTime(2026, 12, 4)), isNull,
          reason: '已過期的規劃中旅程不提示開始');
    });

    test('進行中：結束日隔天起提示結束；結束日當天與之前不提示', () {
      final t = _trip('t', status: TripStatus.ongoing);
      expect(kind(t, DateTime(2026, 12, 2)), isNull);
      expect(kind(t, DateTime(2026, 12, 3, 23, 59)), isNull);
      expect(kind(t, DateTime(2026, 12, 4, 0, 1)), TripPromptKind.finish);
      expect(kind(t, DateTime(2027, 3, 1)), TripPromptKind.finish);
    });

    test('已完成：任何日期都不提示', () {
      final t = _trip('t', status: TripStatus.done);
      for (final d in [DateTime(2026, 12, 2), DateTime(2026, 12, 10)]) {
        expect(kind(t, d), isNull);
      }
    });

    test('「不再提醒」的旅程不提示，其他旅程照常', () {
      final today = DateTime(2026, 12, 2);
      expect(kind(_trip('t'), today, {'t'}), isNull);
      final r = pickTripStatusPrompt(
          [_trip('t'), _trip('u', start: DateTime(2026, 12, 2))],
          today,
          {'t'});
      expect(r?.trip.id, 'u');
    });

    test('多個符合時取開始日較早者', () {
      final r = pickTripStatusPrompt([
        _trip('later', start: DateTime(2026, 12, 2), end: DateTime(2026, 12, 5)),
        _trip('ended', status: TripStatus.ongoing,
            start: DateTime(2026, 11, 20), end: DateTime(2026, 11, 25)),
      ], DateTime(2026, 12, 3), const {});
      expect(r?.trip.id, 'ended');
      expect(r?.kind, TripPromptKind.finish);
    });
  });
}
