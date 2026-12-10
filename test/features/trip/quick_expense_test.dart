// 首頁「記一筆」選行程與旅程狀態顏色（v1.8 UX 批次 A）
//
// - defaultQuickExpenseTrip：預設高亮「今天在日期區間內且最近使用」的行程；
//   最近使用的行程已不存在 / 已結束時忽略
// - 首頁捷徑分支：0 個（提示 + 前往旅程清單）、1 個（直接記帳）、2 個以上（先選行程）
// - 記帳表單頂端的行程標籤：切換行程後已輸入的金額、備註、分類保留，寫入新行程
// - 狀態顏色：淺色 / 深色都有文字標籤，標籤與色條的對比足夠，三種狀態顏色不同

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/domain/services/expense_summary.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/widgets/home_expense_shortcut.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_status_style.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_widgets.dart';

import 'support/fake_trip_repository.dart';

void main() {
  final today = DateTime(2026, 12, 10, 9);

  // ══════════════════════════════════════════════════════════════════════════
  // 預設行程的選擇邏輯
  // ══════════════════════════════════════════════════════════════════════════

  group('defaultQuickExpenseTrip', () {
    // 今天 12/10：a、b 在區間內；future 尚未開始；past 已過結束日（狀態仍是進行中）
    final a = testTrip('a',
        status: TripStatus.ongoing,
        start: DateTime(2026, 12, 9),
        end: DateTime(2026, 12, 12));
    final b = testTrip('b',
        status: TripStatus.ongoing,
        start: DateTime(2026, 12, 5),
        end: DateTime(2026, 12, 20));
    final future = testTrip('future',
        status: TripStatus.ongoing,
        start: DateTime(2026, 12, 15),
        end: DateTime(2026, 12, 18));
    final past = testTrip('past',
        status: TripStatus.ongoing,
        start: DateTime(2026, 12, 1),
        end: DateTime(2026, 12, 3));
    final done = testTrip('done',
        status: TripStatus.done,
        start: DateTime(2026, 12, 9),
        end: DateTime(2026, 12, 12));

    String? pick(List trips, String? last) =>
        defaultQuickExpenseTrip(trips.cast(), today, last)?.id;

    test('最近使用且今天在區間內 → 優先選它', () {
      // 沒有最近使用時，依起始日最接近今天選 a
      expect(pick([a, b], null), 'a');
      expect(pick([a, b], 'b'), 'b');
    });

    test('最近使用的行程不在今天的區間內 → 改選區間內的行程', () {
      expect(pick([a, future], 'future'), 'a');
    });

    test('最近使用的行程已不存在 → 忽略', () {
      expect(pick([a, b], 'deleted'), 'a');
    });

    test('最近使用的行程已結束（狀態已完成或已過結束日）→ 忽略', () {
      expect(pick([a, b, done], 'done'), 'a');
      expect(pick([past, future], 'past'), 'future',
          reason: '已過結束日的不採用，改依起始日最接近今天');
    });

    test('沒有任何行程在今天的區間內 → 最近使用（尚未結束）優先，否則依起始日', () {
      final future2 = testTrip('future2',
          status: TripStatus.ongoing,
          start: DateTime(2026, 12, 25),
          end: DateTime(2026, 12, 28));
      expect(pick([future, future2], 'future2'), 'future2');
      expect(pick([future, future2], null), 'future');
    });

    test('沒有進行中的行程 → null', () {
      expect(pick([done], 'done'), isNull);
      expect(pick([], null), isNull);
    });

    test('ongoingTripsForExpense：只含進行中，依起始日最接近今天排序', () {
      final list = ongoingTripsForExpense([done, b, future, a], today);
      // a 差 1 天；future 與 b 都差 5 天 → 沿用原規則取較晚開始的 future
      expect(list.map((t) => t.id), ['a', 'future', 'b']);
    });

    test('tripDayProgress：第幾天 / 共幾天', () {
      expect(tripDayProgress(a, today), (day: 2, totalDays: 4));
      expect(tripDayProgress(future, today), (day: 0, totalDays: 4));
      expect(tripDayProgress(past, today), (day: 4, totalDays: 3));
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 首頁捷徑的分支
  // ══════════════════════════════════════════════════════════════════════════

  group('首頁「記一筆」', () {
    late FakeTripRepository repo;
    var goToTripsCalls = 0;
    String? lastUsed;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      repo = FakeTripRepository();
      goToTripsCalls = 0;
      lastUsed = null;
    });

    Future<void> pump(WidgetTester tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [tripRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          home: Scaffold(
            body: HomeExpenseShortcut(
              clock: () => today,
              lastUsedTripId: () async => lastUsed,
              onGoToTrips: (_) => goToTripsCalls++,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> tapShortcut(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('home-expense-shortcut')));
      await tester.pumpAndSettle();
    }

    void addOngoing(String id, String name, DateTime start, DateTime end,
            {String currency = 'JPY'}) =>
        repo.trips[id] = testTrip(id,
                name: name, status: TripStatus.ongoing, start: start, end: end)
            .copyWith(currency: currency);

    testWidgets('0 個：提示「目前沒有進行中的行程」並可前往旅程清單，不開表單', (tester) async {
      repo.trips['p'] = testTrip('p'); // 規劃中
      await pump(tester);
      await tapShortcut(tester);

      expect(find.text('目前沒有進行中的行程'), findsOneWidget);
      expect(find.byKey(const ValueKey('expense-amount')), findsNothing);
      await tester.tap(find.text('前往旅程清單'));
      await tester.pumpAndSettle();
      expect(goToTripsCalls, 1);
    });

    testWidgets('1 個：直接進記帳表單，頂端顯示行程標籤（不可切換）', (tester) async {
      addOngoing('t', '東京五日遊', DateTime(2026, 12, 8), DateTime(2026, 12, 12));
      await pump(tester);
      await tapShortcut(tester);

      expect(find.byKey(const ValueKey('trip-pick-t')), findsNothing,
          reason: '不需選擇行程');
      expect(find.byKey(const ValueKey('expense-amount')), findsOneWidget);
      final chip = tester.widget<ActionChip>(
          find.byKey(const ValueKey('expense-trip-chip')));
      expect(chip.onPressed, isNull, reason: '只有一個行程時不可切換');
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('expense-trip-chip')),
              matching: find.text('東京五日遊')),
          findsOneWidget);
    });

    testWidgets('2 個以上：先選行程（列出名稱、日期、進度，預設高亮最近使用）→ 記帳寫入所選行程',
        (tester) async {
      addOngoing('kyoto', '京都', DateTime(2026, 12, 9), DateTime(2026, 12, 12));
      addOngoing('osaka', '大阪', DateTime(2026, 12, 5), DateTime(2026, 12, 20));
      lastUsed = 'osaka';
      await pump(tester);
      await tapShortcut(tester);

      // 面板列出兩個行程，最近使用的「大阪」被高亮並標示「建議」
      expect(find.byKey(const ValueKey('trip-pick-kyoto')), findsOneWidget);
      expect(find.byKey(const ValueKey('trip-pick-osaka')), findsOneWidget);
      expect(find.byKey(const ValueKey('trip-pick-suggested-osaka')),
          findsOneWidget);
      expect(find.byKey(const ValueKey('trip-pick-suggested-kyoto')),
          findsNothing);
      expect(find.textContaining('第 2 天／共 4 天'), findsOneWidget); // 京都
      expect(find.textContaining('第 6 天／共 16 天'), findsOneWidget); // 大阪
      expect(find.byKey(const ValueKey('expense-amount')), findsNothing);

      await tester.tap(find.byKey(const ValueKey('trip-pick-kyoto')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byKey(const ValueKey('expense-amount')), '800');
      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();

      expect(repo.expenses.values.single.tripId, 'kyoto');
      expect(await PreferencesService.instance.getLastExpenseTripId(), 'kyoto',
          reason: '記帳後記下最近使用的行程');
    });

    testWidgets('2 個以上：關閉選擇面板 → 不開表單、不寫入', (tester) async {
      addOngoing('kyoto', '京都', DateTime(2026, 12, 9), DateTime(2026, 12, 12));
      addOngoing('osaka', '大阪', DateTime(2026, 12, 5), DateTime(2026, 12, 20));
      await pump(tester);
      await tapShortcut(tester);
      await tester.tapAt(const Offset(5, 5)); // 點面板外面
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('expense-amount')), findsNothing);
      expect(repo.expenses, isEmpty);
    });

    testWidgets('表單內切換行程：已輸入的金額、備註、分類保留，存到新行程', (tester) async {
      addOngoing('kyoto', '京都', DateTime(2026, 12, 9), DateTime(2026, 12, 12));
      addOngoing('osaka', '大阪', DateTime(2026, 12, 5), DateTime(2026, 12, 20),
          currency: 'TWD');
      await pump(tester);
      await tapShortcut(tester);
      await tester.tap(find.byKey(const ValueKey('trip-pick-kyoto')));
      await tester.pumpAndSettle();

      // 先輸入內容
      await tester.enterText(
          find.byKey(const ValueKey('expense-amount')), '1500');
      await tester.enterText(find.byKey(const ValueKey('expense-note')), '拉麵');
      await tester.tap(find.byKey(const ValueKey('expense-cat-transport')));
      await tester.pump();

      // 點頂端行程標籤 → 選「大阪」
      await tester.tap(find.byKey(const ValueKey('expense-trip-chip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('trip-pick-suggested-kyoto')),
          findsOneWidget,
          reason: '切換面板高亮目前的行程');
      await tester.tap(find.byKey(const ValueKey('trip-pick-osaka')));
      await tester.pumpAndSettle();

      // 內容保留、標籤改為大阪
      expect(
          tester
              .widget<EditableText>(find.descendant(
                  of: find.byKey(const ValueKey('expense-amount')),
                  matching: find.byType(EditableText)))
              .controller
              .text,
          '1500');
      expect(
          tester
              .widget<EditableText>(find.descendant(
                  of: find.byKey(const ValueKey('expense-note')),
                  matching: find.byType(EditableText)))
              .controller
              .text,
          '拉麵');
      expect(
          find.descendant(
              of: find.byKey(const ValueKey('expense-trip-chip')),
              matching: find.text('大阪')),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('expense-save')));
      await tester.pumpAndSettle();

      final saved = repo.expenses.values.single;
      expect(saved.tripId, 'osaka');
      expect(saved.amount, 1500);
      expect(saved.note, '拉麵');
      expect(saved.category, 'transport');
      expect(find.text('已記錄 NT\$1,500'), findsOneWidget,
          reason: '以實際寫入行程的幣別顯示');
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
