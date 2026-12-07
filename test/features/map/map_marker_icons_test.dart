// 地圖標記圖示與快取測試
//
// - 一般 / 選取兩種圖示的繪製與快取
// - 快取同時保存原生圖示、PNG 與邏輯尺寸
// - 圖釘幾何（點擊光環對準圖釘用）與圖示版面一致
// （選取狀態機、標記集合更新與點擊光環見 marker_tap_ring_test.dart）

import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:travel_mark/features/map/presentation/widgets/map_marker_icons.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';

MarkerEntity _entity(String id, {String title = '東京鐵塔', int rating = 4}) =>
    MarkerEntity(
      id: id,
      title: title,
      country: 'Japan',
      createdAt: DateTime(2024),
      latitude: 35,
      longitude: 139,
      rating: rating,
    );

Uint8List _bytes(BitmapDescriptor d) => (d as BytesMapBitmap).byteData;

Future<(int, int)> _size(BitmapDescriptor d) async {
  final codec = await ui.instantiateImageCodec(_bytes(d));
  final frame = await codec.getNextFrame();
  return (frame.image.width, frame.image.height);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('buildMarkerIcon', () {
    test('選取圖示比一般圖示大，內容也不同', () async {
      final e = _entity('a');
      final normal = await buildMarkerIcon(e, selected: false);
      final selected = await buildMarkerIcon(e, selected: true);

      final (nw, nh) = await _size(normal);
      final (sw, sh) = await _size(selected);
      expect(sw, greaterThan(nw));
      expect(sh, greaterThan(nh));
      expect(_bytes(selected), isNot(equals(_bytes(normal))));
    });

    test('低評分（紅色）與一般評分的圖示不同', () async {
      final low = await buildMarkerIcon(_entity('a', rating: 2), selected: false);
      final high = await buildMarkerIcon(_entity('a', rating: 5), selected: false);
      expect(_bytes(low), isNot(equals(_bytes(high))));
    });
  });

  group('MapMarkerIconCache', () {
    test('同一標記同一樣式只畫一次（回傳同一個物件）', () async {
      final cache = MapMarkerIconCache();
      final e = _entity('a');
      expect(cache.cached(e, selected: true), isNull);

      final first = await cache.iconFor(e, selected: true);
      final second = await cache.iconFor(e, selected: true);
      expect(identical(first, second), isTrue);
      expect(identical(cache.cached(e, selected: true), first), isTrue);
      expect(cache.cached(e, selected: false), isNull, reason: '兩種樣式分開快取');
    });

    test('標題或評分改變時重新繪製（不沿用舊標籤）', () async {
      final cache = MapMarkerIconCache();
      final before = await cache.iconFor(_entity('a', title: '舊標題'), selected: false);
      final renamed = await cache.iconFor(_entity('a', title: '新標題'), selected: false);
      final rerated = await cache.iconFor(_entity('a', title: '舊標題', rating: 1),
          selected: false);
      expect(identical(before, renamed), isFalse);
      expect(identical(before, rerated), isFalse);
    });
  });

  group('MarkerIconEntry（覆蓋層用的圖片與原生圖示一致）', () {
    test('PNG、邏輯尺寸與原生圖示來自同一次繪製；選取版是 1.3 倍', () async {
      final cache = MapMarkerIconCache();
      final e = _entity('a');
      final normal = (await cache.entryFor(e, selected: false))!;
      final selected = (await cache.entryFor(e, selected: true))!;

      // 原生圖示與覆蓋層使用完全相同的 PNG
      expect(_bytes(selected.descriptor), same(selected.png));
      // 邏輯尺寸 = PNG 像素 / 2
      final (pw, ph) = await _size(selected.descriptor);
      expect(selected.logicalSize, Size(pw / 2, ph / 2));
      // 選取版約為一般版的 1.3 倍
      expect(selected.logicalSize.height / normal.logicalSize.height,
          closeTo(kSelectedMarkerScale, 0.03));
      // 錨點 = 底部中央
      expect(selected.anchorOffset,
          Offset(selected.logicalSize.width / 2, selected.logicalSize.height));
      // 同一個 ImageProvider 物件重複使用（Flutter 圖片快取可命中）
      expect(identical((await cache.entryFor(e, selected: true))!.image,
          selected.image), isTrue);
    });
  });

  group('markerPinGeometry（光環圓心 = 圖釘中心）', () {
    for (final selected in [false, true]) {
      test('與 layoutMarkerIcon 的圖釘位置一致（${selected ? '選取' : '一般'}）', () {
        final l = layoutMarkerIcon('東京鐵塔',
            selected: selected, textColor: const Color(0xFF000000));
        final pin = markerPinGeometry(selected: selected);
        // 版面為 PNG 像素；尖端 = 圖片底部中央
        final tip = Offset(l.size.width / 2, l.size.height);
        final fromTip = (l.pinCenter - tip) / kMarkerIconPixelRatio;
        expect(pin.centerFromAnchor.dx, closeTo(fromTip.dx, 0.5));
        expect(pin.centerFromAnchor.dy, closeTo(fromTip.dy, 1e-6));
        expect(pin.radius, closeTo(l.pinRadius / kMarkerIconPixelRatio, 1e-6));
      });
    }

    test('圖釘顏色：1–2 星紅色、其餘青綠', () {
      expect(markerPinColor(_entity('a', rating: 1)), kMarkerRed);
      expect(markerPinColor(_entity('a', rating: 2)), kMarkerRed);
      expect(markerPinColor(_entity('a', rating: 3)), kMarkerTeal);
      expect(markerPinColor(_entity('a', rating: 5)), kMarkerTeal);
      // 選取中一律橙色（不分評分）
      expect(markerPinColor(_entity('a', rating: 1), selected: true),
          kMarkerOrange);
      expect(markerPinColor(_entity('a', rating: 5), selected: true),
          kMarkerOrange);
    });
  });
}
