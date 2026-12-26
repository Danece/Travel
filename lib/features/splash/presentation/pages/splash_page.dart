import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/theme/app_tokens.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 載入畫面（App 內，接在原生啟動畫面之後）
// ══════════════════════════════════════════════════════════════════════════════
//
// 深青綠斜向漸層底＋淡白裝飾圓；中央是米色圓角底上的印章 Logo，
// 外圍一圈慢轉虛線環＋一段金色弧線；下方「旅途」、TRAVELMARK、
// 金色細進度條與「正在整理你的足跡…」，底部顯示版本。
//
// 進場：Logo → 名稱 → 英文副標 → 進度條與文字依序浮現（一次編排好的進場，
// 不是各自零散的小動畫）。總長約 2.6 秒後進入首頁。
// 系統開啟「減少動態效果」：直接顯示終態（不轉、不浮動、不錯開），1.2 秒後進入首頁。

/// 進入首頁前停留的時間
const Duration kSplashDuration = Duration(milliseconds: 2600);
const Duration kSplashDurationReducedMotion = Duration(milliseconds: 1200);

class SplashPage extends StatefulWidget {
  const SplashPage({super.key});

  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  /// 進場編排（一次）＋進度條
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: kSplashDuration,
  );

  /// 環的持續旋轉與 Logo 浮動（循環）
  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  String _versionText = '';
  bool _started = false;

  @override
  void initState() {
    super.initState();
    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _versionText = 'v${info.version}');
    }).catchError((_) {});
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) {
      // 直接顯示終態
      _intro.value = 1;
      Future.delayed(kSplashDurationReducedMotion, _goHome);
    } else {
      // 等第一幀畫完才開始，動畫從使用者看到畫面的瞬間起算
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _loop.repeat();
        _intro.forward().whenComplete(_goHome);
      });
    }
  }

  void _goHome() {
    if (mounted) context.go('/');
  }

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  /// 進場區間 [start, end]（佔總長的比例）的淡入＋上移
  Widget _reveal(double start, double end, Widget child) {
    final curve = CurvedAnimation(
      parent: _intro,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: curve,
      child: child,
      builder: (_, child) => Opacity(
        opacity: curve.value,
        child: Transform.translate(
          offset: Offset(0, 12 * (1 - curve.value)),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final size = MediaQuery.sizeOf(context);

    return Scaffold(
      key: const Key('splash'),
      body: DecoratedBox(
        decoration: const BoxDecoration(
          // 160° 斜向：#0A8C7C → #00473F
          gradient: LinearGradient(
            begin: Alignment(-0.34, -1),
            end: Alignment(0.34, 1),
            colors: [TmColors.primaryBright, TmColors.primaryDark],
          ),
        ),
        child: Stack(
          children: [
            // ── 淡白裝飾圓 ────────────────────────────────────────────────
            Positioned(
              top: -60,
              right: -30,
              child: _DecorCircle(size: 140),
            ),
            Positioned(
              bottom: -86,
              left: -70,
              child: _DecorCircle(size: 200),
            ),
            Positioned(
              top: size.height * 0.75,
              right: 24,
              child: _DecorCircle(size: 72),
            ),

            // ── 主體 ─────────────────────────────────────────────────────
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _reveal(0.0, 0.22, _LogoBadge(loop: _loop)),
                  const SizedBox(height: 26),
                  _reveal(
                    0.12,
                    0.34,
                    const Padding(
                      // letterSpacing 會在最後一字後多留空白，左側補回讓視覺置中
                      padding: EdgeInsets.only(left: 10),
                      child: Text(
                        kAppName,
                        style: TextStyle(
                          fontSize: 36,
                          fontWeight: FontWeight.w900,
                          color: Colors.white,
                          letterSpacing: 10,
                          fontFamilyFallback: kSerifFontFallback,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  _reveal(
                    0.2,
                    0.42,
                    Text(
                      kAppNameLatin,
                      style: TextStyle(
                        fontSize: 13,
                        letterSpacing: 4,
                        color: Colors.white.withValues(alpha: 0.8),
                      ),
                    ),
                  ),
                  const SizedBox(height: 44),
                  _reveal(
                    0.28,
                    0.5,
                    _GoldProgressBar(progress: _intro),
                  ),
                  const SizedBox(height: 12),
                  _reveal(
                    0.32,
                    0.54,
                    Text(
                      l10n.splashLoadingText,
                      style: TextStyle(
                        fontSize: 13,
                        letterSpacing: 3,
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── 底部版本 ─────────────────────────────────────────────────
            Positioned(
              left: 0,
              right: 0,
              bottom: 32 + MediaQuery.paddingOf(context).bottom,
              child: _reveal(
                0.4,
                0.6,
                Text(
                  _versionText,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 1.5,
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── Logo：米色圓角底＋印章，外圍虛線環與金色弧線 ─────────────────────────────

class _LogoBadge extends StatelessWidget {
  const _LogoBadge({required this.loop});
  final Animation<double> loop;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      height: 150,
      child: AnimatedBuilder(
        animation: loop,
        builder: (context, child) {
          final t = loop.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              // 慢轉虛線環（約 8 秒一圈）：每個循環剛好轉 11 個虛線間距，
              // 循環接回起點時看不出跳動
              Transform.rotate(
                angle: 2 * math.pi * t * 11 / 38,
                child: const CustomPaint(
                  size: Size.square(150),
                  painter: _DashedRingPainter(),
                ),
              ),
              // 金色弧線（2.4 秒一圈）
              Transform.rotate(
                angle: 2 * math.pi * t,
                child: const CustomPaint(
                  size: Size.square(130),
                  painter: _ArcRingPainter(),
                ),
              ),
              // Logo 上下浮動 ±8dp
              Transform.translate(
                offset: Offset(0, -8 * math.sin(math.pi * t)),
                child: child,
              ),
            ],
          );
        },
        child: Container(
          width: 92,
          height: 92,
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(25),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [TmColors.paper, Color(0xFFEFE5CC)],
            ),
          ),
          child: Image.asset(kLogoStampAsset, excludeFromSemantics: true),
        ),
      ),
    );
  }
}

class _DashedRingPainter extends CustomPainter {
  const _DashedRingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(3);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..color = Colors.white.withValues(alpha: 0.5);
    const dashes = 38;
    const sweep = 2 * math.pi / dashes;
    for (var i = 0; i < dashes; i++) {
      canvas.drawArc(rect, i * sweep, sweep * 0.25, false, paint);
    }
  }

  @override
  bool shouldRepaint(_DashedRingPainter old) => false;
}

class _ArcRingPainter extends CustomPainter {
  const _ArcRingPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(2.5);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, 0, 2 * math.pi, false,
        paint..color = Colors.white.withValues(alpha: 0.18));
    canvas.drawArc(rect, -math.pi / 2, math.pi * 0.42, false,
        paint..color = const Color(0xFFF5A623));
  }

  @override
  bool shouldRepaint(_ArcRingPainter old) => false;
}

// ── 金色細進度條：寬 180、高 10，填色隨進場時間增加 ────────────────────────────

class _GoldProgressBar extends StatelessWidget {
  const _GoldProgressBar({required this.progress});
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 180,
      height: 10,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
            color: Colors.white.withValues(alpha: 0.4), width: 1.5),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: AnimatedBuilder(
          animation: progress,
          builder: (_, __) => Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              // 5% 起跳，跟著進場推進到滿格
              widthFactor:
                  0.05 + 0.95 * Curves.easeInOut.transform(progress.value),
              heightFactor: 1,
              child: const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFFFFD27A), Color(0xFFF5A623)],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DecorCircle extends StatelessWidget {
  const _DecorCircle({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Colors.white.withValues(alpha: 0.1),
        ),
      );
}
