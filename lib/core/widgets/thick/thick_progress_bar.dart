import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';

// ── ThickProgressBar：進度條 ──────────────────────────────────────────────────
//
// 高 10–12、全圓角；軌道 track + 1.5dp border 外框；
// 填色預設為主色水平漸層，圖表長條（花費分類／每日）用 [ThickProgressBar.chart]。
// 數值變化時平滑過渡；「減少動態效果」開啟時直接跳到終值。

class ThickProgressBar extends StatelessWidget {
  const ThickProgressBar({
    super.key,
    required this.value,
    this.height = 11,
    this.gradient,
    this.semanticsLabel,
  });

  /// 圖表長條用的藍色漸層
  static const LinearGradient chart = LinearGradient(
    colors: [TmColors.chartBright, TmColors.chartDeep],
  );

  /// 0–1；超出範圍會被夾住
  final double value;
  final double height;

  /// 填色；null 時用主題的進度漸層
  final Gradient? gradient;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final target = value.isNaN ? 0.0 : value.clamp(0.0, 1.0);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Semantics(
      label: semanticsLabel,
      value: '${(target * 100).round()}%',
      child: Container(
        height: height,
        decoration: ShapeDecoration(
          color: p.track,
          shape: StadiumBorder(
            side: BorderSide(color: p.border, width: TmThickness.side),
          ),
        ),
        padding: const EdgeInsets.all(TmThickness.side),
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: target),
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 450),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Align(
            alignment: Alignment.centerLeft,
            child: FractionallySizedBox(
              widthFactor: v,
              heightFactor: 1,
              child: v <= 0
                  ? null
                  : DecoratedBox(
                      decoration: ShapeDecoration(
                        gradient: gradient ?? p.progressGradient,
                        shape: const StadiumBorder(),
                      ),
                    ),
            ),
          ),
        ),
      ),
    );
  }
}
