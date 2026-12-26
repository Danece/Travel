import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../../core/theme/app_tokens.dart';
import '../../../../../core/theme/thick_shape.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 疊加標記：圖釘（pin）、橫向卷軸（scroll）、叢集徽章、載入中灰色剪影
// ══════════════════════════════════════════════════════════════════════════════
//
// 每個標記是一個固定大小的方塊，方塊內的「錨點」（圖釘針尖／卷軸小點）
// 位置固定，由 [OverlayMarkerGeometry] 描述；圖層把錨點對準座標即可。
// 點擊範圍：圖片與標籤本身（皆 ≥ 44dp），空白處讓給地圖。

const kPinAsset = 'assets/images/marker_pin.png';
const kScrollAsset = 'assets/images/marker_scroll.png';

/// 選取波紋（水藍）
const _rippleColor = Color(0xFF1E88E5);

/// 卷軸標記的紅點
const _scrollDotColor = Color(0xFFC9302C);

/// 卷軸文字（一般／發光時）
const _scrollInk = Color(0xFF3A2412);
const _scrollInkDim = Color(0xFF5A3412);
const _scrollInkHot = Color(0xFFE0540A);

/// 標記方塊大小與錨點位置
class OverlayMarkerGeometry {
  const OverlayMarkerGeometry(this.size, this.anchor);
  final Size size;
  final Offset anchor;
}

// ── 圖釘 ──────────────────────────────────────────────────────────────────────
//
// 大小比照原本的標準地圖針（標籤＋圖釘總高約 68dp）：
// 圖片 150×192 顯示為 30×38.4，針尖在影像 (137,191) → 顯示座標約 (27.4, 38.2)。
// 釘帽中心約在影像 (45,45) → 顯示 (9,9)，名稱標籤置中在釘帽上方，間隔 5dp。

const _pinW = 30.0, _pinH = 38.4;
const _pinTip = Offset(137 / 150 * _pinW, 191 / 192 * _pinH);
const _pinHeadX = 45 / 150 * _pinW;
const _pinLabelGap = 5.0;
const pinGeometry = OverlayMarkerGeometry(Size(130, 96), Offset(85, 90));

/// 標記名稱最多顯示幾個字（超過以「…」截斷）
String overlayLabel(String title, {int max = 5}) {
  final chars = title.trim().characters;
  return chars.length <= max ? chars.toString() : '${chars.take(max)}…';
}

class PinMarker extends StatelessWidget {
  const PinMarker({
    super.key,
    required this.title,
    required this.selected,
    required this.ripple,
    required this.onTap,
  });

  final String title;
  final bool selected;

  /// 0–1 循環的波紋進度；null＝不播（減少動態效果或未選取）
  final double? ripple;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = pinGeometry;
    final pinLeft = g.anchor.dx - _pinTip.dx;
    final pinTop = g.anchor.dy - _pinTip.dy;
    final headX = pinLeft + _pinHeadX;

