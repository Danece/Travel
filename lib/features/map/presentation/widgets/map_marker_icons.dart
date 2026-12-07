import 'dart:math' show max;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';

import '../../../marker/domain/entities/marker_entity.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 地圖標記圖示：一般 / 選取中 兩種樣式，畫好後快取
// ══════════════════════════════════════════════════════════════════════════════
//
// 為什麼不讓標記本身跳動：
//   google_maps_flutter（Android）每次更新標記都會重新解碼 PNG 並 setIcon，
//   逐幀更新會閃爍；用覆蓋層代替原生標記跳動，結束交接時又會出現短暫空白。
//   因此點擊時只「換一次」預先畫好的選取圖示（一次點擊最多更新兩個標記：
//   取消上一個 + 選取目前這個），點擊回饋改由覆蓋層的擴散光環呈現
//   （見 marker_tap_ring.dart），光環不會遮蓋或取代原生標記。
//
// 圖示底部尖端 = 地理座標位置，兩種樣式的 anchor 都固定為 (0.5, 1.0)。

/// 標記圖示的 anchor（底部尖端置中）；一般與選取樣式相同，選取時不需改 anchor
const Offset kMapMarkerAnchor = Offset(0.5, 1.0);

/// 一個已繪製的標記圖示：原生標記用的 BitmapDescriptor，
/// 以及覆蓋層（跳動動畫）用的 PNG 與邏輯尺寸，兩者完全相同
class MarkerIconEntry {
  MarkerIconEntry({
    required this.descriptor,
    required this.png,
    required this.logicalSize,
  }) : image = MemoryImage(png);

  /// 原生標記使用的圖示
  final BitmapDescriptor descriptor;

  /// 圖示的 PNG 位元組
  final Uint8List png;

  /// 在地圖上顯示的邏輯尺寸（PNG 像素 / [kMarkerIconPixelRatio]），
  /// 與原生標記的實際顯示大小一致（含選取時的 1.3 倍放大）
  final Size logicalSize;

  /// 覆蓋層用的 ImageProvider；同一個物件可重複使用，Flutter 的圖片快取會命中
  final MemoryImage image;

  /// 錨點（底部中央）相對於圖示左上角的邏輯座標
  Offset get anchorOffset => Offset(
      logicalSize.width * kMapMarkerAnchor.dx,
      logicalSize.height * kMapMarkerAnchor.dy);
}

/// 圖示快取：以「id、評分、標題、是否選取」為鍵，避免重複繪製
class MapMarkerIconCache {
  final Map<String, MarkerIconEntry> _cache = {};

  /// 快取鍵包含標題：編輯標題後會重新繪製，不會沿用舊標籤
  static String _key(MarkerEntity e, bool selected) =>
      '${e.id}|${e.rating}|${e.title}|${selected ? 'sel' : 'normal'}';

  /// 已快取的圖示；尚未繪製時為 null
  MarkerIconEntry? cachedEntry(MarkerEntity entity, {required bool selected}) =>
      _cache[_key(entity, selected)];

  /// 已快取的原生圖示；尚未繪製時為 null
  BitmapDescriptor? cached(MarkerEntity entity, {required bool selected}) =>
      cachedEntry(entity, selected: selected)?.descriptor;

  /// 取得圖示（必要時繪製並快取）；繪製失敗時回傳 null（不快取，下次再試）
  Future<MarkerIconEntry?> entryFor(
    MarkerEntity entity, {
    required bool selected,
  }) async {
    final key = _key(entity, selected);
    final hit = _cache[key];
    if (hit != null) return hit;
    try {
      final rendered = await renderMarkerIcon(entity, selected: selected);
      return _cache[key] = MarkerIconEntry(
        descriptor: BitmapDescriptor.bytes(rendered.png,
            imagePixelRatio: kMarkerIconPixelRatio),
        png: rendered.png,
        logicalSize: rendered.pixelSize / kMarkerIconPixelRatio,
      );
    } catch (_) {
      return null;
    }
  }

