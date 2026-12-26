// 1.9.0 階段 D：地圖標記樣式
//
// - MapMarkerStyle：缺值／不認得＝standard；舊版備份沒有設定＝standard
// - 設定持久化（SharedPreferences `map_marker_style`），重開後保留
// - 備份 manifest 的 settings 讀取：有／沒有／損壞
// - 座標換算：中心點在畫面中央、經度跨 ±180° 取最近的一份、縮放一級距離加倍
// - 可視範圍與叢集：≤ 60 全部單獨呈現、超過才依方格合併、選取中不併入、畫面外略過
// - 疊加圖層：針尖對準座標、點擊回呼、叢集點擊、減少動態效果不跑動畫、載入中剪影
// - 設定頁三張選項卡、地圖資訊面板

import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/theme/app_theme.dart';
import 'package:travel_mark/features/backup/data/restore/backup_restorer.dart';
import 'package:travel_mark/features/map/domain/map_marker_style.dart';
import 'package:travel_mark/features/map/presentation/providers/map_marker_style_provider.dart';
import 'package:travel_mark/features/map/presentation/widgets/marker_info_panel.dart';
import 'package:travel_mark/features/map/presentation/widgets/overlay/map_projection.dart';
import 'package:travel_mark/features/map/presentation/widgets/overlay/marker_overlay_layer.dart';
import 'package:travel_mark/features/map/presentation/widgets/overlay/overlay_clustering.dart';
import 'package:travel_mark/features/map/presentation/widgets/overlay/overlay_markers.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/settings/presentation/widgets/map_marker_style_selector.dart';

MarkerEntity _marker(String id, double lat, double lng,
        {String title = '淺草寺', String note = ''}) =>
    MarkerEntity(
      id: id,
      title: title,
      country: 'Japan',
      createdAt: DateTime(2026, 12, 25),
      latitude: lat,
      longitude: lng,
      rating: 4,
      category: 'culture',
      note: note,
    );

Widget _app(Widget child, {bool reduceMotion = false}) => ProviderScope(
      child: MaterialApp(
        theme: AppTheme.light,
        locale: const Locale('zh', 'TW'),
        supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: MediaQuery(
          data: MediaQueryData(
              size: const Size(400, 800), disableAnimations: reduceMotion),
          child: Scaffold(body: child),
        ),
      ),
    );

const _vpSize = Size(400, 700);
MapViewport _vp({double lat = 35, double lng = 139, double zoom = 10}) =>
    MapViewport(latitude: lat, longitude: lng, zoom: zoom, size: _vpSize);

