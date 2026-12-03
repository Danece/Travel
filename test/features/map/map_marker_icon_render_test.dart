// 地圖標記圖示的像素級測試
//
// 1. 文字水平置中：文字像素到標籤左右邊界的距離差 ≤ 1px（一般與選取、各種標題）
// 2. 外輪廓連續：標籤與尖角接縫、圖釘周圍不應出現多餘的白線
// 3. 選取樣式 = 一般樣式等比例放大 1.3 倍（同造型）
// 4. 輸出「高美濕地」「清水休息站」的一般 / 選取樣式 PNG 供肉眼確認
//
// 字型：本機有 Noto Sans TC（與 Android 預設 Noto Sans CJK 同家族）時使用它，
// 讓 PNG 接近實機效果；沒有時退回測試預設字型（每個字為方塊），仍可驗證置中。

import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:travel_mark/features/map/presentation/widgets/map_marker_icons.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';

const _fontCandidates = [
  r'C:\Windows\Fonts\NotoSansTC-VF.ttf',
  '/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc',
  '/System/Library/Fonts/PingFang.ttc',
];

/// PNG 輸出資料夾（在 build/ 底下，不會進版控）
final _outputDir = Directory(p.join('build', 'test_output', 'map_marker_icons'));

MarkerEntity _entity(String title, {int rating = 4}) => MarkerEntity(
      id: 'id-$title',
      title: title,
      country: 'Taiwan',
      createdAt: DateTime(2024),
      latitude: 24.3,
      longitude: 120.5,
      rating: rating,
    );

/// 解碼後的 RGBA 像素
class _Pixels {
  _Pixels(this.width, this.height, this.rgba);
  final int width;
  final int height;
  final Uint8List rgba;

  Color at(int x, int y) {
    final i = (y * width + x) * 4;
    return Color.fromARGB(rgba[i + 3], rgba[i], rgba[i + 1], rgba[i + 2]);
  }
}

Future<_Pixels> _decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
  return _Pixels(image.width, image.height, data!.buffer.asUint8List());
}

