// 地圖選點：地點搜尋測試（Google Places API (New)）
//
// - parseGooglePlacesResults：places:searchText 回應解析
// - PlaceSearchService.search：請求內容、標頭、快取、錯誤處理（以假的 HTTP client 取代網路）
// - PlaceSearchQuota：每日 / 每月次數上限與切換（太平洋時間）
// - placeNameIfStillAt：確認時地圖仍在搜尋地點附近才帶回名稱
// - PlaceSearchBar：搜尋、選取、查無結果、失敗、達上限、清除、舊結果不覆蓋新結果

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/services/place_search_service.dart';
import 'package:travel_mark/features/marker/presentation/pages/map_picker_page.dart';
import 'package:travel_mark/features/marker/presentation/widgets/place_search_bar.dart';
import 'package:travel_mark/core/widgets/loading/app_loading.dart';

const _sample = '''
{"places": [
  {"displayName": {"text": "慕嶼商行", "languageCode": "zh-TW"},
   "formattedAddress": "260宜蘭縣宜蘭市某某路1號",
   "location": {"latitude": 24.7570, "longitude": 121.7530}},
  {"displayName": {"text": ""},
   "formattedAddress": "台北101, 信義區, 臺北市",
   "location": {"latitude": 25.0339639, "longitude": 121.5644722}},
  {"displayName": {"text": "缺座標"}, "formattedAddress": "x"},
  {"displayName": {"text": ""}, "formattedAddress": "",
   "location": {"latitude": 1, "longitude": 2}}
]}
''';

const _asakusa = PlaceSearchResult(
    name: '淺草寺', address: '淺草寺, 台東區, 東京都, 日本',
    latitude: 35.7147651, longitude: 139.7966553);
