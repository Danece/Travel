import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 評分＝印章（取代星星）
// ══════════════════════════════════════════════════════════════════════════════
//
// 已蓋：朱紅圓形印章（外圈粗線、內圈細線、中間一個勾），固定傾斜 -8°，
//       外圈以不規則半徑模擬墨暈。
// 未蓋：同尺寸灰色虛線圈，不傾斜。
// 唯讀尺寸 13–16dp；新增／編輯時 44dp，點第 N 枚＝評 N 分。
// 蓋章動畫只在點選時播放：縮放 2.4 → 0.88 → 1.0、旋轉 -14° → -3° → -8°、
// 透明度 0 → 1，約 350ms；結束時停在與唯讀相同的 -8°，沒有任何位移。
// 資料仍是 1–5 的整數。

/// 印章固定傾斜角度
const double kStampTilt = -8 * math.pi / 180;

/// 蓋章動畫長度
const Duration kStampDuration = Duration(milliseconds: 350);

/// 唯讀印章列
class RatingStamps extends StatelessWidget {
  const RatingStamps({
    super.key,
    required this.rating,
    this.size = 15,
    this.spacing,
    this.emptyColor,
  });

  /// 1–5；超出範圍會被夾住
  final int rating;
  final double size;

  /// 印章間距；null 時為 size 的 15%
  final double? spacing;

  /// 未蓋虛線圈的顏色（深色底可改淡白色）
  final Color? emptyColor;

