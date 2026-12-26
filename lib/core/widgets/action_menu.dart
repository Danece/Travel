import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';
import 'loading/app_loading.dart';

// ── 共用「⋮」選單 ─────────────────────────────────────────────────────────────
//
// 詳情頁 AppBar 與清單項目尾端共用。項目順序由本元件固定，各頁不得自行排列：
//
//   編輯 → 分享 → 頁面特有項目（依傳入順序）→（分隔線）刪除
//
// - 沒有提供 callback 的項目直接略過，其餘順序不變（例如沒有分享的頁面）
// - 刪除一律最後、紅色；刪除前的確認由呼叫端以 confirmDelete（共用對話框）處理
// - 項目 key：action-menu-edit / -share / -extra-<id> / -delete，方便測試

/// 頁面特有的選單項目（例如「旅後總結」「變更狀態」）
class ActionMenuExtra {
  const ActionMenuExtra({
    required this.id,
    required this.label,
    required this.icon,
    required this.onSelected,
  });

  /// 用於 key：`action-menu-extra-<id>`
  final String id;
  final String label;
  final IconData icon;
  final VoidCallback onSelected;
}

class ActionMenuButton extends StatelessWidget {
  const ActionMenuButton({
    super.key,
    this.onEdit,
    this.editLabel,
    this.onShare,
    this.shareLabel,
    this.extras = const [],
    this.onDelete,
    this.deleteLabel,
    this.enabled = true,
    this.busy = false,
    this.dense = false,
  });

  final VoidCallback? onEdit;

  /// 編輯的文字（預設「編輯」）
  final String? editLabel;
  final VoidCallback? onShare;

  /// 分享的文字（預設「分享」）
  final String? shareLabel;
  final List<ActionMenuExtra> extras;
  final VoidCallback? onDelete;

  /// 刪除的文字（預設「刪除」）
  final String? deleteLabel;

  /// false 時按鈕停用（例如刪除進行中）
  final bool enabled;

  /// true 時以轉圈圖示取代「⋮」並停用
  final bool busy;

  /// 清單項目尾端用的小尺寸
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);

    // 固定順序：編輯 → 分享 → 頁面特有項目 → 刪除
    final actions = <(String, VoidCallback)>[
      if (onEdit != null) ('edit', onEdit!),
      if (onShare != null) ('share', onShare!),
      for (final e in extras) ('extra-${e.id}', e.onSelected),
      if (onDelete != null) ('delete', onDelete!),
    ];
    final byId = {for (final (id, cb) in actions) id: cb};

    PopupMenuItem<String> item(String id, IconData icon, String label,
            {Color? color}) =>
        PopupMenuItem<String>(
          key: ValueKey('action-menu-$id'),
          value: id,
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 12),
              Text(label, style: color == null ? null : TextStyle(color: color)),
            ],
          ),
        );

    return PopupMenuButton<String>(
      tooltip: l10n.actionMore,
      enabled: enabled && !busy && actions.isNotEmpty,
      padding: dense ? EdgeInsets.zero : const EdgeInsets.all(8),
      iconSize: dense ? 20 : 24,
      icon: busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: AppSpinner(strokeWidth: 2))
          : const Icon(Icons.more_vert),
      onSelected: (id) => byId[id]?.call(),
      itemBuilder: (_) => [
        if (onEdit != null)
          item('edit', Icons.edit_outlined, editLabel ?? l10n.actionEdit),
        if (onShare != null)
          item('share', Icons.ios_share, shareLabel ?? l10n.actionShare),
        for (final e in extras) item('extra-${e.id}', e.icon, e.label),
        if (onDelete != null) ...[
          if (onEdit != null || onShare != null || extras.isNotEmpty)
            const PopupMenuDivider(),
          item('delete', Icons.delete_outline, deleteLabel ?? l10n.delete,
              color: Colors.red),
        ],
      ],
    );
  }
}
