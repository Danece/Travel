import 'package:flutter/material.dart';

import '../../theme/app_tokens.dart';
import '../../theme/thick_shape.dart';

// ── StatusChip：狀態小標籤（高 22、1.5dp 外框 + 2.5dp 底邊、全圓角） ─────────────
//
//   ok   已到達（綠，前綴勾勾）
//   info 來自標記
//   warn 略過
//   run  進行中
//   gray 自動、已完成

enum StatusChipKind { ok, info, warn, run, gray }

class StatusChip extends StatelessWidget {
  const StatusChip({
    super.key,
    required this.label,
    this.kind = StatusChipKind.gray,
    this.icon,
  });

  final String label;
  final StatusChipKind kind;

  /// 前綴圖示；null 時 ok 顯示勾勾，其餘不顯示
  final IconData? icon;

  /// （底色、外框、文字）
  static (Color, Color, Color) colorsOf(StatusChipKind kind) => switch (kind) {
        StatusChipKind.ok => (
            const Color(0xFFDDF3E4),
            const Color(0xFF8CC7A1),
            const Color(0xFF1E6B3A),
          ),
        StatusChipKind.info => (
            const Color(0xFFE3F1ED),
            const Color(0xFFB9D8D0),
            TmColors.primaryDark,
          ),
        StatusChipKind.warn => (
            const Color(0xFFFCE4DF),
            const Color(0xFFE7A89B),
            const Color(0xFFA32A17),
          ),
        StatusChipKind.run => (
            const Color(0xFFFFF1D6),
            const Color(0xFFE8C47A),
            const Color(0xFF8A5A00),
          ),
        StatusChipKind.gray => (
            const Color(0xFFEEF2F0),
            const Color(0xFFC9D3CF),
            TmColors.muted,
          ),
      };

  @override
  Widget build(BuildContext context) {
    final (bg, border, fg) = colorsOf(kind);
    final prefix =
        icon ?? (kind == StatusChipKind.ok ? Icons.check_rounded : null);
    return Container(
      height: 22,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 1),
      decoration: ShapeDecoration(
        color: bg,
        shape: ThickShape.chip(border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (prefix != null) ...[
            Icon(prefix, size: 13, color: fg),
            const SizedBox(width: 3),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: 12,
              height: 1.1,
              fontWeight: FontWeight.w700,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}