void main() {
  group('MapMarkerStyle', () {
    test('缺值或不認得＝standard', () {
      expect(MapMarkerStyle.fromStorage(null), MapMarkerStyle.standard);
      expect(MapMarkerStyle.fromStorage('???'), MapMarkerStyle.standard);
      expect(MapMarkerStyle.fromStorage('pin'), MapMarkerStyle.pin);
      expect(MapMarkerStyle.fromStorage('scroll'), MapMarkerStyle.scroll);
      expect(MapMarkerStyle.standard.usesOverlay, isFalse);
      expect(MapMarkerStyle.pin.usesOverlay, isTrue);
    });

    test('舊版備份（沒有 settings）還原為 standard；新版依備份', () {
      expect(restoredMapMarkerStyle(const {}), MapMarkerStyle.standard);
      expect(restoredMapMarkerStyle(const {'map_marker_style': 'scroll'}),
          MapMarkerStyle.scroll);
      expect(restoredMapMarkerStyle(const {'map_marker_style': 3}),
          MapMarkerStyle.standard);
    });

    test('設定持久化，重開（新的 Provider）後保留', () async {
      SharedPreferences.setMockInitialValues({});
      final c1 = ProviderContainer();
      expect(await c1.read(mapMarkerStyleProvider.future),
          MapMarkerStyle.standard);
      await c1.read(mapMarkerStyleProvider.notifier).set(MapMarkerStyle.pin);
      c1.dispose();

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('map_marker_style'), 'pin');

      final c2 = ProviderContainer();
      expect(await c2.read(mapMarkerStyleProvider.future), MapMarkerStyle.pin);
      c2.dispose();
    });
  });

  group('備份 manifest 的 settings', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('manifest_'));
    tearDown(() => dir.deleteSync(recursive: true));

    Future<Map<String, Object?>> read(String content) async {
      final f = File(p.join(dir.path, 'manifest.json'))
        ..writeAsStringSync(content);
      return BackupRestorer.readManifestSettings(f.path);
    }

    test('新版：讀出 settings', () async {
      expect(
        await read(jsonEncode({
          'schemaVersion': 5,
          'settings': {'map_marker_style': 'scroll'},
        })),
        {'map_marker_style': 'scroll'},
      );
    });

    test('舊版沒有 settings、或檔案損壞：回傳空，不影響還原', () async {
      expect(await read(jsonEncode({'schemaVersion': 4})), isEmpty);
      expect(await read('{ 這不是 JSON'), isEmpty);
    });
  });

  group('座標換算', () {
    test('鏡頭中心在畫面正中央', () {
      final vp = _vp();
      final c = vp.project(35, 139);
      expect(c.dx, closeTo(200, 1e-6));
      expect(c.dy, closeTo(350, 1e-6));
    });

    test('縮放每加一級，距離中心的像素加倍；東邊在右、北邊在上', () {
      final a = _vp(zoom: 10).project(35.01, 139.01) - const Offset(200, 350);
      final b = _vp(zoom: 11).project(35.01, 139.01) - const Offset(200, 350);
      expect(b.dx, closeTo(a.dx * 2, 1e-6));
      expect(b.dy, closeTo(a.dy * 2, 1e-6));
      expect(a.dx, greaterThan(0));
      expect(a.dy, lessThan(0));
    });

    test('經度 1° 在縮放 0 為 256/360 dp', () {
      final vp = _vp(lat: 0, lng: 0, zoom: 0);
      expect(vp.project(0, 1).dx - 200, closeTo(256 / 360, 1e-9));
    });

    test('跨越 ±180° 時取最近的一份世界', () {
      final vp = _vp(lat: 0, lng: 179.9, zoom: 5);
      final east = vp.project(0, -179.9); // 只差 0.2°，應在中心右邊一點
      expect(east.dx, greaterThan(200));
      expect(east.dx - 200, lessThan(50));
    });
  });

  group('可視範圍與叢集', () {
    List<OverlayPoint> grid(int n, {double spread = 0.0004}) => [
          for (var i = 0; i < n; i++)
            OverlayPoint(
                'p$i', 35 + (i ~/ 10) * spread, 139 + (i % 10) * spread),
        ];

    test('60 個以內全部單獨呈現', () {
      final items = layoutOverlay(grid(60), _vp(zoom: 14));
      expect(items, hasLength(60));
      expect(items.every((i) => i is OverlaySingle), isTrue);
    });

    test('超過 60 個才依 64dp 方格合併，總數不變', () {
      final items = layoutOverlay(grid(100), _vp(zoom: 14));
      expect(items.whereType<OverlayCluster>(), isNotEmpty);
      final total =
          items.fold<int>(0, (s, i) => s + (i is OverlayCluster ? i.count : 1));
      expect(total, 100);
    });

    test('選取中的標記不會被併進叢集', () {
      final items = layoutOverlay(grid(100), _vp(zoom: 14), selectedId: 'p55');
      expect(
          items.whereType<OverlaySingle>().map((s) => s.id), contains('p55'));
      for (final c in items.whereType<OverlayCluster>()) {
        expect(c.ids, isNot(contains('p55')));
      }
    });

    test('畫面外（含外擴範圍之外）的標記略過', () {
      final items = layoutOverlay(
        [const OverlayPoint('near', 35, 139), const OverlayPoint('far', 0, 0)],
        _vp(zoom: 10),
      );
      expect(items.map((i) => i.key), ['m:near']);
    });

    test('平移不改變分組（方格以世界座標對齊）', () {
      final pts = grid(100);
      final a = layoutOverlay(pts, _vp(zoom: 14));
      final b = layoutOverlay(pts, _vp(zoom: 14, lng: 139.0003));
      Set<String> keys(List<OverlayItem> l) => {
            for (final c in l.whereType<OverlayCluster>()) c.key,
          };
      expect(keys(b), keys(a));
    });
  });

  group('MarkerOverlayLayer', () {
    Widget layer({
      required ValueNotifier<MapViewport?> vp,
      List<MarkerEntity>? markers,
      MapMarkerStyle style = MapMarkerStyle.pin,
      String? selectedId,
      bool loading = false,
      void Function(MarkerEntity)? onTap,
      void Function(List<MarkerEntity>)? onCluster,
    }) =>
        SizedBox.fromSize(
          size: _vpSize,
          child: MarkerOverlayLayer(
            style: style,
            markers: markers ?? [_marker('a', 35, 139)],
            viewport: vp,
            selectedId: selectedId,
            loading: loading,
            onMarkerTap: onTap ?? (_) {},
            onClusterTap: onCluster ?? (_) {},
          ),
        );

    testWidgets('圖釘針尖對準座標；點擊回呼', (tester) async {
      final vp = ValueNotifier<MapViewport?>(_vp());
      MarkerEntity? tapped;
      await tester.pumpWidget(
          _app(layer(vp: vp, onTap: (m) => tapped = m), reduceMotion: true));
      await tester.pump();

      final pin = find.byType(PinMarker);
      expect(pin, findsOneWidget);
      // 方塊左上角＋錨點＝座標投影位置（畫面中央）
      final topLeft = tester.getTopLeft(pin);
      final layerTopLeft = tester.getTopLeft(find.byType(MarkerOverlayLayer));
      expect(
          topLeft + pinGeometry.anchor - layerTopLeft, const Offset(200, 350));

      await tester.tap(find.text('淺草寺'));
      expect(tapped?.id, 'a');
    });

    testWidgets('鏡頭移動後位置跟著更新', (tester) async {
      final vp = ValueNotifier<MapViewport?>(_vp());
      await tester.pumpWidget(_app(layer(vp: vp), reduceMotion: true));
      await tester.pump();
      final before = tester.getTopLeft(find.byType(PinMarker));

      vp.value = _vp(lng: 139.01); // 鏡頭往東 → 標記往左
      await tester.pump();
      final after = tester.getTopLeft(find.byType(PinMarker));
      expect(after.dx, lessThan(before.dx));
      expect(after.dy, closeTo(before.dy, 1e-6));
    });

    testWidgets('卷軸樣式：紅點對準座標', (tester) async {
      final vp = ValueNotifier<MapViewport?>(_vp());
      await tester.pumpWidget(_app(layer(vp: vp, style: MapMarkerStyle.scroll),
          reduceMotion: true));
      await tester.pump();
      final topLeft = tester.getTopLeft(find.byType(ScrollMarker));
      final layerTopLeft = tester.getTopLeft(find.byType(MarkerOverlayLayer));
      expect(topLeft + scrollGeometry.anchor - layerTopLeft,
          const Offset(200, 350));
    });

    testWidgets('超過 60 個出現叢集徽章，點擊回傳成員', (tester) async {
      final vp = ValueNotifier<MapViewport?>(_vp(zoom: 14));
      final markers = [
        for (var i = 0; i < 100; i++)
          _marker('m$i', 35 + (i ~/ 10) * 0.0004, 139 + (i % 10) * 0.0004),
      ];
      List<MarkerEntity>? members;
      await tester.pumpWidget(_app(
        layer(vp: vp, markers: markers, onCluster: (m) => members = m),
        reduceMotion: true,
      ));
      await tester.pump();
      final badges = find.byType(ClusterBadge);
      expect(badges, findsWidgets);
      await tester.tap(badges.first);
      expect(members, isNotNull);
      expect(members!.length, greaterThanOrEqualTo(2));
    });

    testWidgets('減少動態效果：沒有任何動畫在跑（含選取與卷軸浮動）', (tester) async {
      final vp = ValueNotifier<MapViewport?>(_vp());
      await tester.pumpWidget(_app(
        layer(vp: vp, style: MapMarkerStyle.scroll, selectedId: 'a'),
        reduceMotion: true,
      ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byType(ScrollMarker), findsOneWidget);
    });

    testWidgets('開場落下動畫播完後停止，不會一直重畫', (tester) async {
      final vp = ValueNotifier<MapViewport?>(_vp());
      await tester.pumpWidget(_app(layer(vp: vp)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue, reason: '正在落下');
      // 播完（1 顆：700ms）後 Ticker 停止
      await tester.pump(const Duration(milliseconds: 800));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('載入中且還沒有標記：顯示灰色剪影', (tester) async {
      final vp = ValueNotifier<MapViewport?>(_vp());
      await tester.pumpWidget(_app(
        layer(vp: vp, markers: const [], loading: true),
        reduceMotion: true,
      ));
      await tester.pump();
      expect(find.byType(GhostPin), findsNWidgets(5));
    });
  });

  testWidgets('設定頁：點「圖釘」選項卡會選取並儲存', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_app(const Padding(
      padding: EdgeInsets.all(16),
      child: MapMarkerStyleSelector(),
    )));
    await tester.pumpAndSettle();
    expect(find.text('標準（預設）'), findsOneWidget);
    expect(find.text('圖釘'), findsOneWidget);
    expect(find.text('橫向卷軸'), findsOneWidget);

    await tester.tap(find.byKey(const Key('marker-style-pin')));
    await tester.pumpAndSettle();
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('map_marker_style'), 'pin');
  });

  testWidgets('地圖資訊面板：名稱、國家・種類・日期、心得、按鈕', (tester) async {
    var opened = 0;
    await tester.pumpWidget(_app(Align(
      alignment: Alignment.bottomCenter,
      child: MarkerInfoPanel(
        entity: _marker('a', 35, 139, note: '雷門的大燈籠很壯觀。'),
        onNavigate: () => opened++,
        onClose: () {},
      ),
    )));
    await tester.pump();
    expect(find.text('淺草寺'), findsOneWidget);
    expect(find.text('日本・文化・2026/12/25'), findsOneWidget);
    expect(find.text('雷門的大燈籠很壯觀。'), findsOneWidget);
    await tester.tap(find.byKey(const Key('marker-info-detail')));
    expect(opened, 1);
    expect(find.byKey(const Key('marker-info-share')), findsOneWidget);
  });
}
