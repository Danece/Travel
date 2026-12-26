import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import '../../theme/thick_shape.dart';

// ── ThickSegmented：分段選擇（外觀、語言、旅程規劃／紀錄、分享版型） ─────────────
//
// 外框厚度同輸入框（1.5dp + 4dp 底邊）；選取段 = chipSelected 底 + 粗體深色字。

class ThickSegment<T> {
  const ThickSegment({required this.value, required this.label, this.key});
  final T value;
  final String label;

  /// 測試用的 key（套在該段的點擊區）
  final Key? key;
}

class ThickSegmented<T> extends StatelessWidget {
  const ThickSegmented({
    super.key,
    required this.segments,
    required this.selected,
    required this.onChanged,
  });

  final List<ThickSegment<T>> segments;
  final T selected;
  final ValueChanged<T>? onChanged;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);

    return Container(
      padding: const EdgeInsets.fromLTRB(
          4, 4, 4, 4 + TmThickness.fieldBottom - TmThickness.side),
      decoration: ShapeDecoration(
        color: p.field,
        shape: ThickShape(
          side: BorderSide(color: p.border, width: TmThickness.side),
          radius: TmRadius.field,
          bottomWidth: TmThickness.fieldBottom,
          bottomColor: p.borderStrong,
        ),
      ),
      child: Row(
        children: [
          for (final s in segments)
            Expanded(
              child: Semantics(
                selected: s.value == selected,
                button: true,
                child: InkWell(
                  key: s.key,
                  borderRadius: BorderRadius.circular(TmRadius.field - 4),
                  onTap: onChanged == null ? null : () => onChanged!(s.value),
                  child: AnimatedContainer(
                    duration: duration,
                    height: 38,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: s.value == selected
                          ? p.chipSelected
                          : Colors.transparent,
                      borderRadius: BorderRadius.circular(TmRadius.field - 4),
                    ),
                    child: Text(
                      s.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: s.value == selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: s.value == selected
                            ? p.primaryDark
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