  /// 取得原生圖示；繪製失敗時回傳預設藍色圖示
  Future<BitmapDescriptor> iconFor(
    MarkerEntity entity, {
    required bool selected,
  }) async =>
      (await entryFor(entity, selected: selected))?.descriptor ??
      BitmapDescriptor.defaultMarkerWithHue(BitmapDescriptor.hueBlue);
}

// ══════════════════════════════════════════════════════════════════════════════
// 圖示版面與繪製
// ══════════════════════════════════════════════════════════════════════════════
//
// 造型：圓角膠囊標籤 ─ 小尖角 ─ 圓形圖釘 ─ 淚滴尾端（尖端 = 地理座標）
//
// 一般與選取「造型完全相同」，只差兩件事：
//   a. 選取時整體等比例放大 1.3 倍（所有尺寸、描邊、陰影都乘上同一個倍率）
//   b. 選取時標籤配色反轉：標籤底色 = 圖釘顏色、文字 = 白色
//
// 描邊：標籤、尖角、圖釘、尾端先合併成「單一外輪廓 Path」，填色後只描邊一次，
// 接縫處不會有各部件分別描邊造成的重疊或斷線。描邊顏色兩種樣式相同（圖釘顏色）。
//
// 文字置中：以 TextPainter 量測文字寬度與行高（computeLineMetrics 的 ascent /
// descent），標籤 = 文字 + 左右相同內距；文字位置 = 標籤中心 − 文字尺寸的一半。

/// 圖示輸出的像素密度（PNG 尺寸 / 邏輯尺寸）
const double kMarkerIconPixelRatio = 2.0;

/// 選取樣式的放大倍率
const double kSelectedMarkerScale = 1.3;

/// 一般評分與低評分的圖釘顏色
const Color kMarkerTeal = Color(0xFF00695C);
const Color kMarkerRed = Color(0xFFD32F2F);

/// 選取中的標記顏色（不分評分；低評分仍以白色 X 區分）
const Color kMarkerOrange = Color(0xFFEF6C00);

/// 圖釘半徑與尾端高度（邏輯像素，一般樣式；選取時乘上 [kSelectedMarkerScale]）
const double kMarkerPinRadius = 15.0;
const double kMarkerTailHeight = 12.0;

/// 標記的圖釘顏色：選取中為橙色；未選取時低評分（1–2 星）為紅色，其餘為青綠色
Color markerPinColor(MarkerEntity entity, {bool selected = false}) => selected
    ? kMarkerOrange
    : entity.rating > 0 && entity.rating < 3
        ? kMarkerRed
        : kMarkerTeal;

/// 圖釘圓心相對於錨點（尖端）的位移與圖釘半徑（邏輯像素）。
/// 與 [layoutMarkerIcon] 使用同一組常數，點擊光環以此對準圖釘。
({Offset centerFromAnchor, double radius}) markerPinGeometry(
    {required bool selected}) {
  final scale = selected ? kSelectedMarkerScale : 1.0;
  return (
    centerFromAnchor:
        Offset(0, -(kMarkerTailHeight + kMarkerPinRadius) * scale),
    radius: kMarkerPinRadius * scale,
  );
}

/// 圖示的版面（全部為 PNG 像素座標）；繪製與測試共用
class MarkerIconLayout {
  const MarkerIconLayout({
    required this.size,
    required this.labelRect,
    required this.textPainter,
    required this.textOffset,
    required this.textInkHeight,
    required this.connectorHalfWidth,
    required this.connectorHeight,
    required this.pinCenter,
    required this.pinRadius,
    required this.tailHeight,
    required this.strokeWidth,
    required this.shadowBlur,
    required this.shadowOffsetY,
  });

  /// 整張圖的尺寸（底部中央 = 尖端）
  final Size size;

