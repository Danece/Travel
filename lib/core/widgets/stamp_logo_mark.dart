import 'package:flutter/material.dart';

import '../theme/app_tokens.dart';

// ══════════════════════════════════════════════════════════════════════════════
// StampLogoMark：「旅途」印章標誌（分享圖片用）
// ══════════════════════════════════════════════════════════════════════════════
//
// 分享卡片會在畫面外即時截圖，圖片資源可能來不及解碼而變成空白，
// 所以這裡用形狀＋文字畫出印章：深青綠底、內側白框、直排白色「旅途」，略微傾斜。
// 顏色寫死，不讀 Theme（截圖不受深色模式影響）。

class StampLogoMark extends StatelessWidget {
  const StampLogoMark({
    super.key,
    this.size = 40,
    this.color = TmColors.primary,
    this.inkColor = Colors.white,
  });

  final double size;

  /// 印章底色
  final Color color;

  /// 白框與字的顏色
  final Color inkColor;

  @override
  Widget build(BuildContext context) {
    final inset = size * 0.09;
    final glyph = size * 0.30;
    final text = TextStyle(
      color: inkColor,
      fontSize: glyph,
      height: 1.05,
      fontWeight: FontWeight.w900,
      fontFamilyFallback: kSerifFontFallback,
      decoration: TextDecoration.none,
    );
    return Transform.rotate(
      angle: -0.05,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(size * 0.08),
        ),
        padding: EdgeInsets.all(inset),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: inkColor, width: size * 0.035),
          ),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [Text('旅', style: text), Text('途', style: text)],
            ),
          ),
        ),
      ),
    );
  }
}
