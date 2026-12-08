// 旅程分享資料
//
// - TripShareDataBuilder：依天分組與順序、國家來源、達成率（沿用旅後總結算法）、
//   花費開關關閉時不含任何金額、只讀取不寫入
// - 文字版面（buildTripShareLines / tripShareText）：模式、到達狀態、花費開關

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/add_stops_result.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_stop_entity.dart';
import 'package:travel_mark/features/trip/domain/services/trip_share_data.dart';
import 'package:travel_mark/features/trip/domain/services/trip_summary.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_share_text.dart';

import 'support/fake_trip_repository.dart';

/// 任何寫入都記錄並拋出：確認 builder 只讀取
class _ReadOnlyRepo extends FakeTripRepository {
  final writes = <String>[];

  Never _no(String name) {
    writes.add(name);
    throw StateError('分享不可寫入：$name');
  }

  @override
  Future<void> createTrip(TripEntity trip) async => _no('createTrip');
  @override
  Future<TripEntity> updateTrip(TripEntity trip) async => _no('updateTrip');
  @override
  Future<void> deleteTrip(String id) async => _no('deleteTrip');
  @override
  Future<TripStopEntity> addStop(TripStopEntity stop) async => _no('addStop');
  @override
  Future<void> updateStop(TripStopEntity stop) async => _no('updateStop');
  @override
  Future<TripStopEntity> updateStopMovingDay(TripStopEntity stop) async =>
      _no('updateStopMovingDay');
  @override
  Future<void> deleteStop(String stopId) async => _no('deleteStop');
  @override
  Future<void> reorderStops(String t, int d, List<String> ids) async =>
      _no('reorderStops');
  @override
  Future<AddStopsResult> addStopsFromMarkers(
          String t, int d, List<MarkerEntity> m) async =>
      _no('addStopsFromMarkers');
  @override
  Future<TripStopEntity> markStopArrived(
          String s, String m, DateTime a, ArrivalSource src) async =>
      _no('markStopArrived');
  @override
  Future<TripStopEntity?> revertStopArrival(String s, String m) async =>
      _no('revertStopArrival');
  @override
  Future<TripStopEntity> setStopStatus(String s, StopStatus st) async =>
      _no('setStopStatus');
  @override
  Future<void> addExpense(TripExpenseEntity e) async => _no('addExpense');
  @override
  Future<void> updateExpense(TripExpenseEntity e) async => _no('updateExpense');
  @override
  Future<void> deleteExpense(String id) async => _no('deleteExpense');
}

TripStopEntity _stop(String id, int day,
        {int order = 0,
        StopStatus status = StopStatus.pending,
        String? markerId,
        String? sourceMarkerId}) =>
    TripStopEntity(
      id: id,
      tripId: 't',
      dayIndex: day,
      name: '地點 $id',
      latitude: 0,
      longitude: 0,
      status: status,
      sortOrder: order,
      markerId: markerId,
      sourceMarkerId: sourceMarkerId,
      budget: 9999, // 地點預算不可出現在分享資料
    );

MarkerEntity _marker(String id, String country) => MarkerEntity(
    id: id,
    title: id,
    country: country,
    createdAt: DateTime(2026, 12, 1),
    latitude: 0,
    longitude: 0,
    rating: 3);

