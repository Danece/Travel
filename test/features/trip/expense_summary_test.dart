// 花費統計（純函式）
//   c. 預設關聯地點：今天最近一個「已到達」的地點
//   d. 每日分組與小計、預算進度與超支判定、地點小計
//   g. 首頁捷徑的旅程選擇：無進行中旅程時為 null，多個時取起始日最接近今天者

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/domain/services/expense_summary.dart';

TripStopEntity _stop(String id,
        {StopStatus status = StopStatus.arrived,
        DateTime? arrivedAt,
        int order = 0}) =>
    TripStopEntity(
      id: id,
      tripId: 't',
      dayIndex: 0,
      name: id,
      latitude: 0,
      longitude: 0,
      status: status,
      arrivedAt: arrivedAt,
      sortOrder: order,
    );

TripExpenseEntity _e(String id, double amount, DateTime at, {String? stop}) =>
    TripExpenseEntity(
        id: id, tripId: 't', amount: amount, spentAt: at, stopId: stop);

TripEntity _trip(String id,
        {double? budget,
        String currency = 'TWD',
        TripStatus status = TripStatus.planning,
        DateTime? start,
        DateTime? created}) =>
    TripEntity(
      id: id,
      name: id,
      startDate: start ?? DateTime(2026, 12, 1),
      endDate: (start ?? DateTime(2026, 12, 1)).add(const Duration(days: 5)),
      budget: budget,
      currency: currency,
      status: status,
      createdAt: created ?? DateTime(2026, 11, 1),
      updatedAt: DateTime(2026, 11, 1),
    );

