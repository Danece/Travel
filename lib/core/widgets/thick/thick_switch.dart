import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import '../../theme/thick_shape.dart';

// ── ThickSwitch：開關（54×32、底邊 3.5dp、白色圓鈕 21dp） ─────────────────────
//
// 關：#DDE7E3 底、borderStrong 外框；開：主色底、primaryDark 外框。

class ThickSwitch extends StatelessWidget {
  const ThickSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.semanticsLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? semanticsLabel;

  static const double width = 54;
  static const double height = 32;
  static const double knob = 21;
  static const double bottomWidth = 3.5;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final enabled = onChanged != null;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final edge = value ? p.primaryDark : p.borderStrong;

    return Semantics(
      toggled: value,
      enabled: enabled,
      label: semanticsLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged!(!value) : null,
        child: Opacity(
          opacity: enabled ? 1 : 0.5,
          child: AnimatedContainer(
            duration: duration,
            width: width,
            height: height,
            padding: const EdgeInsets.fromLTRB(4, 2, 4, bottomWidth + 1),
            decoration: ShapeDecoration(
              color: value ? p.primary : const Color(0xFFDDE7E3),
              shape: ThickShape(
                side: BorderSide(color: edge, width: TmThickness.side),
                radius: height / 2,
                bottomWidth: bottomWidth,
              ),
            ),
            child: AnimatedAlign(
              duration: duration,
              curve: Curves.easeOut,
              alignment: value ? Alignment.centerRight : Alignment.centerLeft,
              child: Container(
                width: knob,
                height: knob,
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  border:
                      Border.all(color: edge.withValues(alpha: 0.35), width: 1),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
