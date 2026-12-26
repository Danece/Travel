// 快速記帳入口與旅程狀態顏色
//
// - tripDayProgress：旅程紀錄卡片的「第 N 天／共 M 天」
// - 旅程清單卡片「記一筆」（UX 批次 C，取代首頁捷徑）：進行中、已完成的旅程顯示；
//   點擊直接開記帳表單、寫入此旅程、留在清單；點卡片其他位置仍進詳情
// - 狀態顏色：淺色 / 深色都有文字標籤，標籤與色條的對比足夠，三種狀態顏色不同

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/services/expense_summary.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_list_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_status_style.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_widgets.dart';

import 'support/fake_trip_repository.dart';

void main() {
  final today = DateTime(2026, 12, 10, 9);

  // ══════════════════════════════════════════════════════════════════════════
  // 天數進度（旅程紀錄卡片「第 N 天／共 M 天」）
  // ══════════════════════════════════════════════════════════════════════════

  test('tripDayProgress：第幾天 / 共幾天；未開始 0、已過結束日為總天數 + 1', () {
    final a = testTrip('a', start: DateTime(2026, 12, 9), end: DateTime(2026, 12, 12));
    final future =
        testTrip('future', start: DateTime(2026, 12, 15), end: DateTime(2026, 12, 18));
    final past =
        testTrip('past', start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 3));
    expect(tripDayProgress(a, today), (day: 2, totalDays: 4));
    expect(tripDayProgress(future, today), (day: 0, totalDays: 4));
    expect(tripDayProgress(past, today), (day: 4, totalDays: 3));
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 旅程清單卡片的「記一筆」（取代首頁捷徑）
  // ══════════════════════════════════════════════════════════════════════════

  group('旅程卡片「記一筆」', () {
    late FakeTripRepository repo;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      repo = FakeTripRepository();
    });

    Future<void> pump(WidgetTester tester) async {
      final router = GoRouter(
        initialLocation: '/trips',
        routes: [
          GoRoute(
            path: '/trips',
            builder: (_, __) => const TripListPage(),
            routes: [
              GoRoute(
                path: ':id',
                builder: (_, s) =>
                    Scaffold(body: Text('detail ${s.pathParameters['id']}')),
              ),
            ],
          ),
        ],
      );
      await tester.pumpWidget(ProviderScope(
        overrides: [tripRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp.router(routerConfig: router),
      ));
      await tester.pumpAndSettle();
    }

    Finder button(String id) => find.byKey(ValueKey('trip-card-expense-$id'));

    testWidgets('進行中、已完成的旅程卡片有「記一筆」；規劃中沒有', (tester) async {
      repo.trips['on'] = testTrip('on', name: '東京', status: TripStatus.ongoing);
      repo.trips['plan'] = testTrip('plan', name: '大阪');
      repo.trips['done'] =
          testTrip('done', name: '京都', status: TripStatus.done);
      await pump(tester);

      // 有進行中的旅程 → 預設開在「旅程紀錄」分頁
      expect(button('on'), findsOneWidget);
      expect(button('done'), findsOneWidget);
      expect(
          find.descendant(of: button('on'), matching: find.text('記一筆')),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trip-tab-planning')));
      await tester.pumpAndSettle();
      expect(find.text('大阪'), findsOneWidget);
      expect(button('plan'), findsNothing);
    });

    testWidgets('已完成的旅程也能記帳（補記）', (tester) async {
      repo.trips['done'] =
          testTrip('done', name: '京都', status: TripStatus.done);
      await pump(tester);
      await tester.tap(find.byKey(const ValueKey('trip-tab-records')));
      await tester.pumpAndSettle();
      await tester.tap(button('done'));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('expense-amount')), '500');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();
      expect(repo.expenses.values.single.tripId, 'done');
    });

    testWidgets('點擊直接開記帳表單（不選行程、不進詳情），存檔寫入此旅程並留在清單',
        (tester) async {
      repo.trips['on'] = testTrip('on', name: '東京', status: TripStatus.ongoing);
      repo.trips['on2'] =
          testTrip('on2', name: '京都', status: TripStatus.ongoing);
      await pump(tester);

      await tester.tap(button('on'));
      await tester.pumpAndSettle();
      expect(find.textContaining('detail'), findsNothing, reason: '不會進入詳情');

      await tester.enterText(
          find.byKey(const ValueKey('expense-amount')), '1200');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();

      final saved = repo.expenses.values.single;
      expect(saved.tripId, 'on');
      expect(saved.amount, 1200);
      expect(find.text('已記錄 ¥1,200'), findsOneWidget);
      expect(find.byType(TripListPage), findsOneWidget);
    });

    testWidgets('關閉表單不寫入', (tester) async {
      repo.trips['on'] = testTrip('on', name: '東京', status: TripStatus.ongoing);
      await pump(tester);
      await tester.tap(button('on'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5)); // 點表單外面
      await tester.pumpAndSettle();
      expect(repo.expenses, isEmpty);
      expect(find.byKey(const ValueKey('expense-amount')), findsNothing);
    });

    testWidgets('點卡片其他位置仍進入旅程詳情', (tester) async {
      repo.trips['on'] = testTrip('on', name: '東京', status: TripStatus.ongoing);
      await pump(tester);
      await tester.tap(find.text('東京'));
      await tester.pumpAndSettle();
      expect(find.text('detail on'), findsOneWidget);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 狀態顏色與標籤
  // ══════════════════════════════════════════════════════════════════════════

  group('旅程狀態顏色', () {
    double contrast(Color a, Color b) {
      final la = a.computeLuminance(), lb = b.computeLuminance();
      final (hi, lo) = la > lb ? (la, lb) : (lb, la);
      return (hi + 0.05) / (lo + 0.05);
    }

    for (final brightness in Brightness.values) {
      test('${brightness.name}：標籤對比 ≥ 4.5、色條對卡片 ≥ 3、三種狀態色條不同', () {
        final card = brightness == Brightness.dark
            ? const Color(0xFF1C1B1F)
            : const Color(0xFFFFFFFF);
        final bars = <Color>{};
        for (final s in TripStatus.values) {
          final c = tripStatusColors(s, brightness);
          expect(contrast(c.chipForeground, c.chipBackground),
              greaterThanOrEqualTo(4.5),
              reason: '${s.name} 標籤文字');
          expect(contrast(c.bar, card), greaterThanOrEqualTo(3),
              reason: '${s.name} 色條');
          bars.add(c.bar);
        }
        expect(bars, hasLength(3));
      });

      testWidgets('${brightness.name}：每個狀態都有文字標籤，顏色來自同一組定義',
          (tester) async {
        final l10n = AppLocalizations(const Locale('zh', 'TW'));
        await tester.pumpWidget(MaterialApp(
          theme: ThemeData(brightness: brightness),
          home: Scaffold(
            body: Column(children: [
              for (final s in TripStatus.values)
                SizedBox(
                  height: 40,
                  child: Row(children: [
                    TripStatusBar(status: s),
                    TripStatusChip(status: s, l10n: l10n),
                  ]),
                ),
            ]),
          ),
        ));

        const labels = {
          TripStatus.planning: '規劃中',
          TripStatus.ongoing: '進行中',
          TripStatus.done: '已完成',
        };
        for (final s in TripStatus.values) {
          final colors = tripStatusColors(s, brightness);
          final chip = find.byKey(ValueKey('trip-status-chip-${s.name}'));
          expect(find.descendant(of: chip, matching: find.text(labels[s]!)),
              findsOneWidget);
          final decoration = tester.widget<Container>(chip).decoration
              as BoxDecoration;
          expect(decoration.color, colors.chipBackground);
          final bar = tester.widget<Container>(
              find.byKey(ValueKey('trip-status-bar-${s.name}')));
          expect(bar.color, colors.bar);
        }
      });
    }
  });
}