    Widget pin = Image.asset(kPinAsset,
        width: _pinW, height: _pinH, filterQuality: FilterQuality.medium);
    if (selected) {
      // 選取中略微提亮
      pin = ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          1.12, 0, 0, 0, 14, //
          0, 1.12, 0, 0, 14,
          0, 0, 1.12, 0, 14,
          0, 0, 0, 1, 0,
        ]),
        child: pin,
      );
    }

    return SizedBox.fromSize(
      size: g.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 地面陰影（針尖下方的小橢圓）
          Positioned(
            left: g.anchor.dx - 7,
            top: g.anchor.dy - 2,
            child: Container(
              width: 14,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.25),
                borderRadius: const BorderRadius.all(Radius.elliptical(7, 2)),
              ),
            ),
          ),
          if (ripple != null)
            Positioned(
              left: g.anchor.dx,
              top: g.anchor.dy,
              child: CustomPaint(painter: _RipplePainter(ripple!)),
            ),
          // 圖釘縮小後不足 44dp：以圖釘中心擴大一塊 44×44 的點擊區
          Positioned(
            left: pinLeft + _pinW / 2 - 22,
            top: pinTop + _pinH / 2 - 22,
            width: 44,
            height: 44,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
            ),
          ),
          Positioned(
            left: pinLeft,
            top: pinTop,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: pin,
            ),
          ),
          // 名稱標籤：底部尖角指向釘帽，與釘帽間隔 8dp
          Positioned(
            left: headX - 55,
            width: 110,
            bottom: g.size.height - pinTop + _pinLabelGap,
            child: Align(
              alignment: Alignment.bottomCenter,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onTap,
                child: _PinLabel(text: overlayLabel(title)),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PinLabel extends StatelessWidget {
  const _PinLabel({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    const primary = TmColors.primary;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          constraints: const BoxConstraints(minHeight: 22, minWidth: 30),
          padding: const EdgeInsets.fromLTRB(7, 2, 7, 3),
          decoration: const ShapeDecoration(
            color: Colors.white,
            shape: ThickShape(
              side: BorderSide(color: primary, width: 1.5),
              radius: 6,
              bottomWidth: 2.5,
              bottomColor: primary,
            ),
          ),
          // 不可設 alignment：Container 會因此撐滿可用寬度，標籤就不再貼合文字
          child: Text(
            text,
            maxLines: 1,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFF161D1B),
              height: 1.2,
            ),
          ),
        ),
        // 指向圖釘的小菱形尖角（與標籤底邊同色）
        Transform.translate(
          offset: const Offset(0, -3),
          child: Transform.rotate(
            angle: math.pi / 4,
            child: Container(
              width: 7,
              height: 7,
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border(
                  right: BorderSide(color: primary, width: 2.2),
                  bottom: BorderSide(color: primary, width: 2.2),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 三圈水藍橢圓波紋：16×6.5 起（配合縮小後的圖釘），放大到 6 倍並淡出；每圈相隔 1/3 週期
class _RipplePainter extends CustomPainter {
  _RipplePainter(this.t);
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 3; i++) {
      final p = (t - i * 0.55 / 1.7) % 1.0;
      final scale = 1 + 5 * p;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = _rippleColor.withValues(alpha: 0.9 * (1 - p));
      canvas.drawOval(
        Rect.fromCenter(
            center: Offset.zero, width: 16 * scale, height: 6.5 * scale),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_RipplePainter old) => old.t != t;
}

// ── 橫向卷軸 ──────────────────────────────────────────────────────────────────
//
// 沒有桿子：座標上只有紅色小點，卷軸懸浮在小點上方。
// 大小比照原本的標準地圖針：卷軸 88×32、懸浮 14dp，總高約 55dp。

const _scrollW = 88.0, _scrollH = 32.0;
const _scrollLift = 14.0;
const scrollGeometry = OverlayMarkerGeometry(Size(100, 58), Offset(50, 52));

class ScrollMarker extends StatelessWidget {
  const ScrollMarker({
    super.key,
    required this.title,
    required this.float,
    required this.unfold,
    required this.glow,
    required this.onTap,
  });

  final String title;

  /// 上下浮動位移（dp，±3）
  final double float;

  /// 展開比例 0–1（scaleX）
  final double unfold;

  /// 文字發光強度 0–1；null＝未選取
  final double? glow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = scrollGeometry;
    final text = overlayLabel(title);
    final short = text.characters.length <= 4;
    final g01 = glow;
    final ink = g01 == null
        ? _scrollInk
        : Color.lerp(_scrollInkDim, _scrollInkHot, g01)!;

    return SizedBox.fromSize(
      size: g.size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // 小點下方的淡橢圓陰影
          Positioned(
            left: g.anchor.dx - 6,
            top: g.anchor.dy + 1,
            child: Container(
              width: 12,
              height: 4,
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.18),
                borderRadius: const BorderRadius.all(Radius.elliptical(6, 2)),
              ),
            ),
          ),
          // 座標上的紅點（直徑 6，白邊 1.5）
          Positioned(
            left: g.anchor.dx - 4.5,
            top: g.anchor.dy - 4.5,
            child: Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(
                color: _scrollDotColor,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
            ),
          ),
          // 卷軸：底部在小點上方 14dp，緩慢浮動；由中間向兩側展開
          Positioned(
            left: g.anchor.dx - _scrollW / 2,
            top: g.anchor.dy - _scrollLift - _scrollH + float,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Transform(
                alignment: Alignment.center,
                transform: Matrix4.diagonal3Values(unfold, 1, 1),
                child: SizedBox(
                  width: _scrollW,
                  height: _scrollH,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Image.asset(kScrollAsset,
                          width: _scrollW,
                          height: _scrollH,
                          filterQuality: FilterQuality.medium),
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2),
                        child: Text(
                          text,
                          maxLines: 1,
                          style: TextStyle(
                            fontFamilyFallback: kSerifFontFallback,
                            fontSize: short ? 11 : 9,
                            fontWeight: FontWeight.w900,
                            color: ink,
                            letterSpacing: short ? 0.5 : 0,
                            shadows: g01 == null
                                ? null
                                : [
                                    Shadow(
                                      color: TmColors.glowGold
                                          .withValues(alpha: 0.4 + 0.6 * g01),
                                      blurRadius: 1 + 4 * g01,
                                    ),
                                    Shadow(
                                      color: TmColors.glowOrange
                                          .withValues(alpha: 0.8 * g01),
                                      blurRadius: 4 + 7 * g01,
                                    ),
                                  ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // 小點本身也可點（擴大到 44dp）
          Positioned(
            left: g.anchor.dx - 22,
            top: g.anchor.dy - 22,
            width: 44,
            height: 30,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
            ),
          ),
        ],
      ),
    );
  }
}

// ── 叢集徽章 ──────────────────────────────────────────────────────────────────

const clusterGeometry = OverlayMarkerGeometry(Size(44, 44), Offset(22, 22));

class ClusterBadge extends StatelessWidget {
  const ClusterBadge({super.key, required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox.fromSize(
        size: clusterGeometry.size,
        child: Center(
          child: Semantics(
            button: true,
            label: '$count 個標記，點一下放大',
            excludeSemantics: true,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: const ShapeDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [TmColors.primaryBright, TmColors.primary],
                  ),
                  shape: ThickShape(
                    side: BorderSide(color: TmColors.primaryDark, width: 1.5),
                    radius: 18,
                    bottomWidth: 4,
                    bottomColor: TmColors.primaryDark,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w900,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

// ── 載入中灰色剪影 ────────────────────────────────────────────────────────────

class GhostPin extends StatelessWidget {
  const GhostPin({super.key, required this.opacity});
  final double opacity;

  @override
  Widget build(BuildContext context) => Opacity(
        opacity: opacity,
        child: ColorFiltered(
          colorFilter:
              const ColorFilter.mode(Color(0xFF9DB3AB), BlendMode.srcIn),
          child: Image.asset(kPinAsset, width: 26, height: 33),
        ),
      );
}