void main() {
  final now = DateTime(2026, 12, 2, 15, 0);

  group('c. defaultExpenseStop', () {
    test('今天已到達的地點中取到達時間最晚者', () {
      final stops = [
        _stop('morning', arrivedAt: DateTime(2026, 12, 2, 9)),
        _stop('noon', arrivedAt: DateTime(2026, 12, 2, 12, 30)),
        _stop('yesterday', arrivedAt: DateTime(2026, 12, 1, 20)),
      ];
      expect(defaultExpenseStop(stops, now)?.id, 'noon');
    });

    test('昨天的到達、待前往、略過都不算 → null', () {
      final stops = [
        _stop('yesterday', arrivedAt: DateTime(2026, 12, 1, 23, 59)),
        _stop('pending', status: StopStatus.pending),
        _stop('skipped', status: StopStatus.skipped),
        // 狀態已改為待前往但殘留時間（理論上不會發生）也不算
        _stop('stale', status: StopStatus.pending,
            arrivedAt: DateTime(2026, 12, 2, 14)),
      ];
      expect(defaultExpenseStop(stops, now), isNull);
      expect(defaultExpenseStop(const [], now), isNull);
    });

    test('今天只有日期（00:00）的到達也算今天', () {
      final stops = [_stop('dateOnly', arrivedAt: DateTime(2026, 12, 2))];
      expect(defaultExpenseStop(stops, now)?.id, 'dateOnly');
    });

    test('到達時間相同時取 sort_order 較大（排得較後面）者', () {
      final at = DateTime(2026, 12, 2, 10);
      final stops = [
        _stop('first', arrivedAt: at, order: 0),
        _stop('second', arrivedAt: at, order: 1),
      ];
      expect(defaultExpenseStop(stops, now)?.id, 'second');
    });

    test('已到達但沒有到達時間 → 不算', () {
      expect(defaultExpenseStop([_stop('x')], now), isNull);
    });
  });

  group('d. 每日分組與小計', () {
    test('依日期新到舊分組，組內依時間新到舊，小計無浮點誤差', () {
      final groups = groupExpensesByDay([
        _e('a', 0.1, DateTime(2026, 12, 1, 9)),
        _e('b', 0.2, DateTime(2026, 12, 1, 20)),
        _e('c', 100, DateTime(2026, 12, 3, 8)),
        _e('d', 1.1, DateTime(2026, 12, 1, 12)),
      ], 'TWD');

      expect([for (final g in groups) g.date],
          [DateTime(2026, 12, 3), DateTime(2026, 12, 1)]);
      expect([for (final e in groups[1].expenses) e.id], ['b', 'd', 'a']);
      expect(groups[1].subtotal, 1.4);
      expect(groups[0].subtotal, 100);
    });

    test('跨午夜的兩筆分在不同天；沒有花費時為空清單', () {
      final groups = groupExpensesByDay([
        _e('late', 50, DateTime(2026, 12, 1, 23, 59, 59)),
        _e('early', 60, DateTime(2026, 12, 2, 0, 0, 1)),
      ], 'JPY');
      expect(groups.length, 2);
      expect(groupExpensesByDay(const [], 'TWD'), isEmpty);
    });
  });

  group('d. 預算進度與超支', () {
    test('未超出：比例、進度條、超出金額為 0', () {
      final p = computeBudgetProgress(
          [_e('a', 300, now), _e('b', 200, now)], _trip('t', budget: 1000));
      expect(p.total, 500);
      expect(p.ratio, 0.5);
      expect(p.barValue, 0.5);
      expect(p.isOver, isFalse);
      expect(p.overAmount, 0);
    });

    test('剛好等於預算 → 不算超支', () {
      final p = computeBudgetProgress(
          [_e('a', 0.1, now), _e('b', 0.2, now)], _trip('t', budget: 0.3));
      expect(p.isOver, isFalse, reason: '0.1 + 0.2 不會因浮點誤差超過 0.3');
      expect(p.barValue, 1);
    });

    test('超出：isOver、超出金額、進度條封頂為 1', () {
      final p = computeBudgetProgress(
          [_e('a', 800.5, now), _e('b', 300.25, now)],
          _trip('t', budget: 1000));
      expect(p.total, 1100.75);
      expect(p.isOver, isTrue);
      expect(p.overAmount, 100.75);
      expect(p.barValue, 1);
    });

    test('未設定預算：只有總花費，沒有比例與超支', () {
      final p = computeBudgetProgress([_e('a', 500, now)], _trip('t'));
      expect(p.hasBudget, isFalse);
      expect(p.ratio, isNull);
      expect(p.isOver, isFalse);
      expect(p.barValue, 0);
    });

    test('預算為 0：有花費就是超支', () {
      final p = computeBudgetProgress([_e('a', 1, now)], _trip('t', budget: 0));
      expect(p.isOver, isTrue);
      expect(p.overAmount, 1);
      expect(p.barValue, 1);
    });

    test('JPY：以整數比較', () {
      final p = computeBudgetProgress(
          [_e('a', 50000, now), _e('b', 30001, now)],
          _trip('t', budget: 80000, currency: 'JPY'));
      expect(p.isOver, isTrue);
      expect(p.overAmount, 1);
    });
  });

  test('d. 地點花費小計：只含有關聯的花費', () {
    final m = expenseSubtotalsByStop([
      _e('a', 0.1, now, stop: 's1'),
      _e('b', 0.2, now, stop: 's1'),
      _e('c', 50, now, stop: 's2'),
      _e('d', 999, now),
    ], 'TWD');
    expect(m, {'s1': 0.3, 's2': 50.0});
  });

  group('g. pickExpenseShortcutTrip', () {
    final today = DateTime(2026, 12, 10, 9);

    test('沒有進行中的旅程 → null', () {
      expect(pickExpenseShortcutTrip(const [], today), isNull);
      expect(
          pickExpenseShortcutTrip([
            _trip('planning'),
            _trip('done', status: TripStatus.done),
          ], today),
          isNull);
    });

    test('多個進行中 → 起始日最接近今天者', () {
      final r = pickExpenseShortcutTrip([
        _trip('long-ago', status: TripStatus.ongoing, start: DateTime(2026, 11, 1)),
        _trip('recent', status: TripStatus.ongoing, start: DateTime(2026, 12, 8)),
        _trip('planning-today', start: DateTime(2026, 12, 10)), // 不是進行中
      ], today);
      expect(r?.id, 'recent');
    });

    test('距離相同（昨天開始 vs 明天開始）→ 取較晚開始者', () {
      final r = pickExpenseShortcutTrip([
        _trip('yesterday', status: TripStatus.ongoing, start: DateTime(2026, 12, 9)),
        _trip('tomorrow', status: TripStatus.ongoing, start: DateTime(2026, 12, 11)),
      ], today);
      expect(r?.id, 'tomorrow');
    });

    test('起始日相同 → 取較新建立者', () {
      final r = pickExpenseShortcutTrip([
        _trip('old', status: TripStatus.ongoing,
            start: DateTime(2026, 12, 9), created: DateTime(2026, 10, 1)),
        _trip('new', status: TripStatus.ongoing,
            start: DateTime(2026, 12, 9), created: DateTime(2026, 11, 1)),
      ], today);
      expect(r?.id, 'new');
    });
  });
}
