// 旅程分享預覽頁
//
// - 旅程詳情選單「分享」進入
// - 預覽為實際的分享卡片，可左右滑動；超過 6 張時提示張數
// - 模式預設：已完成 → 回顧版，其餘 → 規劃版；回顧版但未完成時提示
// - 開關：顯示花費（預設關）、顯示到達狀態（預設開；圖片只在回顧版顯示）
// - 動作：分享圖片（一次多張）、儲存到相簿（逐張）、分享文字（次要）
// - 沒有停靠點：三個動作都停用並提示
// - 只讀取不寫入

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/widgets/thick/thick.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_expense_entity.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_detail_page.dart';
import 'package:travel_mark/features/trip/presentation/pages/trip_share_page.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_arrival_coordinator.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/utils/trip_share_text.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_share_card.dart';

import 'support/fake_trip_repository.dart';

void main() {
  late FakeTripRepository repo;
  late List<(String, String)> sentText;
  late List<(int, String)> sharedImages; // (張數, 主旨)
  late List<String> savedNames;
  late int rendered;
  // PDF：每次產生時的選項（模式, 到達狀態, 花費）、送出的（位元組數, 主旨）
  late List<(TripShareMode, bool, bool, bool)> pdfMade;
  late List<(int, String)> pdfShared;
  // 不為 null 時，產生 PDF 會等到它完成（用來檢查進度顯示）
  Completer<void>? pdfGate;
  Object? pdfError;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = FakeTripRepository();
    sentText = [];
    sharedImages = [];
    savedNames = [];
    rendered = 0;
    pdfMade = [];
    pdfShared = [];
    pdfGate = null;
    pdfError = null;
    repo.trips['t'] = testTrip('t', name: '東京五日遊');
    repo.stops
      ..['a'] = testStop('a', 't', 0, status: StopStatus.arrived, order: 0)
      ..['b'] = testStop('b', 't', 1, order: 0);
    repo.expenses['e1'] = TripExpenseEntity(
        id: 'e1',
        tripId: 't',
        amount: 1200,
        category: 'food',
        spentAt: DateTime(2026, 12, 1, 12));
  });

  Future<void> pump(WidgetTester tester,
      {String location = '/trips/t/share'}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);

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
                send: (text, subject) async => sentText.add((text, subject)),
                shareImages: (images, subject) async =>
                    sharedImages.add((images.length, subject)),
                saveImage: (bytes, name) async {
                  savedNames.add(name);
                  return true;
                },
                // 測試環境無法真的截圖：每張卡片回傳假的 PNG 位元組
                renderCard: (card) async {
                  expect(card, isA<TripShareCardWidget>());
                  rendered++;
                  return Uint8List.fromList([rendered]);
                },
                makePdf: (data, l10n,
                    {required mode,
                    required showArrival,
                    required showExpenses}) async {
                  pdfMade.add((
                    mode,
                    showArrival,
                    showExpenses,
                    data.expenses != null,
                  ));
                  await pdfGate?.future;
                  if (pdfError != null) throw pdfError!;
                  return Uint8List.fromList([1, 2, 3]);
                },
                sharePdf: (pdf, subject) async =>
                    pdfShared.add((pdf.length, subject)),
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

  testWidgets('旅程詳情選單「分享」進入預覽頁，預覽為分享卡片', (tester) async {
    await pump(tester, location: '/trips/t');
    await tester.tap(find.byKey(const ValueKey('trip-detail-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享'));
    await tester.pumpAndSettle();
    expect(find.byType(TripSharePage), findsOneWidget);
    expect(
        find.descendant(
            of: preview, matching: find.byType(TripShareCardWidget)),
        findsOneWidget);
    expect(inPreview('東京五日遊'), findsOneWidget);
  });

  testWidgets('規劃中的旅程預設規劃版；改選回顧版時提示尚未結束並顯示達成率與狀態', (tester) async {
    await pump(tester);
    expect(find.byKey(const ValueKey('share-recap-warning')), findsNothing);
    expect(inPreview('Day 1・12/1'), findsOneWidget);
    expect(inPreview('地點 a'), findsOneWidget);
    expect(inPreview('（未安排）'), findsOneWidget, reason: 'Day 3 沒有安排');
    expect(inPreview('已到達'), findsNothing, reason: '規劃版圖片不畫狀態');
    expect(find.text('圖片只在旅後回顧版顯示到達狀態'), findsOneWidget);

    await tester.tap(find.text('旅後回顧版'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('share-recap-warning')), findsOneWidget);
    expect(inPreview('1/2 達成・50%'), findsOneWidget);
    expect(inPreview('已到達'), findsOneWidget);
    expect(inPreview('未到達'), findsOneWidget);
  });

  testWidgets('已完成的旅程預設回顧版，不顯示尚未結束的提示', (tester) async {
    repo.trips['t'] = repo.trips['t']!.copyWith(status: TripStatus.done);
    await pump(tester);
    expect(inPreview('1/2 達成・50%'), findsOneWidget);
    expect(find.byKey(const ValueKey('share-recap-warning')), findsNothing);
  });

  testWidgets('顯示花費預設關閉；開啟後卡片出現總額與分類', (tester) async {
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
    expect(inPreview('¥1,200（100%）'), findsOneWidget);
  });

  testWidgets('回顧版關閉到達狀態：卡片不畫狀態標籤', (tester) async {
    repo.trips['t'] = repo.trips['t']!.copyWith(status: TripStatus.done);
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('share-show-arrival')));
    await tester.pumpAndSettle();
    expect(inPreview('已到達'), findsNothing);
    expect(inPreview('1/2 達成・50%'), findsOneWidget);
  });

  testWidgets('分享圖片：每張卡片渲染一次，一次分享全部；不寫入資料', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('share-button')));
    await tester.pumpAndSettle();
    expect(rendered, 1);
    expect(sharedImages.single, (1, '東京五日遊'));
    expect(repo.statusWrites, isEmpty);
    expect(repo.updatedTrips, isEmpty);
  });

  testWidgets('儲存到相簿：逐張存入並提示', (tester) async {
    for (var i = 0; i < 10; i++) {
      repo.stops['x$i'] = testStop('x$i', 't', 0, order: 10 + i);
    }
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('share-save-button')));
    await tester.pumpAndSettle();
    expect(savedNames, hasLength(2));
    expect(savedNames[0], endsWith('_1'));
    expect(savedNames[1], endsWith('_2'));
    expect(find.text('已儲存 2 張圖片到相簿'), findsOneWidget);
  });

  testWidgets('分享文字（次要）：送出批次 1 的純文字版面', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('share-text-button')));
    await tester.pumpAndSettle();
    final (text, subject) = sentText.single;
    expect(subject, '東京五日遊');
    expect(text, startsWith('東京五日遊\n2026/12/01 – 2026/12/03・共 3 天'));
    expect(text, contains('1. 地點 a（日本） ✓'));
    expect(text, isNot(contains('¥')), reason: '花費預設不分享');
  });

  testWidgets('長行程：超過 6 張提示張數；左右滑動切換卡片', (tester) async {
    for (var i = 0; i < 50; i++) {
      repo.stops['x$i'] = testStop('x$i', 't', 0, order: 10 + i);
    }
    // 51 + 1 個停靠點，加上 Day 3 未安排 → 7 張
    await pump(tester);
    expect(find.text('行程較長，將產生 7 張圖片'), findsOneWidget);
    expect(inPreview('1 / 7'), findsOneWidget);

    // 向左滑 → 第二張：同一天的延續
    await tester.fling(
        find.byType(TripShareCardWidget), const Offset(-300, 0), 1000);
    await tester.pumpAndSettle();
    expect(inPreview('2 / 7'), findsOneWidget);
    expect(inPreview('Day 1・12/1（續）'), findsOneWidget);

    // 向右滑 → 回到第一張
    await tester.fling(
        find.byType(TripShareCardWidget), const Offset(300, 0), 1000);
    await tester.pumpAndSettle();
    expect(inPreview('1 / 7'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-button')));
    await tester.pumpAndSettle();
    expect(sharedImages.single.$1, 7);
  });

  testWidgets('沒有停靠點：所有分享動作停用並提示', (tester) async {
    repo.stops.clear();
    await pump(tester);
    expect(
        tester
            .widget<ThickButton>(find.byKey(const ValueKey('share-button')))
            .onPressed,
        isNull);
    expect(
        tester
            .widget<ThickButton>(
                find.byKey(const ValueKey('share-save-button')))
            .onPressed,
        isNull);
    expect(
        tester
            .widget<ThickButton>(find.byKey(const ValueKey('share-text-button')))
            .onPressed,
        isNull);
    expect(
        tester
            .widget<ThickButton>(
                find.byKey(const ValueKey('share-pdf-button')))
            .onPressed,
        isNull);
    expect(find.text('這趟旅程還沒有停靠點，無法分享'), findsOneWidget);
    expect(inPreview('（未安排）'), findsNWidgets(3));
  });

  testWidgets('分享 PDF：依目前選項產生並送出；產生中顯示進度、按鈕停用', (tester) async {
    pdfGate = Completer<void>();
    await pump(tester);
    expect(find.text('分享 PDF'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('share-pdf-button')));
    await tester.pump();
    // 產生中：顯示進度，所有動作停用
    expect(find.text('正在產生 PDF…'), findsOneWidget);
    expect(
        tester
            .widget<ThickButton>(find.byKey(const ValueKey('share-button')))
            .onPressed,
        isNull);
    expect(pdfShared, isEmpty);

    pdfGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('正在產生 PDF…'), findsNothing);
    // 規劃版、到達狀態開、花費關（資料也不含花費）
    expect(pdfMade.single, (TripShareMode.plan, true, false, false));
    expect(pdfShared.single, (3, '東京五日遊'));
    expect(repo.statusWrites, isEmpty);
  });

  testWidgets('分享 PDF：回顧版且開啟花費時，選項一併傳入', (tester) async {
    await pump(tester);
    await tester.tap(find.text('旅後回顧版'));
    await tester.tap(find.byKey(const ValueKey('share-show-expenses')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('share-pdf-button')));
    await tester.pumpAndSettle();
    expect(pdfMade.single, (TripShareMode.recap, true, true, true));
  });

  testWidgets('分享 PDF 失敗：顯示友善訊息，不顯示錯誤細節，按鈕恢復', (tester) async {
    pdfError = StateError('font parse failed');
    await pump(tester);
    await tester.tap(find.byKey(const ValueKey('share-pdf-button')));
    await tester.pumpAndSettle();
    expect(find.text('無法產生 PDF，請稍後再試'), findsOneWidget);
    expect(find.textContaining('font parse failed'), findsNothing);
    expect(pdfShared, isEmpty);
    expect(
        tester
            .widget<ThickButton>(
                find.byKey(const ValueKey('share-pdf-button')))
            .onPressed,
        isNotNull);
  });
}
