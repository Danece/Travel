// 旅程分享預覽頁
//
// - 旅程詳情選單「分享」進入
// - 模式預設：已完成 → 回顧版，其餘 → 規劃版；回顧版但未完成時提示
// - 開關：顯示花費（預設關）、顯示到達狀態（預設開）
// - 沒有停靠點：分享按鈕停用並提示
// - 分享送出與預覽相同的文字；只讀取不寫入

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_share_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_arrival_coordinator.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

import 'support/fake_trip_repository.dart';

void main() {
  late FakeTripRepository repo;
  late List<(String, String)> sent;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = FakeTripRepository();
    sent = [];
    repo.trips['t'] = testTrip('t', name: '東京五日遊');
    repo.stops
      ..['a'] = testStop('a', 't', 0, status: StopStatus.arrived, order: 0)
      ..['b'] = testStop('b', 't', 1, order: 0);
    repo.expenses['e1'] = TripExpenseEntity(
        id: 'e1', tripId: 't', amount: 1200, category: 'food',
        spentAt: DateTime(2026, 12, 1, 12));
  });

  Future<void> pump(WidgetTester tester, {String location = '/trips/t/share'}) async {
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/trips/:id',
          builder: (_, s) => TripDetailPage(tripId: s.pathParameters['id']!),
          routes: [
            GoRoute(
              path: 'share',
              builder: (_, s) => TripSharePage(
                tripId: s.pathParameters['id']!,
                send: (text, subject) async => sent.add((text, subject)),
              ),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        tripRepositoryProvider.overrideWithValue(repo),
        markerNotifierProvider.overrideWith(() => FakeMarkerNotifier(const [])),
        arrivalMarkerReaderProvider.overrideWithValue(() async => const []),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
  }

  final preview = find.byKey(const ValueKey('share-preview'));
  Finder inPreview(String text) =>
      find.descendant(of: preview, matching: find.text(text));

  testWidgets('旅程詳情選單「分享」進入預覽頁', (tester) async {
    await pump(tester, location: '/trips/t');
    await tester.tap(find.byTooltip('更多'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(find.byType(TripSharePage), findsOneWidget);
    expect(inPreview('東京五日遊'), findsOneWidget);
  });

  testWidgets('規劃中的旅程預設規劃版；改選回顧版時提示尚未結束並顯示達成率', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('share-recap-warning')), findsNothing);
    expect(find.textContaining('達成率'), findsNothing);
    expect(inPreview('Day 1・12/1'), findsOneWidget);
    expect(inPreview('1. 地點 a（日本） ✓'), findsOneWidget);
    expect(inPreview('1. 地點 b（日本） ○'), findsOneWidget);
    expect(inPreview('（未安排）'), findsOneWidget, reason: 'Day 3 沒有安排');

    await tester.tap(find.text('旅後回顧版'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-recap-warning')), findsOneWidget);
    expect(inPreview('達成率 50%（1 / 2）'), findsOneWidget);
  });

  testWidgets('已完成的旅程預設回顧版，不顯示尚未結束的提示', (tester) async {
    repo.trips['t'] = repo.trips['t']!.copyWith(status: TripStatus.done);
    await pump(tester);
    expect(inPreview('達成率 50%（1 / 2）'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-recap-warning')), findsNothing);
  });

  testWidgets('顯示花費預設關閉；開啟後預覽出現總額與分類', (tester) async {
    await pump(tester);
    expect(
        tester
            .widget<SwitchListTile>(
                find.byKey(const ValueKey('share-show-expenses')))
            .value,
        isFalse);
    expect(find.descendant(of: preview, matching: find.textContaining('¥')),
        findsNothing);

    await tester.tap(find.byKey(const ValueKey('share-show-expenses')));
    await tester.pumpAndSettle();
    expect(inPreview('總花費 ¥1,200'), findsOneWidget);
    expect(inPreview('餐飲 ¥1,200（100%）'), findsOneWidget);
  });

  testWidgets('關閉到達狀態：停靠點不帶符號', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('share-show-arrival')));
    await tester.pumpAndSettle();
    expect(inPreview('1. 地點 a（日本）'), findsOneWidget);
  });

  testWidgets('分享：送出與預覽相同的文字，不寫入任何資料', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('share-button')));
    await tester.pumpAndSettle();
    final (text, subject) = sent.single;
    expect(subject, '東京五日遊');
    expect(text, startsWith('東京五日遊\n2026/12/01 – 2026/12/03・共 3 天'));
    expect(text, contains('1. 地點 a（日本） ✓'));
    expect(text, isNot(contains('¥')), reason: '花費預設不分享');
    expect(repo.statusWrites, isEmpty);
    expect(repo.updatedTrips, isEmpty);
  });

  testWidgets('沒有停靠點：分享按鈕停用並提示', (tester) async {
    repo.stops.clear();
    await pump(tester);
    final button = tester.widget<FilledButton>(
        find.byKey(const ValueKey('share-button')));
    expect(button.onPressed, isNull);
    expect(find.text('這趟旅程還沒有停靠點，無法分享'), findsOneWidget);
    expect(inPreview('（未安排）'), findsNWidgets(3));
  });
}
