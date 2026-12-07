// 地圖標記點擊光環測試
//
// - 座標換算：實體像素 → 邏輯像素（不同 pixel ratio）、光環圓心對準圖釘
// - 光環外觀：由圖釘邊緣向外擴散、淡出到完全透明
// - 狀態機：各種點擊順序下每次點擊原生更新 ≤ 1，原生標記從不隱藏
// - applyMarkerSelection：只替換變動的標記
// - 覆蓋層：動畫期間標記集合不變、父層不重建；播完自行消失；可中斷；卸載安全
//
// 原生地圖無法在測試中顯示，光環的位置與觀感需在實機確認。

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:travel_mark/features/map/presentation/widgets/map_marker_icons.dart';
import 'package:travel_mark/features/map/presentation/widgets/marker_tap_ring.dart';

/// 模擬原生端：記錄每次送出的變更與每個標記目前是否為選取樣式
class _NativeSim {
  final selected = <String, bool>{};
  final updates = <Map<String, bool>>[];

  void apply(MarkerTapResult r) {
    if (!r.needsNativeUpdate) return;
    updates.add(Map.of(r.patch));
    selected.addAll(r.patch);
  }

  int get selectedCount => selected.values.where((v) => v).length;
}

void main() {
  // ══════════════════════════════════════════════════════════════════════════
  // 座標與幾何
  // ══════════════════════════════════════════════════════════════════════════

  group('screenCoordinateToLogical', () {
    for (final ratio in [1.0, 2.0, 2.625, 3.0, 3.5]) {
      test('Android 實體像素 ÷ devicePixelRatio（$ratio）', () {
        final p = screenCoordinateToLogical(
          ScreenCoordinate(x: (300 * ratio).round(), y: (500 * ratio).round()),
          devicePixelRatio: ratio,
          isPhysicalPixels: true,
        )!;
        expect(p.dx, closeTo(300, 0.5));
        expect(p.dy, closeTo(500, 0.5));
      });
    }

    test('iOS / Web 已是邏輯點：不再除以 pixel ratio', () {
      final p = screenCoordinateToLogical(const ScreenCoordinate(x: 120, y: 80),
          devicePixelRatio: 3, isPhysicalPixels: false);
      expect(p, const Offset(120, 80));
    });

    test('(0, 0) 或無效 pixel ratio 視為失敗', () {
      expect(
          screenCoordinateToLogical(const ScreenCoordinate(x: 0, y: 0),
              devicePixelRatio: 2.625, isPhysicalPixels: true),
          isNull);
      expect(
          screenCoordinateToLogical(const ScreenCoordinate(x: 10, y: 10),
              devicePixelRatio: 0, isPhysicalPixels: true),
          isNull);
    });
  });

  group('isAtMapCenter（點擊後是否需要移動鏡頭）', () {
    const map = Size(400, 700);
    test('正中央（容差 2dp 內）→ 不移動鏡頭、直接播光環', () {
      expect(isAtMapCenter(const Offset(200, 350), map), isTrue);
      expect(isAtMapCenter(const Offset(201.5, 349), map), isTrue);
    });
    test('偏離中央 → 先移動鏡頭，停止後再播光環', () {
      expect(isAtMapCenter(const Offset(205, 350), map), isFalse);
      expect(isAtMapCenter(const Offset(30, 600), map), isFalse);
    });
  });

  group('ringGeometryForAnchor', () {
    test('圓心 = 尖端往上（尾端 + 圖釘半徑）× 1.3；起始半徑在選取圖釘之外', () {
      final g = ringGeometryForAnchor(const Offset(200, 400));
      const up = (kMarkerTailHeight + kMarkerPinRadius) * kSelectedMarkerScale;
      expect(g.center.dx, 200);
      expect(g.center.dy, closeTo(400 - up, 1e-9));
      expect(g.startRadius,
          greaterThan(kMarkerPinRadius * kSelectedMarkerScale));
      expect(g.endRadius - g.startRadius, kMarkerRingSpread);
    });

    test('覆蓋層範圍以圓心為中心，容納最大光環', () {
      final g = ringGeometryForAnchor(const Offset(150, 300));
      expect(g.bounds.center, g.center);
      expect(g.bounds.width / 2, greaterThanOrEqualTo(g.endRadius));
    });

    test('換算 + 對齊（Pixel 8a，pixel ratio 2.625）', () {
      final point = screenCoordinateToLogical(
          const ScreenCoordinate(x: 525, y: 1050),
          devicePixelRatio: 2.625,
          isPhysicalPixels: true)!;
      expect(point, const Offset(200, 400));
      final g = ringGeometryForAnchor(point);
      expect(g.center.dx, 200);
    });
  });

  group('ringFrameAt', () {
    final g = ringGeometryForAnchor(const Offset(100, 100));

    test('開始：在圖釘邊緣、最不透明、最粗；結束：最外圈、完全透明', () {
      final start = ringFrameAt(0, g);
      expect(start.radius, g.startRadius);
      expect(start.opacity, kMarkerRingStartOpacity);
      expect(start.stroke, kMarkerRingStartStroke);

      final end = ringFrameAt(1, g);
      expect(end.radius, closeTo(g.endRadius, 1e-9));
      expect(end.opacity, 0);
      expect(end.stroke, kMarkerRingEndStroke);
    });

    test('半徑單調擴散、不透明度單調遞減', () {
      var lastR = 0.0, lastO = 1.0;
      for (var i = 0; i <= 50; i++) {
        final f = ringFrameAt(i / 50, g);
        expect(f.radius, greaterThanOrEqualTo(lastR));
        expect(f.opacity, lessThanOrEqualTo(lastO));
        lastR = f.radius;
        lastO = f.opacity;
      }
      expect(kMarkerRingDuration, const Duration(milliseconds: 600));
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 狀態機
  // ══════════════════════════════════════════════════════════════════════════

  group('MarkerTapMachine', () {
    late MarkerTapMachine m;
    late _NativeSim native;

    /// 送出一次點擊並檢查：原生更新 ≤ 1、任何時刻最多一個選取樣式
    void tap(String id, {bool canAnimate = true}) {
      final before = native.updates.length;
      native.apply(m.tap(id, canAnimate: canAnimate));
      expect(native.updates.length - before, lessThanOrEqualTo(1));
      expect(native.selectedCount, lessThanOrEqualTo(1));
    }

    setUp(() {
      m = MarkerTapMachine();
      native = _NativeSim();
    });

    test('點擊 A：一次更新直接換成選取，並播放光環', () {
      final r = m.tap('A', canAnimate: true);
      expect(r.patch, {'A': true});
      expect(r.startRing, isTrue);
      native.apply(r);
      expect(native.updates, hasLength(1));
    });

    test('點擊 A → 點擊 B：A 還原、B 選取在同一次更新', () {
      tap('A');
      final r = m.tap('B', canAnimate: true);
      expect(r.patch, {'A': false, 'B': true});
      native.apply(r);
      expect(native.updates, hasLength(2));
      expect(native.selected, {'A': false, 'B': true});
    });

    test('快速連點三次：共三次更新，最後只有 C 為選取', () {
      for (final id in ['A', 'B', 'C']) {
        tap(id);
      }
      expect(native.updates, hasLength(3));
      expect(native.selected, {'A': false, 'B': false, 'C': true});
    });

    test('點擊空白處：還原為一般並移除光環；沒有選取時不更新', () {
      tap('A');
      final r = m.clear();
      expect(r.patch, {'A': false});
      expect(r.stopRing, isTrue);
      native.apply(r);
      expect(native.selectedCount, 0);
      expect(m.selectedId, isNull);
      expect(m.clear().needsNativeUpdate, isFalse);
    });

    test('點擊已選取的標記：不重播、不更新', () {
      tap('A');
      final r = m.tap('A', canAnimate: true);
      expect(r.needsNativeUpdate, isFalse);
      expect(r.startRing, isFalse);
    });

    test('取不到螢幕座標：直接選取、不播光環，並停掉上一個光環', () {
      tap('A');
      final r = m.tap('B', canAnimate: false);
      expect(r.patch, {'A': false, 'B': true});
      expect(r.startRing, isFalse);
      expect(r.stopRing, isTrue);
    });

    test('isSelected 與狀態一致（重建標記集合時使用）', () {
      m.tap('A', canAnimate: true);
      expect(m.isSelected('A'), isTrue);
      expect(m.isSelected('B'), isFalse);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // applyMarkerSelection
  // ══════════════════════════════════════════════════════════════════════════

  group('applyMarkerSelection', () {
    final normal = BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue);
    final selectedIcon =
        BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueRed);
    BitmapDescriptor iconOf(String id, {required bool selected}) =>
        selected ? selectedIcon : normal;

    Map<String, Marker> markers() => {
          for (final id in ['a', 'b', 'c'])
            id: Marker(
              markerId: MarkerId(id),
              position: const LatLng(35, 139),
              icon: normal,
              anchor: kMapMarkerAnchor,
            ),
        };

    test('只換圖示（alpha 維持 1、anchor 不變）；其他標記維持原物件', () {
      final before = markers();
      final after = applyMarkerSelection(before, {'a': true}, iconOf: iconOf);
      expect(after['a']!.icon, selectedIcon);
      expect(after['a']!.alpha, 1.0, reason: '原生標記從不隱藏');
      expect(after['a']!.anchor, kMapMarkerAnchor);
      expect(identical(after['b'], before['b']), isTrue);
      expect(identical(after['c'], before['c']), isTrue);

      final back = applyMarkerSelection(after, {'a': false}, iconOf: iconOf);
      expect(back['a']!.icon, normal);
    });

    test('選取中的標記在最上層（zIndex 高於其他標記），還原後回到一般層級', () {
      final before = markers();
      final after = applyMarkerSelection(before, {'b': true}, iconOf: iconOf);
      expect(after['b']!.zIndexInt, greaterThan(after['a']!.zIndexInt));
      expect(after['b']!.zIndexInt, greaterThan(after['c']!.zIndexInt));

      // 換選 c：b 回到一般層級、c 成為最上層（同一次更新）
      final next =
          applyMarkerSelection(after, {'b': false, 'c': true}, iconOf: iconOf);
      expect(next['b']!.zIndexInt, markerZIndex(selected: false));
      expect(next['c']!.zIndexInt, markerZIndex(selected: true));
      expect(next['c']!.zIndexInt, greaterThan(next['a']!.zIndexInt));
    });

    test('空 patch 回傳同一個 Map；不存在的 id 略過', () {
      final before = markers();
      expect(
          identical(applyMarkerSelection(before, {}, iconOf: iconOf), before),
          isTrue);
      final after =
          applyMarkerSelection(before, {'gone': true}, iconOf: iconOf);
      expect(after.keys, before.keys);
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 覆蓋層
  // ══════════════════════════════════════════════════════════════════════════

  group('MarkerTapRingOverlay', () {
    late ValueNotifier<MarkerRingRequest?> request;
    late int hostBuilds;
    late Map<String, Marker> markerSet;

    setUp(() {
      request = ValueNotifier(null);
      hostBuilds = 0;
      markerSet = {
        'a': const Marker(markerId: MarkerId('a'), position: LatLng(0, 0)),
      };
    });

    /// 模擬 MapPage：記錄自己的 build 次數；動畫期間不應再被重建
    Widget host() => Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(builder: (_) {
            hostBuilds++;
            return Stack(children: [
              const SizedBox.expand(),
              MarkerTapRingOverlay(request: request),
            ]);
          }),
        );

    MarkerRingRequest req(int token) => MarkerRingRequest(
          token: token,
          geometry: ringGeometryForAnchor(const Offset(200, 400)),
          color: kMarkerOrange,
        );

    Finder ring() => find.descendant(
        of: find.byType(MarkerTapRingOverlay),
        matching: find.byType(CustomPaint));

    testWidgets('動畫期間：標記集合不變、父層不重建；播完自行消失', (tester) async {
      await tester.pumpWidget(host());
      final buildsBefore = hostBuilds;
      final markersBefore = markerSet;

      request.value = req(1);
      await tester.pump();
      expect(ring(), findsOneWidget);

      for (var ms = 0; ms < 576; ms += 16) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(identical(markerSet, markersBefore), isTrue);
        expect(hostBuilds, buildsBefore, reason: '父層（MapPage）不重建');
        expect(ring(), findsOneWidget);
      }

      await tester.pump(const Duration(milliseconds: 40));
      expect(ring(), findsNothing, reason: '播放一次後消失');
      expect(hostBuilds, buildsBefore);
    });

    testWidgets('位置：覆蓋層以圖釘中心為中心', (tester) async {
      await tester.pumpWidget(host());
      request.value = req(1);
      await tester.pump();
      final g = req(1).geometry;
      final rect = tester.getRect(ring());
      expect(rect.center.dx, closeTo(g.center.dx, 0.01));
      expect(rect.center.dy, closeTo(g.center.dy, 0.01));
    });

    testWidgets('中斷（請求清除，例如拖曳地圖）：立即移除', (tester) async {
      await tester.pumpWidget(host());
      request.value = req(1);
      await tester.pump(const Duration(milliseconds: 100));
      request.value = null;
      await tester.pump();
      expect(ring(), findsNothing);
    });

    testWidgets('新請求取代舊請求：從頭播放，任何時刻只有一個光環', (tester) async {
      await tester.pumpWidget(host());
      request.value = req(1);
      await tester.pump(const Duration(milliseconds: 400));
      request.value = req(2);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(ring(), findsOneWidget, reason: '第二個光環從頭播放，尚未結束');
      await tester.pump(const Duration(milliseconds: 250));
      expect(ring(), findsNothing);
    });

    testWidgets('動畫中卸載：不拋例外', (tester) async {
      await tester.pumpWidget(host());
      request.value = req(1);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(milliseconds: 700));
      expect(tester.takeException(), isNull);
    });
  });
}
