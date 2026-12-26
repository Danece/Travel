import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import 'app_tokens.dart';

// ══════════════════════════════════════════════════════════════════════════════
// ThickShape：「1.5dp 外框 + 更粗的底邊」的圓角外型
// ══════════════════════════════════════════════════════════════════════════════
//
// 是一個 OutlinedBorder，所以同一個類別可以用在：
//   - ThemeData 的 CardTheme / ButtonStyle / ChipTheme / FAB 的 shape（全 App 生效）
//   - ShapeDecoration（ThickCard 等共用元件）
//
// 繪製方式（不用陰影）：
//   外框圓角矩形 − 內側圓角矩形 = 邊框環，先整圈塗 [side] 顏色，
//   再把「內側底緣以下」那一段改塗 [bottomColor]，形成較粗、較深的底邊。
//
// [sink]：按下時整顆下沉的距離。外框上緣往下移 sink、底邊同時變細，
// 底部位置不變，看起來就像按鈕被壓下去（內容不受影響）。

/// 頂部內側的光澤效果
enum ThickHighlight {
  /// 無
  none,

  /// 卡片：頂部內側 2dp 白色高光線
  line,

  /// 主按鈕：頂部白色漸層（約 20% 白）
  gloss,
}

class ThickShape extends OutlinedBorder {
  const ThickShape({
    super.side =
        const BorderSide(color: TmColors.border, width: TmThickness.side),
    this.radius = TmRadius.card,
    this.bottomWidth = TmThickness.cardBottom,
    this.bottomColor,
    this.highlight = ThickHighlight.none,
    this.highlightColor = const Color(0xF2FFFFFF),
    this.sink = 0,
  });

  /// 圓角半徑（外框）
  final double radius;

  /// 底邊寬度（含在外框內）
  final double bottomWidth;

  /// 底邊顏色；null 表示與外框同色
  final Color? bottomColor;

  final ThickHighlight highlight;
  final Color highlightColor;

  /// 按下時的下沉距離（外框上緣下移量）
  final double sink;

  Color get _bottomColor => bottomColor ?? side.color;

  /// 外框實際範圍（扣掉下沉）
  Rect _outerRect(Rect rect) =>
      Rect.fromLTRB(rect.left, rect.top + sink, rect.right, rect.bottom);

  RRect _outer(Rect rect) =>
      RRect.fromRectAndRadius(_outerRect(rect), Radius.circular(radius));