const _taipei101 = PlaceSearchResult(
    name: '台北101', address: '台北101, 信義區, 臺北市, 臺灣',
    latitude: 25.0339639, longitude: 121.5644722);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('parseGooglePlacesResults', () {
    test('名稱取 displayName，空白時取地址；缺座標或無名稱略過', () {
      final r = parseGooglePlacesResults(_sample);
      expect(r.map((p) => p.name), ['慕嶼商行', '台北101, 信義區, 臺北市']);
      expect(r[0].address, '260宜蘭縣宜蘭市某某路1號');
      expect(r[0].latitude, 24.7570);
      expect(r[0].longitude, 121.7530);
    });

    test('查無結果（{}）、格式錯誤 → 空清單', () {
      expect(parseGooglePlacesResults('{}'), isEmpty);
      expect(parseGooglePlacesResults('[]'), isEmpty);
      expect(parseGooglePlacesResults('<html>'), isEmpty);
    });
  });

  group('PlaceSearchService.search', () {
    const config = GooglePlacesConfig(
        apiKey: 'test-key',
        packageName: 'com.travelmark.app',
        certSha1: 'ABCDEF');

    PlaceSearchService service(http.Client client, {PlaceSearchQuota? quota}) =>
        PlaceSearchService(
          client: client,
          loadConfig: () async => config,
          quota: quota ?? PlaceSearchQuota(),
        );

    test('送出查詢、語言、附近偏好與必要標頭；UTF-8 正確解碼', () async {
      late http.Request sent;
      final client = MockClient((req) async {
        sent = req;
        return http.Response.bytes(utf8.encode(_sample), 200);
      });
      final r = await service(client).search('  慕嶼商行 ',
          languageCode: 'zh-TW', biasLat: 24.75, biasLng: 121.75);

      expect(sent.method, 'POST');
      expect(sent.url.toString(),
          'https://places.googleapis.com/v1/places:searchText');
      expect(sent.headers['X-Goog-Api-Key'], 'test-key');
      expect(sent.headers['X-Goog-FieldMask'],
          'places.displayName,places.formattedAddress,places.location');
      expect(sent.headers['X-Android-Package'], 'com.travelmark.app');
      expect(sent.headers['X-Android-Cert'], 'ABCDEF');

      final body = jsonDecode(sent.body) as Map<String, dynamic>;
      expect(body['textQuery'], '慕嶼商行', reason: '前後空白去除');
      expect(body['languageCode'], 'zh-TW');
      expect(body['pageSize'], 6);
      expect(body['locationBias']['circle']['center'],
          {'latitude': 24.75, 'longitude': 121.75});
      expect(body['locationBias']['circle']['radius'], 50000.0);
      expect(r.first.name, '慕嶼商行');
    });

    test('空白查詢不送出請求、不計次', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });
      final s = service(client);
      expect(await s.search('  '), isEmpty);
      expect(calls, 0);
      expect((await s.quota.usage()).month, 0);
    });

    test('同一查詢在附近重複搜尋 → 使用快取，不再計次', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response.bytes(utf8.encode(_sample), 200);
      });
      final s = service(client);
      await s.search('慕嶼商行', biasLat: 24.751, biasLng: 121.751);
      await s.search('慕嶼商行 ', biasLat: 24.752, biasLng: 121.752);
      expect(calls, 1);
      expect((await s.quota.usage()).month, 1);

      // 換到遠處（約 50 公里外）就重新查詢
      await s.search('慕嶼商行', biasLat: 25.2, biasLng: 121.75);
      expect(calls, 2);
    });

    test('伺服器錯誤或網路錯誤 → PlaceSearchException', () async {
      final err403 = MockClient((_) async => http.Response('denied', 403));
      await expectLater(service(err403).search('x'),
          throwsA(isA<PlaceSearchException>()));
      final offline =
          MockClient((_) async => throw http.ClientException('offline'));
      await expectLater(service(offline).search('x'),
          throwsA(isA<PlaceSearchException>()));
    });

    test('Google 端配額用完（429）→ PlaceSearchQuotaExceeded', () async {
      final client = MockClient((_) async => http.Response('{}', 429));
      await expectLater(
          service(client).search('x'),
          throwsA(isA<PlaceSearchQuotaExceeded>()
              .having((e) => e.limit, 'limit', 0)));
    });

    test('未設定金鑰 → 失敗且不送出請求、不計次', () async {
      var calls = 0;
      final s = PlaceSearchService(
        client: MockClient((_) async {
          calls++;
          return http.Response('{}', 200);
        }),
        loadConfig: () async => const GooglePlacesConfig(apiKey: ''),
      );
      await expectLater(
          s.search('x'), throwsA(isA<PlaceSearchException>()));
      expect(calls, 0);
      expect((await s.quota.usage()).month, 0);
    });

    test('達到上限 → 不送出請求', () async {
      var calls = 0;
      final client = MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      });
      final s = service(client,
          quota: PlaceSearchQuota(dailyLimit: 2, monthlyLimit: 100));
      await s.search('a');
      await s.search('b');
      await expectLater(
          s.search('c'),
          throwsA(isA<PlaceSearchQuotaExceeded>()
              .having((e) => e.daily, 'daily', isTrue)));
      expect(calls, 2);
    });
  });

  group('PlaceSearchQuota', () {
    test('每日上限；隔天（太平洋時間）重新計算', () async {
      // 2026-12-04 10:00 UTC = 太平洋時間 12/04 02:00
      var now = DateTime.utc(2026, 12, 4, 10);
      final q = PlaceSearchQuota(
          dailyLimit: 2, monthlyLimit: 100, clock: () => now);
      await q.reserve();
      await q.reserve();
      await expectLater(q.reserve(),
          throwsA(isA<PlaceSearchQuotaExceeded>()
              .having((e) => e.daily, 'daily', isTrue)
              .having((e) => e.limit, 'limit', 2)));
      expect(await q.usage(), (month: 2, day: 2), reason: '超過上限的那次不計');

      // UTC 12/05 07:00 仍是太平洋時間 12/04 → 還是同一天
      now = DateTime.utc(2026, 12, 5, 7);
      await expectLater(
          q.reserve(), throwsA(isA<PlaceSearchQuotaExceeded>()));

      // UTC 12/05 09:00 = 太平洋時間 12/05 01:00 → 新的一天
      now = DateTime.utc(2026, 12, 5, 9);
      await q.reserve();
      expect(await q.usage(), (month: 3, day: 1));
    });

    test('每月上限；下個月重新計算', () async {
      var now = DateTime.utc(2026, 12, 4, 10);
      final q = PlaceSearchQuota(
          dailyLimit: 100, monthlyLimit: 3, clock: () => now);
      for (var i = 0; i < 3; i++) {
        now = now.add(const Duration(days: 1)); // 分散在不同天
        await q.reserve();
      }
      await expectLater(
          q.reserve(),
          throwsA(isA<PlaceSearchQuotaExceeded>()
              .having((e) => e.daily, 'daily', isFalse)
              .having((e) => e.limit, 'limit', 3)));

      now = DateTime.utc(2027, 1, 1, 9); // 太平洋時間 1/1 01:00
      await q.reserve();
      expect(await q.usage(), (month: 1, day: 1));
    });

    test('預設上限低於 Google 每月免費額度', () {
      final q = PlaceSearchQuota();
      expect(q.monthlyLimit, lessThan(5000));
      expect(q.dailyLimit * 31, lessThan(5000));
    });
  });

  group('placeNameIfStillAt', () {
    test('地圖中心仍在地點 30 公尺內 → 帶回名稱', () {
      expect(placeNameIfStillAt(_asakusa, const LatLng(35.7147651, 139.7966553)),
          '淺草寺');
      // 約 11 公尺
      expect(placeNameIfStillAt(_asakusa, const LatLng(35.7148651, 139.7966553)),
          '淺草寺');
    });

    test('拖到別處（約 110 公尺）或沒有搜尋 → 不帶回', () {
      expect(placeNameIfStillAt(_asakusa, const LatLng(35.7157651, 139.7966553)),
          isNull);
      expect(placeNameIfStillAt(null, const LatLng(0, 0)), isNull);
    });
  });

  group('PlaceSearchBar', () {
    late List<String> queries;
    late List<PlaceSearchResult> selected;

    setUp(() {
      queries = [];
      selected = [];
    });

    Future<void> pump(WidgetTester tester, PlaceSearchFn search) =>
        tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Padding(
              padding: const EdgeInsets.all(12),
              child: PlaceSearchBar(search: search, onSelected: selected.add),
            ),
          ),
        ));

    Future<void> submit(WidgetTester tester, String text) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
    }

    testWidgets('按下搜尋才查詢；列出結果；點選後收起清單並回傳地點', (tester) async {
      await pump(tester, (q) async {
        queries.add(q);
        return [_asakusa, _taipei101];
      });
      await tester.enterText(find.byType(TextField), '淺草');
      await tester.pump();
      expect(queries, isEmpty, reason: '輸入時不查詢');

      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      expect(queries, ['淺草']);
      expect(find.text('淺草寺'), findsOneWidget);
      expect(find.text('台北101'), findsOneWidget);

      await tester.tap(find.text('台北101'));
      await tester.pumpAndSettle();
      expect(selected.single.name, '台北101');
      expect(find.byType(ListTile), findsNothing, reason: '選取後收起清單');
      expect(find.widgetWithText(TextField, '台北101'), findsOneWidget,
          reason: '輸入框顯示選到的名稱');
    });

    testWidgets('查無結果 / 搜尋失敗顯示訊息', (tester) async {
      await pump(tester, (q) async =>
          q == 'fail' ? throw const PlaceSearchException('x') : const []);
      await submit(tester, 'nothing');
      await tester.pumpAndSettle();
      expect(find.text('找不到符合的地點'), findsOneWidget);

      await submit(tester, 'fail');
      await tester.pumpAndSettle();
      expect(find.text('搜尋失敗，請確認網路連線後再試'), findsOneWidget);
    });

    testWidgets('達到次數上限顯示對應提示', (tester) async {
      await pump(tester, (q) async => throw switch (q) {
            'day' => const PlaceSearchQuotaExceeded(daily: true, limit: 150),
            'month' =>
              const PlaceSearchQuotaExceeded(daily: false, limit: 4000),
            _ => const PlaceSearchQuotaExceeded(daily: true, limit: 0),
          });
      await submit(tester, 'day');
      await tester.pumpAndSettle();
      expect(find.text('今日搜尋次數已達上限（150 次），請明天再試'), findsOneWidget);

      await submit(tester, 'month');
      await tester.pumpAndSettle();
      expect(find.text('本月搜尋次數已達上限（4000 次），下個月恢復'), findsOneWidget);

      await submit(tester, 'google');
      await tester.pumpAndSettle();
      expect(find.text('今日搜尋額度已用完，請明天再試'), findsOneWidget);
    });

    testWidgets('搜尋中顯示讀取圖示；清除按鈕清空輸入與結果', (tester) async {
      final pending = Completer<List<PlaceSearchResult>>();
      await pump(tester, (_) => pending.future);
      await submit(tester, '淺草');
      expect(find.byType(AppSpinner), findsOneWidget);
      pending.complete([_asakusa]);
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsOneWidget);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(find.byType(ListTile), findsNothing);
      expect(tester.widget<TextField>(find.byType(TextField)).controller!.text,
          isEmpty);
    });

    testWidgets('較早的搜尋晚回來時不覆蓋較新的結果', (tester) async {
      final slow = Completer<List<PlaceSearchResult>>();
      await pump(tester, (q) => q == 'old' ? slow.future : Future.value([_taipei101]));
      await submit(tester, 'old');
      await submit(tester, 'new');
      await tester.pumpAndSettle();
      slow.complete([_asakusa]);
      await tester.pumpAndSettle();
      expect(find.text('台北101'), findsOneWidget);
      expect(find.text('淺草寺'), findsNothing);
    });
  });
}