  @override
  Widget build(BuildContext context) {
    final r = rating.clamp(0, 5);
    final gap = spacing ?? size * 0.15;
    return Semantics(
      label: '評分 $r / 5',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++) ...[
            if (i > 0) SizedBox(width: gap),
            SizedBox.square(
              dimension: size,
              child: CustomPaint(
                painter: StampPainter(
                  stamped: i < r,
                  emptyColor: emptyColor ?? TmColors.sealEmpty,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// 可點選的印章評分（新增標記、編輯評分）
class StampRatingInput extends StatelessWidget {
  const StampRatingInput({
    super.key,
    required this.value,
    required this.onChanged,
    this.size = 44,
    this.spacing = 8,
  });

  /// 目前評分 0–5（0＝尚未評分）
  final int value;
  final ValueChanged<int> onChanged;
  final double size;
  final double spacing;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++) ...[
            if (i > 0) SizedBox(width: spacing),
            Semantics(
              button: true,
              selected: i < value,
              label: '評 ${i + 1} 分',
              excludeSemantics: true,
              child: GestureDetector(
                key: Key('stamp-${i + 1}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i + 1),
                child: _AnimatedStamp(stamped: i < value, size: size),
              ),
            ),
          ],
        ],
      );
}

/// 單枚可動畫的印章：由未蓋變成已蓋時播放蓋章動畫
class _AnimatedStamp extends StatefulWidget {
  const _AnimatedStamp({required this.stamped, required this.size});

  final bool stamped;
  final double size;

  @override
  State<_AnimatedStamp> createState() => _AnimatedStampState();
}

class _AnimatedStampState extends State<_AnimatedStamp>
    with SingleTickerProviderStateMixin {
  // 初始為「已完成」：一開始就蓋好的印章不播動畫
  // 在 initState 建立（不可用 late 延遲建立：未蓋的印章從沒用到，
  // 會拖到 dispose 才建立而查詢已失效的祖先）
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl =
        AnimationController(vsync: this, duration: kStampDuration, value: 1);
  }

  static final _scale = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 2.4, end: 0.88), weight: 55),
    TweenSequenceItem(tween: Tween(begin: 0.88, end: 1.0), weight: 45),
  ]);

  // 旋轉的是「相對靜態傾斜」的差值：-14°→-3°→-8°，換成相對 -8° 為 -6°→+5°→0
  static final _rotate = TweenSequence<double>([
    TweenSequenceItem(
        tween: Tween(begin: -6 * math.pi / 180, end: 5 * math.pi / 180),
        weight: 55),
    TweenSequenceItem(
        tween: Tween(begin: 5 * math.pi / 180, end: 0.0), weight: 45),
  ]);

  @override
  void didUpdateWidget(_AnimatedStamp old) {
    super.didUpdateWidget(old);
    if (widget.stamped && !old.stamped) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _ctrl.value = 1;
      } else {
        _ctrl.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final empty = CustomPaint(
      size: Size.square(widget.size),
      painter: const StampPainter(stamped: false),
    );
    if (!widget.stamped) return empty;
    return AnimatedBuilder(
      animation: _ctrl,
      builder: (context, _) {
        final t = Curves.easeOut.transform(_ctrl.value);
        final opacity = (t / 0.55).clamp(0.0, 1.0);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // 動畫前半段，未蓋的虛線圈還隱約看得到
            if (opacity < 1) Opacity(opacity: 1 - opacity, child: empty),
            Opacity(
              opacity: opacity,
              child: Transform.rotate(
                angle: _rotate.transform(t),
                child: Transform.scale(
                  scale: _scale.transform(t),
                  child: CustomPaint(
                    size: Size.square(widget.size),
                    painter: const StampPainter(stamped: true),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 畫單枚印章（24×24 網格等比縮放）
class StampPainter extends CustomPainter {
  const StampPainter({
    required this.stamped,
    this.color = TmColors.seal,
    this.emptyColor = TmColors.sealEmpty,
  });

  final bool stamped;
  final Color color;
  final Color emptyColor;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide / 24;
    canvas.save();
    canvas.scale(s);
    if (stamped) {
      _paintStamp(canvas);
    } else {
      _paintEmpty(canvas);
    }
    canvas.restore();
  }

  void _paintStamp(Canvas canvas) {
    // 固定傾斜 -8°（繞中心）
    canvas.translate(12, 12);
    canvas.rotate(kStampTilt);
    canvas.translate(-12, -12);

    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..color = color;

    // 外圈：半徑帶一點不規則起伏，模擬墨暈
    canvas.drawPath(
        _wobblyCircle(10.3, 0.28, seed: 1.3), paint..strokeWidth = 2.1);
    // 內圈：細線、半透明
    canvas.drawPath(
      _wobblyCircle(7.7, 0.18, seed: 4.1),
      paint
        ..strokeWidth = 1
        ..color = color.withValues(alpha: 0.55),
    );
    // 勾
    canvas.drawPath(
      Path()
        ..moveTo(7.7, 12.6)
        ..lineTo(10.8, 15.7)
        ..lineTo(16.6, 8.7),
      paint
        ..strokeWidth = 2.8
        ..color = color,
    );
  }

  void _paintEmpty(Canvas canvas) {
    // 虛線圈：線段 2.4、間隔 2.6（沿半徑 9.5 的圓周）
    const r = 9.5;
    const dash = 2.4, gap = 2.6;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.butt
      ..color = emptyColor;
    final rect = Rect.fromCircle(center: const Offset(12, 12), radius: r);
    const circumference = 2 * math.pi * r;
    final count = (circumference / (dash + gap)).round();
    final step = 2 * math.pi / count;
    final sweep = step * dash / (dash + gap);
    for (var i = 0; i < count; i++) {
      canvas.drawArc(rect, -math.pi / 2 + i * step, sweep, false, paint);
    }
  }

  /// 以固定雜訊讓半徑微微起伏的圓（每次畫出來都一樣）
  static Path _wobblyCircle(double r, double amp, {required double seed}) {
    const n = 72;
    final path = Path();
    for (var i = 0; i <= n; i++) {
      final a = 2 * math.pi * i / n;
      final d = amp *
          (0.6 * math.sin(3 * a + seed) +
              0.3 * math.sin(7 * a + seed * 2.1) +
              0.1 * math.sin(13 * a + seed * 0.7));
      final p = Offset(12 + (r + d) * math.cos(a), 12 + (r + d) * math.sin(a));
      i == 0 ? path.moveTo(p.dx, p.dy) : path.lineTo(p.dx, p.dy);
    }
    return path..close();
  }

  @override
  bool shouldRepaint(StampPainter old) =>
      old.stamped != stamped ||
      old.color != color ||
      old.emptyColor != emptyColor;
}
