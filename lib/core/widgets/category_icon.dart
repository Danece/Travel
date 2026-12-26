import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:path_parsing/path_parsing.dart';

import '../../features/marker/domain/entities/marker_category.dart';
import '../theme/app_tokens.dart';
import '../theme/thick_shape.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 標記種類圖示（自繪線條圖示，取代 emoji）
// ══════════════════════════════════════════════════════════════════════════════
//
// 路徑取自設計稿 MarkerNew 板的 SVG（24×24 網格、線寬 1.9、圓角線帽）。
// 「娛樂」設計稿沒有，自行補一張票券圖示，風格相同。
// emoji 在部分裝置／測試環境會變成方框，自繪圖示沒有這個問題。

/// 24×24 網格上的圓（以兩段弧組成路徑）
String _circle(double cx, double cy, double r) =>
    'M${cx - r} ${cy}a$r $r 0 1 0 ${2 * r} 0a$r $r 0 1 0 ${-2 * r} 0z';

/// 24×24 網格上的圓角矩形
String _roundRect(double x, double y, double w, double h, double r) =>
    'M${x + r} ${y}h${w - 2 * r}a$r $r 0 0 1 $r ${r}v${h - 2 * r}'
    'a$r $r 0 0 1 ${-r} ${r}h${-(w - 2 * r)}a$r $r 0 0 1 ${-r} ${-r}'
    'v${-(h - 2 * r)}a$r $r 0 0 1 $r ${-r}z';

/// 各種類的 SVG 路徑（可多段）
final Map<MarkerCategory, List<String>> _iconPaths = {
  MarkerCategory.attraction: [
    'M3 19l6-10 4 6 2.5-4L21 19z',
    _circle(17, 6.5, 1.8),
  ],
  MarkerCategory.culture: ['M3 8h18M5 8v12M19 8v12M7 5h10M7 12h10'],
  MarkerCategory.food: [
    'M4 12h16a8 8 0 0 1-16 0zM9 4c-1 1.5 1 2.5 0 4M14 4c-1 1.5 1 2.5 0 4',
  ],
  MarkerCategory.accommodation: [
    'M3 18V8M3 14h18v4M21 14v-2.5a3 3 0 0 0-3-3h-7V14',
    _circle(7, 11, 1.6),
  ],
  MarkerCategory.transport: [
    _roundRect(5, 4, 14, 13, 4),
    'M5 11h14M8 20l2-3M16 20l-2-3',
    _circle(9, 14, 0.8),
    _circle(15, 14, 0.8),
  ],
  MarkerCategory.shopping: ['M5 8h14l-1 12H6zM9 8V6.5a3 3 0 0 1 6 0V8'],
  MarkerCategory.nature: [
    'M12 21v-7M12 14C7 14 5 10 5 5c5 0 7 3 7 9zM12 11c0-4 2-6 7-6 0 5-2 8-7 8',
  ],
  MarkerCategory.nightView: [
    'M18 15A7 7 0 0 1 9 6a7 7 0 1 0 9 9z',
    'M17 4v3M15.5 5.5h3',
  ],
  MarkerCategory.hotSpring: [
    'M8 4c-1.5 2 1.5 3 0 5M13 4c-1.5 2 1.5 3 0 5'
        'M4 15c2.5-2 4.5 2 8 0s5.5-2 8 0M4 19c2.5-2 4.5 2 8 0s5.5-2 8 0',
  ],
  MarkerCategory.cafe: [
    'M5 9h11v5a5 5 0 0 1-5 5H10a5 5 0 0 1-5-5z'
        'M16 10h1.5a2.5 2.5 0 0 1 0 5H16M8 4v2.5M12 4v2.5',
  ],
  MarkerCategory.market: [
    'M3.5 9l1.5-5h14l1.5 5a2.8 2.8 0 0 1-5.5 0 2.8 2.8 0 0 1-5.5 0'
        ' 2.8 2.8 0 0 1-5.5 0zM5 12v8h14v-8',
  ],
  // 票券：兩側半圓缺口＋虛線撕線
  MarkerCategory.entertainment: [
    'M4 7h16v3.2a1.8 1.8 0 0 0 0 3.6V17H4v-3.2a1.8 1.8 0 0 0 0-3.6z'
        'M14.5 7.8v1.6M14.5 11.2v1.6M14.5 14.6v1.6',
  ],
  MarkerCategory.other: [
    _circle(6, 12, 1.6),
    _circle(12, 12, 1.6),
    _circle(18, 12, 1.6),
  ],
};

/// 把 path_parsing 的輸出接到 [ui.Path]
class _PathSink extends PathProxy {
  _PathSink(this.path);
  final ui.Path path;

  @override
  void moveTo(double x, double y) => path.moveTo(x, y);
  @override
  void lineTo(double x, double y) => path.lineTo(x, y);
  @override
  void cubicTo(
          double x1, double y1, double x2, double y2, double x3, double y3) =>
      path.cubicTo(x1, y1, x2, y2, x3, y3);
  @override
  void close() => path.close();
}

/// 解析一次後快取（24×24 座標）
final Map<MarkerCategory, ui.Path> _pathCache = {};

ui.Path _pathFor(MarkerCategory c) => _pathCache.putIfAbsent(c, () {
      final path = ui.Path();
      for (final d in _iconPaths[c]!) {
        writeSvgPathDataToPath(d, _PathSink(path));
      }
      return path;
    });

/// 單純的線條圖示（無底框）
class CategoryIcon extends StatelessWidget {
  const CategoryIcon(
    this.category, {
    super.key,
    this.size = 24,
    this.color,
    this.strokeWidth = 1.9,
  });

  final MarkerCategory category;
  final double size;

  /// null 時用主題主色
  final Color? color;

  /// 以 24 網格為單位的線寬
  final double strokeWidth;

  @override
  Widget build(BuildContext context) => Semantics(
        label: category.label,
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: _CategoryIconPainter(
              category,
              color ?? TmPalette.of(context).primary,
              strokeWidth,
            ),
          ),
        ),
      );
}

class _CategoryIconPainter extends CustomPainter {
  _CategoryIconPainter(this.category, this.color, this.strokeWidth);

  final MarkerCategory category;
  final Color color;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / 24;
    canvas.save();
    canvas.scale(scale);
    canvas.drawPath(
      _pathFor(category),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color
        ..isAntiAlias = true,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CategoryIconPainter old) =>
      old.category != category ||
      old.color != color ||
      old.strokeWidth != strokeWidth;
}

/// 圖示方塊：淺青綠底、1.5dp 邊、3dp 底邊、圓角（44–58dp 用 13，小尺寸等比縮小）
class CategoryTile extends StatelessWidget {
  const CategoryTile(this.category, {super.key, this.size = 44});

  final MarkerCategory category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final p = TmPalette.of(context);
    // 深色模式先求不破版：用主色的半透明底
    final bg =
        dark ? p.primary.withValues(alpha: 0.22) : TmColors.tileBackground;
    final border =
        dark ? p.primary.withValues(alpha: 0.55) : TmColors.tileBorder;
    final radius = size >= 44 ? TmRadius.tile : size * 0.31;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: bg,
        shape: ThickShape(
          side: BorderSide(color: border, width: TmThickness.side),
          radius: radius,
          bottomWidth: 3,
          bottomColor: border,
        ),
      ),
      // 底邊較厚，圖示略往上移，看起來才置中
      child: Padding(
        padding: const EdgeInsets.only(bottom: 1.5),
        child: CategoryIcon(category, size: size * 0.58),
      ),
    );
  }
}
