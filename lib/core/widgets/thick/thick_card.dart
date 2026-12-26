import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import '../../theme/thick_shape.dart';

// ── ThickCard：卡片（1.5dp 外框 + 5dp 深色底邊 + 頂部白色高光） ─────────────────
//
// 已決定：不要內層邊框、不要四角角標，只有外框與厚度。
// [padding] 是內容的內距；底邊厚度另外加在下方，內容不會壓到底邊。

class ThickCard extends StatelessWidget {
  const ThickCard({
    super.key,
    required this.child,
    this.onTap,
    this.onLongPress,
    this.padding = const EdgeInsets.all(16),
    this.color,
    this.margin = EdgeInsets.zero,
  });

  final Widget child;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final EdgeInsetsGeometry padding;

  /// 卡片底色；null 時用主題的卡片色
  final Color? color;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final shape = ThickShape.card(p);
    // 內容內距 + 底邊厚度（外框 1.5dp 已含在 padding 的視覺空間裡）
    final content = Padding(
      padding: padding.add(const EdgeInsets.only(
          bottom: TmThickness.cardBottom - TmThickness.side)),
      child: child,
    );
    return Padding(
      padding: margin,
      child: Material(
        color: color ?? p.surface,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: onTap == null && onLongPress == null
            ? content
            : InkWell(
                customBorder: shape,
                onTap: onTap,
                onLongPress: onLongPress,
                child: content,
              ),
      ),
    );
  }
}