  /// 內側圓角矩形：左右上扣外框寬度、下方扣底邊寬度；
  /// 底部兩角用橢圓半徑，曲線才會跟外框平行
  RRect _inner(Rect rect) {
    final o = _outerRect(rect);
    final w = side.style == BorderStyle.none ? 0.0 : side.width;
    final b = side.style == BorderStyle.none ? 0.0 : bottomWidth;
    final r = Rect.fromLTRB(
      o.left + w,
      o.top + w,
      o.right - w,
      math.max(o.top + w, o.bottom - b),
    );
    final top = Radius.circular(math.max(radius - w, 0));
    final bottom =
        Radius.elliptical(math.max(radius - w, 0), math.max(radius - b, 0));
    return RRect.fromRectAndCorners(r,
        topLeft: top, topRight: top, bottomLeft: bottom, bottomRight: bottom);
  }

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.fromLTRB(
      side.width, side.width + sink, side.width, bottomWidth);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_inner(rect));

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      Path()..addRRect(_outer(rect));

  @override
  void paintInterior(Canvas canvas, Rect rect, Paint paint,
      {TextDirection? textDirection}) {
    canvas.drawRRect(_outer(rect), paint);
  }

  @override
  bool get preferPaintInterior => true;

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (rect.isEmpty) return;
    final outer = _outer(rect);
    final inner = _inner(rect);

    // 頂部光澤（畫在內側範圍裡，不蓋到邊框）
    if (highlight != ThickHighlight.none) {
      canvas.save();
      canvas.clipRRect(inner);
      switch (highlight) {
        case ThickHighlight.line:
          canvas.drawRect(
            Rect.fromLTWH(inner.left, inner.top, inner.width, 2),
            Paint()..color = highlightColor,
          );
        case ThickHighlight.gloss:
          final band = Rect.fromLTWH(
              inner.left, inner.top, inner.width, inner.height * 0.6);
          canvas.drawRect(
            band,
            Paint()
              ..shader = const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [Color(0x33FFFFFF), Color(0x00FFFFFF)],
              ).createShader(band),
          );
        case ThickHighlight.none:
          break;
      }
      canvas.restore();
    }

    if (side.style == BorderStyle.none) return;

    // 邊框環
    canvas.drawDRRect(outer, inner, Paint()..color = side.color);

    // 較深的底邊：只重塗內側底緣以下的部分
    if (_bottomColor != side.color && bottomWidth > side.width) {
      canvas.save();
      canvas.clipRect(
          Rect.fromLTRB(outer.left, inner.bottom, outer.right, outer.bottom));
      canvas.drawDRRect(outer, inner, Paint()..color = _bottomColor);
      canvas.restore();
    }
  }

  @override
  ThickShape copyWith({
    BorderSide? side,
    double? radius,
    double? bottomWidth,
    Color? bottomColor,
    ThickHighlight? highlight,
    Color? highlightColor,
    double? sink,
  }) =>
      ThickShape(
        side: side ?? this.side,
        radius: radius ?? this.radius,
        bottomWidth: bottomWidth ?? this.bottomWidth,
        bottomColor: bottomColor ?? this.bottomColor,
        highlight: highlight ?? this.highlight,
        highlightColor: highlightColor ?? this.highlightColor,
        sink: sink ?? this.sink,
      );

  /// 按下狀態：下沉「底邊 − 2dp」，底邊縮成 2dp，底部位置不變
  ThickShape pressed() {
    final drop = math.max(bottomWidth - TmThickness.pressedBottom, 0.0);
    return copyWith(bottomWidth: bottomWidth - drop, sink: sink + drop);
  }

  @override
  ShapeBorder scale(double t) => ThickShape(
        side: side.scale(t),
        radius: radius * t,
        bottomWidth: bottomWidth * t,
        bottomColor: bottomColor,
        highlight: highlight,
        highlightColor: highlightColor,
        sink: sink * t,
      );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is ThickShape) return ThickShape.lerp(a, this, t);
    return super.lerpFrom(a, t);
  }

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) {
    if (b is ThickShape) return ThickShape.lerp(this, b, t);
    return super.lerpTo(b, t);
  }

  static ThickShape lerp(ThickShape a, ThickShape b, double t) => ThickShape(
        side: BorderSide.lerp(a.side, b.side, t),
        radius: lerpDouble(a.radius, b.radius, t)!,
        bottomWidth: lerpDouble(a.bottomWidth, b.bottomWidth, t)!,
        bottomColor: Color.lerp(a._bottomColor, b._bottomColor, t),
        highlight: t < 0.5 ? a.highlight : b.highlight,
        highlightColor: Color.lerp(a.highlightColor, b.highlightColor, t)!,
        sink: lerpDouble(a.sink, b.sink, t)!,
      );

  @override
  bool operator ==(Object other) =>
      other is ThickShape &&
      other.side == side &&
      other.radius == radius &&
      other.bottomWidth == bottomWidth &&
      other._bottomColor == _bottomColor &&
      other.highlight == highlight &&
      other.highlightColor == highlightColor &&
      other.sink == sink;

  @override
  int get hashCode => Object.hash(
      side, radius, bottomWidth, _bottomColor, highlight, highlightColor, sink);

  // ── 常用外型 ────────────────────────────────────────────────────────────────

  /// 卡片：外框 border、底邊 5dp borderStrong、頂部白色高光
  factory ThickShape.card(TmPalette p) => ThickShape(
        side: BorderSide(color: p.border, width: TmThickness.side),
        radius: TmRadius.card,
        bottomWidth: TmThickness.cardBottom,
        bottomColor: p.borderStrong,
        highlight: ThickHighlight.line,
        highlightColor: p.highlight,
      );

  /// 主按鈕：外框與底邊都是 primaryDark、頂部光澤
  factory ThickShape.primaryButton(TmPalette p,
          {double radius = TmRadius.button}) =>
      ThickShape(
        side: BorderSide(color: p.primaryDark, width: TmThickness.side),
        radius: radius,
        bottomWidth: TmThickness.primaryBottom,
        highlight: ThickHighlight.gloss,
      );

  /// 次按鈕：外框與底邊都是 primary
  factory ThickShape.secondaryButton(TmPalette p) => ThickShape(
        side: BorderSide(color: p.primary, width: TmThickness.side),
        radius: TmRadius.button,
        bottomWidth: TmThickness.secondaryBottom,
      );

  /// 快捷按鈕（首頁快速入口）：卡片色外框，底邊較深
  factory ThickShape.quickButton(TmPalette p) => ThickShape(
        side: BorderSide(color: p.border, width: TmThickness.side),
        radius: TmRadius.button,
        bottomWidth: TmThickness.secondaryBottom,
        bottomColor: p.borderStrong,
        highlight: ThickHighlight.line,
        highlightColor: p.highlight,
      );

  /// chip：1.5dp 外框 + 2.5dp 底邊、全圓角
  factory ThickShape.chip(Color side, {Color? bottom}) => ThickShape(
        side: BorderSide(color: side, width: TmThickness.side),
        radius: TmRadius.chip,
        bottomWidth: TmThickness.chipBottom,
        bottomColor: bottom,
      );
}