  /// 標籤膠囊的外框（描邊的中心線）
  final Rect labelRect;

  final TextPainter textPainter;

  /// 文字繪製位置（TextPainter.paint 的 offset）
  final Offset textOffset;

  /// 文字行的實際高度（ascent + descent）
  final double textInkHeight;

  final double connectorHalfWidth;
  final double connectorHeight;
  final Offset pinCenter;
  final double pinRadius;
  final double tailHeight;
  final double strokeWidth;
  final double shadowBlur;
  final double shadowOffsetY;

  double get centerX => size.width / 2;
}

/// 計算圖示版面。[selected] 只影響倍率；造型與比例完全相同。
///
/// [fontFamily] 僅供測試指定字型（正式環境使用系統預設字型）。
MarkerIconLayout layoutMarkerIcon(
  String title, {
  required bool selected,
  required Color textColor,
  String? fontFamily,
}) {
  // 單一倍率：所有尺寸都乘上它（含文字、內距、描邊、陰影）
  final u = kMarkerIconPixelRatio * (selected ? kSelectedMarkerScale : 1.0);

  final fontSize = 11.5 * u;
  final padH = 10.0 * u; // 左右內距相同
  final padV = 5.0 * u; // 上下內距相同
  final pinR = kMarkerPinRadius * u;
  final tailH = kMarkerTailHeight * u;
  final connH = 4.0 * u;
  final connHW = 7.0 * u;
  final stroke = 1.75 * u; // 一般樣式 3.5px（與原本相同），選取時等比例放大
  final shadowBlur = 2.0 * u;
  final shadowDy = 1.0 * u;

  // 左、右、上方預留描邊與陰影的空間，避免被圖片邊界裁切；
  // 下方不留，讓尖端剛好在圖片底部（anchor = (0.5, 1.0)）
  final margin = stroke / 2 + shadowBlur;

  // ── 量測文字 ─────────────────────────────────────────────────────────────
  final shown = title.length > 12 ? '${title.substring(0, 12)}…' : title;
  final painter = TextPainter(
    text: TextSpan(
      text: shown,
      style: TextStyle(
        color: textColor,
        fontSize: fontSize,
        fontWeight: FontWeight.w600,
        fontFamily: fontFamily,
        height: 1.0,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();

  final line = painter.computeLineMetrics().first;
  // 文字行實際占用的高度與它在 TextPainter 內的頂端位置
  final inkHeight = line.ascent + line.descent;
  final inkTop = line.baseline - line.ascent;
  final textW = painter.width;

  // ── 標籤：文字 + 相同內距；太短時至少能蓋住尖角與圖釘 ──────────────────
  final labelW = max(textW + padH * 2, pinR * 2 + connHW * 2);
  final labelH = inkHeight + padV * 2;

  // 圖片尺寸取整數像素：中心 cx = width / 2 與實際 PNG 的中心完全一致，
  // 尖端也剛好落在最底列（anchor (0.5, 1.0) 不會有半像素偏移）
  final shapeH = labelH + connH + pinR * 2 + tailH;
  final width = (labelW + margin * 2).ceilToDouble();
  final height = (shapeH + margin).ceilToDouble();
  final cx = width / 2;
  final top = height - shapeH; // 上方留白（≥ margin）

  final labelRect = Rect.fromLTWH(cx - labelW / 2, top, labelW, labelH);

  // 文字位置 = 標籤中心 − 文字尺寸的一半（水平用寬度、垂直用行高）。
  // 水平方向在繪製時會再依實際墨水範圍微調（見 [inkCenteredTextOffset]）。
  final textOffset = Offset(
    labelRect.center.dx - textW / 2,
    labelRect.center.dy - inkHeight / 2 - inkTop,
  );

  return MarkerIconLayout(
    size: Size(width, height),
    labelRect: labelRect,
    textPainter: painter,
    textOffset: textOffset,
    textInkHeight: inkHeight,
    connectorHalfWidth: connHW,
    connectorHeight: connH,
    pinCenter: Offset(cx, labelRect.bottom + connH + pinR),
    pinRadius: pinR,
    tailHeight: tailH,
    strokeWidth: stroke,
    shadowBlur: shadowBlur,
    shadowOffsetY: shadowDy,
  );
}

/// 依文字「實際墨水範圍」水平置中的繪製位置。
///
/// 字形本身左右留白（side bearing）不一定對稱，例如全形「Ａ」與「３」、
/// 英文「T」；只用字寬置中時，看起來會偏 1–3px。這裡把文字單獨畫到暫存圖上，
/// 量出實際有墨水的最左與最右欄，再讓這個範圍的中心對齊標籤中心。
/// 垂直方向維持以行高（ascent + descent）置中。
Future<Offset> inkCenteredTextOffset(MarkerIconLayout l) async {
  final painter = l.textPainter;
  // 四周留白，讓超出字寬的筆畫（負的 side bearing）也量得到
  final pad = painter.height.ceil();
  final w = painter.width.ceil() + pad * 2;
  final h = painter.height.ceil() + pad * 2;

  final rec = ui.PictureRecorder();
  painter.paint(Canvas(rec), Offset(pad.toDouble(), pad.toDouble()));
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
  img.dispose();
  if (data == null) return l.textOffset;

  final bytes = data.buffer.asUint8List();
  // 透明度超過約 20% 才算墨水，忽略極淡的反鋸齒邊緣
  const minAlpha = 51;
  int? left;
  int? right;
  for (var x = 0; x < w; x++) {
    for (var y = 0; y < h; y++) {
      if (bytes[(y * w + x) * 4 + 3] > minAlpha) {
        left ??= x;
        right = x;
        break;
      }
    }
  }
  if (left == null || right == null) return l.textOffset; // 沒有墨水（例如空字串）

  // 墨水範圍（相對於 TextPainter 原點）的中心
  final inkCenter = (left + right + 1) / 2 - pad;
  return Offset(l.labelRect.center.dx - inkCenter, l.textOffset.dy);
}

/// 標籤、尖角、圖釘、尾端合併成的單一外輪廓
Path markerOutlinePath(MarkerIconLayout l) {
  final cx = l.centerX;
  final pinR = l.pinRadius;
  final pinCy = l.pinCenter.dy;
  final tipY = l.size.height;
  final overlap = l.strokeWidth; // 部件互相重疊一點，合併後不會留下細縫

  final label = Path()
    ..addRRect(RRect.fromRectAndRadius(
        l.labelRect, Radius.circular(l.labelRect.height / 2)));

  final connector = Path()
    ..moveTo(cx - l.connectorHalfWidth, l.labelRect.bottom - overlap)
    ..lineTo(cx + l.connectorHalfWidth, l.labelRect.bottom - overlap)
    ..lineTo(cx, l.labelRect.bottom + l.connectorHeight + overlap)
    ..close();

  final pin = Path()..addOval(Rect.fromCircle(center: l.pinCenter, radius: pinR));

  // 淚滴尾端：從圓下半部兩側以二次貝茲曲線收束到尖端
  final tail = Path()
    ..moveTo(cx - pinR * 0.62, pinCy + pinR * 0.72)
    ..quadraticBezierTo(cx - pinR * 0.12, tipY - l.tailHeight * 0.3, cx, tipY)
    ..quadraticBezierTo(
        cx + pinR * 0.12, tipY - l.tailHeight * 0.3, cx + pinR * 0.62, pinCy + pinR * 0.72)
    ..close();

  return Path.combine(
    PathOperation.union,
    Path.combine(PathOperation.union, label, connector),
    Path.combine(PathOperation.union, pin, tail),
  );
}

/// 繪製標記圖示（底部尖端 = 地理座標）
///
/// - 一般：白底標籤、深色文字
/// - 選取：同造型放大 1.3 倍，標籤底色改為圖釘顏色、文字白色
///
/// [fontFamily] 僅供測試指定字型。
Future<BitmapDescriptor> buildMarkerIcon(
  MarkerEntity entity, {
  required bool selected,
  @visibleForTesting String? fontFamily,
}) async {
  final bytes =
      await renderMarkerIconPng(entity, selected: selected, fontFamily: fontFamily);
  return BitmapDescriptor.bytes(bytes, imagePixelRatio: kMarkerIconPixelRatio);
}

/// 繪製並輸出 PNG 位元組（測試與 [buildMarkerIcon] 共用）
Future<Uint8List> renderMarkerIconPng(
  MarkerEntity entity, {
  required bool selected,
  String? fontFamily,
}) async =>
    (await renderMarkerIcon(entity, selected: selected, fontFamily: fontFamily))
        .png;

/// 繪製結果：PNG 與其像素尺寸
typedef RenderedMarkerIcon = ({Uint8List png, Size pixelSize});

/// 繪製圖示，回傳 PNG 與像素尺寸（快取用來計算覆蓋層的邏輯尺寸）
Future<RenderedMarkerIcon> renderMarkerIcon(
  MarkerEntity entity, {
  required bool selected,
  String? fontFamily,
}) async {
  final lowRating = entity.rating > 0 && entity.rating < 3;
  final pinColor = markerPinColor(entity, selected: selected);
  final textColor = selected ? Colors.white : const Color(0xFF1A1A1A);

  final l = layoutMarkerIcon(entity.title,
      selected: selected, textColor: textColor, fontFamily: fontFamily);
  final outline = markerOutlinePath(l);

  final rec = ui.PictureRecorder();
  final c = Canvas(rec);

  // 1. 陰影：同一條外輪廓往下偏移後模糊
  c.drawPath(
    outline.shift(Offset(0, l.shadowOffsetY)),
    Paint()
      ..color = const Color(0x40000000)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, l.shadowBlur),
  );

  // 2. 整個外輪廓填圖釘顏色（尖角、圖釘、尾端）
  c.drawPath(outline, Paint()..color = pinColor);

  // 3. 標籤底色：一般為白色；選取時與圖釘同色（已在步驟 2 填好）
  if (!selected) {
    c.drawRRect(
      RRect.fromRectAndRadius(l.labelRect, Radius.circular(l.labelRect.height / 2)),
      Paint()..color = Colors.white,
    );
  }

  // 4. 外輪廓只描邊一次（兩種樣式同色、同比例寬度）
  c.drawPath(
    outline,
    Paint()
      ..color = pinColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = l.strokeWidth
      ..strokeJoin = StrokeJoin.round,
  );

  // 5. 文字（置中）
  l.textPainter.paint(c, await inkCenteredTextOffset(l));

  // 6. 圖釘中心：白點（一般評分）或白色 X（低評分）
  final pinC = l.pinCenter;
  final pinR = l.pinRadius;
  if (lowRating) {
    final xPaint = Paint()
      ..color = Colors.white
      ..strokeWidth = pinR * 0.38
      ..strokeCap = StrokeCap.round;
    final s = pinR * 0.52;
    c.drawLine(pinC + Offset(-s, -s), pinC + Offset(s, s), xPaint);
    c.drawLine(pinC + Offset(s, -s), pinC + Offset(-s, s), xPaint);
  } else {
    c.drawCircle(pinC, pinR * 0.45, Paint()..color = Colors.white);
  }

  final w = l.size.width.ceil();
  final h = l.size.height.ceil();
  final img = await rec.endRecording().toImage(w, h);
  final data = await img.toByteData(format: ui.ImageByteFormat.png);
  img.dispose();
  return (
    png: data!.buffer.asUint8List(),
    pixelSize: Size(w.toDouble(), h.toDouble()),
  );
}
