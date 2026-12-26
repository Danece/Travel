import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import '../../theme/thick_shape.dart';

// ── ThickButton：厚度按鈕 ──────────────────────────────────────────────────────
//
// 四種樣式：
//   primary   主按鈕：主色底、白字、primaryDark 外框與 5dp 底邊、頂部光澤
//   secondary 次按鈕：白底、主色字、主色外框與 4dp 底邊
//   quick     快捷按鈕（首頁快速入口）：白底、上圖示下文字、深色底邊
//   fab       浮動按鈕：同主按鈕，圓角較大
//
// 互動：
//   - 按下時整顆「面」下沉、底邊縮到 2dp（約 100ms），底部位置不變
//   - 點擊時有一圈向外擴散的光環（約 500ms）
//   - 系統開啟「減少動態效果」時兩者都不播，直接顯示終態

enum ThickButtonVariant { primary, secondary, quick, fab }

class ThickButton extends StatefulWidget {
  const ThickButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.variant = ThickButtonVariant.primary,
    this.minHeight = 48,
    this.padding = const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
    this.tooltip,
  });

  /// 快捷按鈕：上圖示、下文字（首頁快速入口，高約 88）
  factory ThickButton.quick({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    double height = 88,
  }) =>
      ThickButton(
        key: key,
        onPressed: onPressed,
        variant: ThickButtonVariant.quick,
        minHeight: height,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: _QuickContent(icon: icon, label: label),
      );

  /// 圖示 + 文字（橫排）
  factory ThickButton.icon({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
    ThickButtonVariant variant = ThickButtonVariant.primary,
  }) =>
      ThickButton(
        key: key,
        onPressed: onPressed,
        variant: variant,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20),
            const SizedBox(width: 8),
            Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
          ],
        ),
      );

  final VoidCallback? onPressed;
  final Widget child;
  final ThickButtonVariant variant;
  final double minHeight;
  final EdgeInsetsGeometry padding;
  final String? tooltip;

  @override
  State<ThickButton> createState() => _ThickButtonState();
}

class _ThickButtonState extends State<ThickButton>
    with SingleTickerProviderStateMixin {
  bool _pressed = false;
  late final AnimationController _ring =
      AnimationController(vsync: this, duration: TmDurations.ring);

  @override
  void dispose() {
    _ring.dispose();
    super.dispose();
  }

  void _handleTap() {
    if (!MediaQuery.disableAnimationsOf(context)) _ring.forward(from: 0);
    widget.onPressed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final enabled = widget.onPressed != null;

    final (ThickShape base, Color bg, Color fg) = switch (widget.variant) {
      _ when !enabled => (
          ThickShape(
            side: BorderSide(color: p.border, width: TmThickness.side),
            radius: TmRadius.button,
            bottomWidth: TmThickness.secondaryBottom,
            bottomColor: p.borderStrong,
          ),
          p.track,
          p.muted,
        ),
      ThickButtonVariant.primary => (
          ThickShape.primaryButton(p),
          p.primary,
          Colors.white
        ),
      ThickButtonVariant.fab => (
          ThickShape.primaryButton(p, radius: TmRadius.card),
          p.primary,
          Colors.white,
        ),
      ThickButtonVariant.secondary => (
          ThickShape.secondaryButton(p),
          p.field,
          p.primary
        ),
      ThickButtonVariant.quick => (
          ThickShape.quickButton(p),
          p.field,
          p.primary
        ),
    };

    final textStyle = DefaultTextStyle.of(context).style.copyWith(
          color: fg,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        );

    Widget button = TweenAnimationBuilder<double>(
      tween: Tween(end: _pressed && enabled ? 1 : 0),
      duration: reduceMotion ? Duration.zero : TmDurations.press,
      curve: Curves.easeOut,
      builder: (context, t, child) {
        // 下沉量 = 原底邊 − 2dp；面往下移、底邊變細，底部位置不變
        final drop =
            math.max(base.bottomWidth - TmThickness.pressedBottom, 0.0) * t;
        final shape =
            base.copyWith(bottomWidth: base.bottomWidth - drop, sink: drop);
        return Material(
          color: bg,
          shape: shape,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: shape,
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.white.withValues(alpha: 0.06),
            onTap: enabled ? _handleTap : null,
            onHighlightChanged: (v) => setState(() => _pressed = v),
            child: Transform.translate(offset: Offset(0, drop), child: child),
          ),
        );
      },
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: widget.minHeight),
        child: Padding(
          // 底邊厚度另外加在下方，內容在「面」上垂直置中
          padding: widget.padding.add(
              EdgeInsets.only(bottom: base.bottomWidth - TmThickness.side)),
          child: Center(
            widthFactor: 1,
            child: IconTheme.merge(
              data: IconThemeData(color: fg),
              child: DefaultTextStyle(
                style: textStyle,
                textAlign: TextAlign.center,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );

    // 擴散光環：畫在按鈕外側，不影響版面
    button = CustomPaint(
      foregroundPainter: _RingPainter(
        animation: _ring,
        color: widget.variant == ThickButtonVariant.secondary ||
                widget.variant == ThickButtonVariant.quick
            ? p.primary
            : p.primaryBright,
        radius: base.radius,
      ),
      child: button,
    );

    if (widget.tooltip != null) {
      button = Tooltip(message: widget.tooltip!, child: button);
    }
    return button;
  }
}

class _QuickContent extends StatelessWidget {
  const _QuickContent({required this.icon, required this.label});
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 28),
        const SizedBox(height: 6),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: DefaultTextStyle.of(context).style.copyWith(
                fontSize: 13,
                color: Theme.of(context).colorScheme.onSurface,
              ),
        ),
      ],
    );
  }
}

/// 點擊光環：圓角矩形外擴 10dp 並淡出
class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.animation,
    required this.color,
    required this.radius,
  }) : super(repaint: animation);

  final Animation<double> animation;
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    if (t == 0 || t == 1) return;
    final eased = Curves.easeOut.transform(t);
    final spread = 10 * eased;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).inflate(spread),
        Radius.circular(radius + spread),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = color.withValues(alpha: 0.45 * (1 - eased)),
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.radius != radius;
}