void main() {
  late _ReadOnlyRepo repo;
  final l10n = AppLocalizations(const Locale('zh', 'TW'));

  setUp(() {
    repo = _ReadOnlyRepo();
    // 12/01 ~ 12/03（3 天），日本，JPY 預算 80,000
    repo.trips['t'] = testTrip('t', name: '東京五日遊');
    repo.stops
      ..['c'] = _stop('c', 0, order: 2, status: StopStatus.skipped)
      ..['a'] = _stop('a', 0, order: 0, status: StopStatus.arrived,
          markerId: 'm-kr')
      ..['b'] = _stop('b', 0, order: 1, sourceMarkerId: 'm-tw')
      ..['d'] = _stop('d', 2, order: 0, status: StopStatus.arrived)
      ..['late'] = _stop('late', 4, order: 0); // 超出旅程天數
    repo.expenses
      ..['e1'] = TripExpenseEntity(id: 'e1', tripId: 't', amount: 1200,
          category: 'food', spentAt: DateTime(2026, 12, 1, 12))
      ..['e2'] = TripExpenseEntity(id: 'e2', tripId: 't', amount: 800,
          category: 'transport', spentAt: DateTime(2026, 12, 2, 9));
  });

  TripShareDataBuilder builder() => TripShareDataBuilder(repo,
      loadMarkers: () async =>
          [_marker('m-kr', 'South Korea'), _marker('m-tw', '台灣')]);

  group('TripShareDataBuilder', () {
    test('基本資訊：名稱、起訖日期、天數、狀態', () async {
      final d = (await builder().build('t'))!;
      expect(d.tripName, '東京五日遊');
      expect(d.startDate, DateTime(2026, 12, 1));
      expect(d.endDate, DateTime(2026, 12, 3));
      expect(d.dayCount, 3);
      expect(d.tripStatus, TripStatus.planning);
      expect(d.stopCount, 5);
      expect(d.hasStops, isTrue);
    });

    test('依天分組：每天都列出、同天依 sort_order、順序 1 起算、超出天數補上', () async {
      final d = (await builder().build('t'))!;
      expect([for (final day in d.days) day.dayIndex], [0, 1, 2, 3, 4]);
      expect([for (final s in d.days[0].stops) (s.order, s.name)],
          [(1, '地點 a'), (2, '地點 b'), (3, '地點 c')]);
      expect(d.days[1].stops, isEmpty, reason: '沒有安排的天為空清單');
      expect(d.days[4].stops.single.name, '地點 late');
      expect(d.days[0].date, DateTime(2026, 12, 1));
      expect(d.days[2].date, DateTime(2026, 12, 3));
      expect(d.days[0].stops[0].status, StopStatus.arrived);
    });

    test('國家：關聯標記 → 來源標記 → 旅程國家，以 displayName 顯示', () async {
      final d = (await builder().build('t'))!;
      final stops = d.days[0].stops;
      expect(stops[0].countryLabel, '韓國', reason: 'marker_id 的標記');
      expect(stops[1].countryLabel, '台灣', reason: 'source_marker_id，正規化後顯示');
      expect(stops[2].countryLabel, '日本', reason: '退回旅程國家');

      final en = (await builder().build('t', isEn: true))!;
      expect(en.days[0].stops[0].countryLabel, 'South Korea');
    });

    test('沒有國家資訊時為 null；未提供標記讀取時一律用旅程國家', () async {
      repo.trips['t'] = testTrip('t', country: null);
      final d = (await TripShareDataBuilder(repo).build('t'))!;
      expect(d.days[0].stops.every((s) => s.countryLabel == null), isTrue);
    });

    test('達成率：已到達 ÷ 非略過總數，與旅後總結的算法一致', () async {
      final d = (await builder().build('t'))!;
      // 5 個地點：已到達 2、略過 1 → 2 / 4
      expect(d.completion.arrived, 2);
      expect(d.completion.denominator, 4);
      expect(d.completion.percent, 50);
      final summary = computeCompletion(repo.stops.values.toList(),
          excludeSkipped: true);
      expect(d.completion.rate, summary.rate);
    });

    test('花費開關關閉：expenses 為 null，資料中不含任何金額', () async {
      final d = (await builder().build('t'))!;
      expect(d.expenses, isNull);
      // 文字版面即使要求顯示花費也沒有金額可顯示
      final text = tripShareText(buildTripShareLines(d, l10n,
          mode: TripShareMode.recap, showArrival: true, showExpenses: true));
      expect(text, isNot(contains('¥')));
      expect(text, isNot(contains('1,200')));
      expect(text, isNot(contains('9,999')), reason: '地點預算不帶入');
      expect(text, isNot(contains('80,000')), reason: '旅程預算不帶入');
    });

    test('花費開關開啟：總額與分類（百分比加總 100）', () async {
      final d = (await builder().build('t', includeExpenses: true))!;
      expect(d.expenses!.total, 2000);
      expect(d.expenses!.currency, 'JPY');
      expect([for (final c in d.expenses!.categories) c.percent], [60, 40]);
    });

    test('只讀取：不呼叫任何寫入方法', () async {
      await builder().build('t', includeExpenses: true);
      expect(repo.writes, isEmpty);
    });

    test('旅程不存在 → null；沒有停靠點 → hasStops 為 false、達成率為 null', () async {
      expect(await builder().build('nope'), isNull);
      repo.stops.clear();
      final d = (await builder().build('t'))!;
      expect(d.hasStops, isFalse);
      expect(d.completion.rate, isNull);
      expect(d.days, hasLength(3));
    });
  });

  group('文字版面', () {
    late TripShareData data;
    setUp(() async => data = (await builder().build('t', includeExpenses: true))!);

    List<String> lines({
      TripShareMode mode = TripShareMode.plan,
      bool arrival = true,
      bool expenses = false,
    }) =>
        [
          for (final l in buildTripShareLines(data, l10n,
              mode: mode, showArrival: arrival, showExpenses: expenses))
            l.text
        ];

    test('規劃版：標題、日期與天數、各天停靠點，沒有達成率', () {
      final t = lines();
      expect(t.take(2), ['東京五日遊', '2026/12/01 – 2026/12/03・共 3 天']);
      expect(t, contains('Day 1・12/1'));
      expect(t, contains('1. 地點 a（韓國） ✓'));
      expect(t, contains('3. 地點 c（日本） ✗'));
      expect(t, contains('2. 地點 b（台灣） ○'));
      expect(t, contains('（未安排）'));
      expect(t.any((l) => l.startsWith('達成率')), isFalse);
    });

    test('回顧版：加上達成率', () {
      expect(lines(mode: TripShareMode.recap), contains('達成率 50%（2 / 4）'));
    });

    test('關閉到達狀態：停靠點不帶符號', () {
      final t = lines(arrival: false);
      expect(t, contains('1. 地點 a（韓國）'));
      expect(t.any((l) => l.contains('✓')), isFalse);
    });

    test('顯示花費：總額與分類；關閉時不出現', () {
      final on = lines(expenses: true);
      expect(on, contains('總花費 ¥2,000'));
      expect(on, contains('餐飲 ¥1,200（60%）'));
      expect(lines().any((l) => l.contains('¥')), isFalse);
    });

    test('純文字：天與天之間空一行', () {
      final text = tripShareText(buildTripShareLines(data, l10n,
          mode: TripShareMode.plan, showArrival: false, showExpenses: false));
      expect(text, contains('共 3 天\n\nDay 1・12/1\n1. 地點 a（韓國）'));
    });
  });
}
