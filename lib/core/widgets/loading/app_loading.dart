import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../../theme/app_tokens.dart';
import '../thick/thick_card.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 載入系統：App 內所有「讀取中」都用這一套，不在各頁自己轉圈
// ══════════════════════════════════════════════════════════════════════════════
//
//   AppSpinner      旋轉圈（44dp、軌道 #CFE2DC、主色圓頭弧線、1 秒一圈）
//   AppProgressRing 有百分比的環形進度（備份進度框）
//   TopLoadingLine  頁面最上緣 5dp 細進度線（40% 寬的漸層條由左向右循環）
//   SkeletonShimmer / SkeletonBox  骨架畫面（灰綠閃爍方塊）
//
// 系統開啟「減少動態效果」時：轉圈與進度線停在固定位置、骨架不閃爍。

/// 轉圈軌道色
const Color kSpinnerTrack = Color(0xFFCFE2DC);

/// 骨架閃爍的兩個顏色
const Color kSkeletonBase = Color(0xFFDCE8E3);
const Color kSkeletonHighlight = Color(0xFFEAF2EE);

// ── AppSpinner ────────────────────────────────────────────────────────────────

class AppSpinner extends StatefulWidget {
  const AppSpinner({
    super.key,
    this.size = 44,
    this.strokeWidth = 5,
    this.color,
    this.trackColor,
    this.semanticsLabel,
  });

  /// 外徑；放在固定大小的父元件（例如按鈕裡的 SizedBox）時以父元件為準
  final double size;
  final double strokeWidth;

  /// 弧線顏色；null 時用主題主色
  final Color? color;

  /// 軌道顏色；null 時用 [kSpinnerTrack]（深色底上會自動改為半透明白）
  final Color? trackColor;
  final String? semanticsLabel;

  @override
  State<AppSpinner> createState() => _AppSpinnerState();
}

class _AppSpinnerState extends State<AppSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 減少動態效果：不旋轉，停在固定角度
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl.stop();
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? TmPalette.of(context).primary;
    // 白色弧線（按鈕上）配半透明白軌道，其餘用淺青綠軌道
    final track = widget.trackColor ??
        (color.computeLuminance() > 0.8
            ? Colors.white.withValues(alpha: 0.3)
            : kSpinnerTrack);
    return Semantics(
      label: widget.semanticsLabel,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: RepaintBoundary(
          child: CustomPaint(
            painter: _RingPainter(
              rotation: _ctrl,
              value: null,
              color: color,
              track: track,
              strokeWidth: widget.strokeWidth,
            ),
          ),
        ),
      ),
    );
  }
}

// ── AppProgressRing：有百分比的環形進度 ──────────────────────────────────────

class AppProgressRing extends StatelessWidget {
  const AppProgressRing({
    super.key,
    required this.value,
    this.size = 92,
    this.strokeWidth = 10,
    this.child,
  });

  /// 0–1；null 表示不定進度（改顯示旋轉弧線）
  final double? value;
  final double size;
  final double strokeWidth;

  /// 中央內容（通常是百分比文字）
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final v = value;
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (v == null)
            AppSpinner(
                size: size, strokeWidth: strokeWidth, trackColor: p.track)
          else
            TweenAnimationBuilder<double>(
              tween: Tween(end: v.clamp(0.0, 1.0)),
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 300),
              curve: Curves.easeOut,
              builder: (context, t, _) => CustomPaint(
                size: Size.square(size),
                painter: _RingPainter(
                  rotation: null,
                  value: t,
                  color: p.primary,
                  track: p.track,
                  strokeWidth: strokeWidth,
                ),
              ),
            ),
          if (child != null) child!,
        ],
      ),
    );
  }
}

/// 圓環：[value] 為 null 時畫 1/4 圈旋轉弧線，否則從 12 點鐘方向畫到 value
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.rotation,
    required this.value,
    required this.color,
    required this.track,
    required this.strokeWidth,
  }) : super(repaint: rotation);

  final Animation<double>? rotation;
  final double? value;
  final Color color;
  final Color track;
  final double strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2;
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: center, radius: radius);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, stroke..color = track);

    final v = value;
    if (v != null) {
      if (v <= 0) return;
      canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * v, false,
          stroke..color = color);
      return;
    }
    final start = -math.pi / 2 + 2 * math.pi * (rotation?.value ?? 0);
    canvas.drawArc(rect, start, math.pi * 0.55, false, stroke..color = color);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value ||
      old.color != color ||
      old.track != track ||
      old.strokeWidth != strokeWidth;
}

// ── TopLoadingLine：頁面最上緣的細進度線 ─────────────────────────────────────

class TopLoadingLine extends StatefulWidget {
  const TopLoadingLine({super.key, this.height = 5, this.trackColor});

  final double height;

  /// 軌道顏色；null 時用主題的進度軌道色
  final Color? trackColor;

  @override
  State<TopLoadingLine> createState() => _TopLoadingLineState();
}

class _TopLoadingLineState extends State<TopLoadingLine>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ctrl
        ..stop()
        ..value = 0.5; // 停在中間，看得出「正在載入」
    } else if (!_ctrl.isAnimating) {
      _ctrl.repeat();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return Semantics(
      label: '載入中',
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: ColoredBox(
          color: widget.trackColor ?? p.track,
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, _) => CustomPaint(
              painter: _SlidingBarPainter(
                t: _ctrl.value,
                colors: [p.primaryBright.withValues(alpha: 0.6), p.primaryBright],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 40% 寬的漸層條，由左側外面滑到右側外面
class _SlidingBarPainter extends CustomPainter {
  _SlidingBarPainter({required this.t, required this.colors});
  final double t;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width * 0.4;
    final left = -w + (size.width + w) * t;
    final rect = Rect.fromLTWH(left, 0, w, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(size.height / 2)),
      Paint()..shader = LinearGradient(colors: colors).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_SlidingBarPainter old) => old.t != t;
}

// ── 骨架畫面 ──────────────────────────────────────────────────────────────────

/// 讓子元件裡的 [SkeletonBox] 一起閃爍；減少動態效果時只顯示底色
class SkeletonShimmer extends StatelessWidget {
  const SkeletonShimmer({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark ? const Color(0xFF26302D) : kSkeletonBase;
    final highlight = dark ? const Color(0xFF34403C) : kSkeletonHighlight;
    final content = Semantics(label: '載入中', child: child);
    if (MediaQuery.disableAnimationsOf(context)) {
      return ColorFiltered(
        colorFilter: ColorFilter.mode(base, BlendMode.srcIn),
        child: content,
      );
    }
    return Shimmer.fromColors(
      baseColor: base,
      highlightColor: highlight,
      period: const Duration(milliseconds: 1300),
      child: content,
    );
  }
}

/// 骨架方塊（顏色由外層 [SkeletonShimmer] 決定）
class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = 8,
  });

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(radius),
        ),
      );
}

/// 骨架卡片：真正的厚度卡片外框，裡面的 [SkeletonBox] 閃爍，
/// 版面與載入後的卡片一致
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => ThickCard(
        padding: padding,
        margin: margin,
        child: SkeletonShimmer(child: child),
      );
}