// ══════════════════════════════════════════════════════════════════════════════
// ThickInputBorder：輸入框外框（白底、1.5dp 外框、4dp 底邊；聚焦時主色 + 光暈）
// ══════════════════════════════════════════════════════════════════════════════
//
// 標籤不會切開外框（不留 gap），浮動標籤顯示在框內上方，
// 跟 filled 樣式的行為一樣。

class ThickInputBorder extends InputBorder {
  const ThickInputBorder({
    super.borderSide =
        const BorderSide(color: TmColors.border, width: TmThickness.side),
    this.bottomColor = TmColors.borderStrong,
    this.bottomWidth = TmThickness.fieldBottom,
    this.radius = TmRadius.field,
    this.glowColor,
  });

  final Color bottomColor;
  final double bottomWidth;
  final double radius;

  /// 聚焦時的外圈光暈（3dp）；null 表示不畫
  final Color? glowColor;

  ThickShape get _shape => ThickShape(
        side: borderSide,
        radius: radius,
        bottomWidth: bottomWidth,
        bottomColor: bottomColor,
      );

  @override
  bool get isOutline => true;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.fromLTRB(
      borderSide.width, borderSide.width, borderSide.width, bottomWidth);

  @override
  ThickInputBorder copyWith({BorderSide? borderSide}) => ThickInputBorder(
        borderSide: borderSide ?? this.borderSide,
        bottomColor: bottomColor,
        bottomWidth: bottomWidth,
        radius: radius,
        glowColor: glowColor,
      );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _shape.getInnerPath(rect, textDirection: textDirection);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) =>
      _shape.getOuterPath(rect, textDirection: textDirection);

  @override
  void paintInterior(Canvas canvas, Rect rect, Paint paint,
          {TextDirection? textDirection}) =>
      _shape.paintInterior(canvas, rect, paint, textDirection: textDirection);

  @override
  bool get preferPaintInterior => true;

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {
    final glow = glowColor;
    if (glow != null) {
      // 外圈 3dp 光暈：畫在外框外側
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect.inflate(3), Radius.circular(radius + 3)),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = glow,
      );
    }
    _shape.paint(canvas, rect, textDirection: textDirection);
  }

  @override
  ShapeBorder scale(double t) => ThickInputBorder(
        borderSide: borderSide.scale(t),
        bottomColor: bottomColor,
        bottomWidth: bottomWidth * t,
        radius: radius * t,
        glowColor: glowColor,
      );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) {
    if (a is ThickInputBorder) {
      return ThickInputBorder(
        borderSide: BorderSide.lerp(a.borderSide, borderSide, t),
        bottomColor: Color.lerp(a.bottomColor, bottomColor, t)!,
        bottomWidth: lerpDouble(a.bottomWidth, bottomWidth, t)!,
        radius: lerpDouble(a.radius, radius, t)!,
        glowColor: Color.lerp(a.glowColor ?? Colors.transparent,
            glowColor ?? Colors.transparent, t),
      );
    }
    return super.lerpFrom(a, t);
  }

  @override
  bool operator ==(Object other) =>
      other is ThickInputBorder &&
      other.borderSide == borderSide &&
      other.bottomColor == bottomColor &&
      other.bottomWidth == bottomWidth &&
      other.radius == radius &&
      other.glowColor == glowColor;

  @override
  int get hashCode =>
      Object.hash(borderSide, bottomColor, bottomWidth, radius, glowColor);
}
