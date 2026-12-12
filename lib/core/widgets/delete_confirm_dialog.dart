import 'package:flutter/material.dart';

import '../l10n/app_localizations.dart';

// ── 共用刪除確認對話框 ────────────────────────────────────────────────────────
//
// 全 App 的刪除一律先經過這個對話框，標題、內文格式、按鈕文案與樣式統一：
//   標題：「刪除旅程 / 地點 / 花費 / 標記 / 照片」
//   內文：「確定要刪除「名稱」嗎？」＋ 會一併刪除 / 保留的內容 ＋「此操作無法復原。」
//   按鈕：「取消」（文字按鈕）、「刪除」（紅色實心按鈕）
// 回傳 true 才表示使用者確認；按取消或點對話框外面都回傳 false。
// 本元件只負責確認，不執行任何刪除（刪除的資料行為由各頁原本的呼叫負責）。

/// 要刪除的對象種類（決定標題與連帶影響說明）
enum DeleteTarget { trip, stop, expense, marker, photo }

/// 顯示刪除確認對話框；[name] 為要刪除項目的名稱（沒有時省略）
Future<bool> confirmDelete(
  BuildContext context, {
  required DeleteTarget target,
  String? name,
}) async {
  final l10n = AppLocalizations.of(context);
  final (title, effect) = switch (target) {
    DeleteTarget.trip => (l10n.deleteTitleTrip, l10n.deleteEffectTrip),
    DeleteTarget.stop => (l10n.deleteTitleStop, l10n.deleteEffectStop),
    DeleteTarget.expense => (l10n.deleteTitleExpense, l10n.deleteEffectExpense),
    DeleteTarget.marker => (l10n.deleteTitleMarker, l10n.deleteEffectMarker),
    DeleteTarget.photo => (l10n.deleteTitlePhoto, l10n.deleteEffectPhoto),
  };

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      key: const ValueKey('delete-confirm-dialog'),
      title: Text(title),
      content: Text(
        '${l10n.deleteQuestion(name)}\n$effect\n${l10n.deleteIrreversible}',
        key: const ValueKey('delete-confirm-content'),
      ),
      actions: [
        TextButton(
          key: const ValueKey('delete-confirm-cancel'),
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const ValueKey('delete-confirm-ok'),
          style: FilledButton.styleFrom(
            backgroundColor: Colors.red,
            foregroundColor: Colors.white,
          ),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(l10n.delete),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}