/// 兩色 RGB 差距（0–765）
int _distance(Color a, Color b) =>
    ((a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs()) * 255 ~/ 1;

bool _isWhitish(Color c) => c.a > 0.5 && c.r > 0.85 && c.g > 0.85 && c.b > 0.85;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  String? fontFamily;

  setUpAll(() async {
    for (final path in _fontCandidates) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final loader = FontLoader('MarkerTestCJK')
        ..addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
      await loader.load();
      fontFamily = 'MarkerTestCJK';
      break;
    }
  });

  const titles = {
    '單字': '高',
    '六字': '高美濕地夕陽',
    '十二字（上限）': '高美濕地清水休息站大甲鎮',
    '超過上限（截斷＋…）': '高美濕地清水休息站大甲鎮外',
    '全形英數混排': 'ＡＢＣ高美ｄｅｆ１２３',
    '中英半形混排': 'Tokyo東京Tower',
    '日文': 'すし処',
  };

  for (final selected in [false, true]) {
    final style = selected ? '選取' : '一般';

    group('$style樣式：文字水平置中', () {
      titles.forEach((label, title) {
        test('$label「$title」：左右距離差 ≤ 1px', () async {
          final png = await renderMarkerIconPng(_entity(title),
              selected: selected, fontFamily: fontFamily);
          final px = await _decode(png);
          final textColor = selected ? Colors.white : const Color(0xFF1A1A1A);
          final l = layoutMarkerIcon(title,
              selected: selected, textColor: textColor, fontFamily: fontFamily);

          final fill = selected ? kMarkerOrange : Colors.white;
          final padH = 10.0 * 2 * (selected ? kSelectedMarkerScale : 1.0);

          // 掃描範圍：文字行的高度範圍內；左右避開圓角與描邊（內距的 3/4 以內不會有邊框）
          final top = (l.labelRect.center.dy - l.textInkHeight / 2).floor();
          final bottom = (l.labelRect.center.dy + l.textInkHeight / 2).ceil();
          final xFrom = (l.labelRect.left + padH * 0.75).ceil();
          final xTo = (l.labelRect.right - padH * 0.75).floor();

          int? inkLeft;
          int? inkRight;
          for (var y = top; y <= bottom; y++) {
            for (var x = xFrom; x <= xTo; x++) {
              if (_distance(px.at(x, y), fill) > 120) {
                inkLeft = inkLeft == null || x < inkLeft ? x : inkLeft;
                inkRight = inkRight == null || x > inkRight ? x : inkRight;
              }
            }
          }
          expect(inkLeft, isNotNull, reason: '標籤內應有文字像素');

          final leftGap = inkLeft! - l.labelRect.left;
          final rightGap = l.labelRect.right - (inkRight! + 1);
          expect((leftGap - rightGap).abs(), lessThanOrEqualTo(1.0),
              reason: '左距 ${leftGap.toStringAsFixed(2)}、右距 ${rightGap.toStringAsFixed(2)}');
        });
      });
    });

    group('$style樣式：外輪廓連續，沒有多餘白線', () {
      test('標籤與尖角接縫往下到圖釘白點之前，中線上沒有白色像素', () async {
        final png = await renderMarkerIconPng(_entity('高美濕地'),
            selected: selected, fontFamily: fontFamily);
        final px = await _decode(png);
        final l = layoutMarkerIcon('高美濕地',
            selected: selected, textColor: Colors.white, fontFamily: fontFamily);
        final padV = 5.0 * 2 * (selected ? kSelectedMarkerScale : 1.0);

        final x = l.centerX.floor();
        // 一般樣式標籤內部本來就是白底，從標籤底緣以下開始；選取樣式從標籤下方內距開始
        final yFrom = selected
            ? (l.labelRect.bottom - padV / 2).ceil()
            : (l.labelRect.bottom + 1).ceil();
        final yTo = (l.pinCenter.dy - l.pinRadius * 0.6).floor();
        final whites = [
          for (var y = yFrom; y <= yTo; y++)
            if (_isWhitish(px.at(x, y))) y,
        ];
        expect(whites, isEmpty, reason: '接縫處白色像素的 y：$whites');

        // 尖角橫向：尖角中段整條都是圖釘色
        final yc = (l.labelRect.bottom + l.connectorHeight / 2).round();
        for (var dx = -(l.connectorHalfWidth * 0.4).floor();
            dx <= (l.connectorHalfWidth * 0.4).floor();
            dx++) {
          expect(_isWhitish(px.at(x + dx, yc)), isFalse, reason: 'dx=$dx');
        }
      });

      test('圖釘外圈沒有白色描邊（舊版選取樣式的白圈已移除）', () async {
        final png = await renderMarkerIconPng(_entity('高美濕地'),
            selected: selected, fontFamily: fontFamily);
        final px = await _decode(png);
        final l = layoutMarkerIcon('高美濕地',
            selected: selected, textColor: Colors.white, fontFamily: fontFamily);
        // 在圖釘半徑 85% 處繞一圈取樣（白點只到 45%），左右兩側與上方都應是圖釘色
        for (final deg in [180.0, 200.0, 230.0, 270.0, 310.0, 340.0, 0.0]) {
          final rad = deg * math.pi / 180;
          final r = l.pinRadius * 0.85;
          final x = (l.pinCenter.dx + r * math.cos(rad)).round();
          final y = (l.pinCenter.dy + r * math.sin(rad)).round();
          expect(_isWhitish(px.at(x, y)), isFalse, reason: '$deg° 處為白色');
        }
      });
    });
  }

  test('選取樣式 = 一般樣式等比例放大 1.3 倍', () async {
    final normal = layoutMarkerIcon('高美濕地',
        selected: false, textColor: Colors.black, fontFamily: fontFamily);
    final sel = layoutMarkerIcon('高美濕地',
        selected: true, textColor: Colors.white, fontFamily: fontFamily);

    expect(sel.labelRect.width / normal.labelRect.width,
        closeTo(kSelectedMarkerScale, 0.03));
    expect(sel.labelRect.height / normal.labelRect.height,
        closeTo(kSelectedMarkerScale, 0.03));
    expect(sel.pinRadius / normal.pinRadius, closeTo(kSelectedMarkerScale, 1e-9));
    expect(sel.strokeWidth / normal.strokeWidth, closeTo(kSelectedMarkerScale, 1e-9),
        reason: '描邊等比例放大，沒有另外加粗');
    expect(sel.size.height / normal.size.height, closeTo(kSelectedMarkerScale, 0.03));
  });

  test('尖端在圖片底部中央（anchor 維持 (0.5, 1.0)）', () async {
    for (final selected in [false, true]) {
      final png = await renderMarkerIconPng(_entity('高美濕地'),
          selected: selected, fontFamily: fontFamily);
      final px = await _decode(png);
      // 最底下一列的不透明像素：其中心（以像素中心 x + 0.5 計）應在圖片正中央 ±1px，
      // 且寬度只有尖端加描邊那麼窄
      final opaqueCols = [
        for (var x = 0; x < px.width; x++)
          if (px.at(x, px.height - 1).a > 0.5) x,
      ];
      expect(opaqueCols, isNotEmpty);
      final center = opaqueCols.map((x) => x + 0.5).reduce((a, b) => a + b) /
          opaqueCols.length;
      expect((center - px.width / 2).abs(), lessThanOrEqualTo(1.0),
          reason: '底列中心 $center，圖片中心 ${px.width / 2}');
      final stroke = 1.75 * 2 * (selected ? kSelectedMarkerScale : 1.0);
      expect(opaqueCols.length, lessThanOrEqualTo((stroke * 2).ceil()),
          reason: '底列只有尖端：$opaqueCols');
    }
  });

  test('輸出 PNG 供肉眼確認', () async {
    _outputDir.createSync(recursive: true);
    final files = <String>[];
    for (final (title, name) in [('高美濕地', 'gaomei_wetland'), ('清水休息站', 'qingshui_rest_stop')]) {
      for (final selected in [false, true]) {
        final png = await renderMarkerIconPng(_entity(title),
            selected: selected, fontFamily: fontFamily);
        final file = File(p.join(
            _outputDir.path, '${selected ? 'selected' : 'normal'}_$name.png'));
        file.writeAsBytesSync(png);
        files.add(file.absolute.path);
      }
    }
    // 低評分（紅色）各一張
    for (final selected in [false, true]) {
      final png = await renderMarkerIconPng(_entity('高美濕地', rating: 2),
          selected: selected, fontFamily: fontFamily);
      final file = File(p.join(_outputDir.path,
          '${selected ? 'selected' : 'normal'}_gaomei_wetland_low_rating.png'));
      file.writeAsBytesSync(png);
      files.add(file.absolute.path);
    }
    for (final f in files) {
      expect(File(f).lengthSync(), greaterThan(0));
    }
    // ignore: avoid_print
    print('MARKER_PNG_OUTPUT font=${fontFamily ?? 'test-default'}\n${files.join('\n')}');
  });
}

