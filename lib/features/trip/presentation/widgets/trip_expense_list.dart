import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/action_menu.dart';
import '../../../../core/widgets/thick/thick.dart';
import '../../domain/entities/expense_category.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_expense_entity.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/services/expense_summary.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import 'expense_sheet.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 旅程詳情「花費」分頁
// ══════════════════════════════════════════════════════════════════════════════
//
// - 頂部摘要：總花費 / 預算與進度條；超出預算以警示色顯示並標示超出金額；
//   未設定預算時只顯示總花費
// - 依日期分組（新到舊），每組顯示當日小計
// - 每筆：分類圖示、備註（無備註時顯示分類）、關聯地點、時間、金額；點擊編輯

/// 頂部摘要
class ExpenseSummaryCard extends StatelessWidget {
  const ExpenseSummaryCard({
    super.key,
    required this.progress,
    required this.l10n,
  });

  final BudgetProgress progress;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final over = progress.isOver;
    final accent = over ? scheme.error : scheme.primary;
    final currency = progress.currency;

    return Card(
      key: const ValueKey('expense-summary'),
      // 超出預算時改用錯誤色底，其餘沿用主題卡片色
      color: over ? scheme.errorContainer : null,
      margin: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(l10n.expenseTotal, style: theme.textTheme.labelMedium),
            const SizedBox(height: 4),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.end,
              spacing: 6,
              children: [
                Text(
                  formatTripMoney(progress.total, currency),
                  key: const ValueKey('expense-total'),
                  style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700, color: accent),
                ),
                if (progress.hasBudget)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 3),
                    child: Text(
                      l10n.expenseOfBudget(
                          formatTripMoney(progress.budget!, currency)),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
              ],
            ),
            if (progress.hasBudget) ...[
              const SizedBox(height: 10),
              // 厚度進度條；超出預算時改為錯誤色
              ThickProgressBar(
                key: const ValueKey('expense-progress'),
                value: progress.barValue,
                gradient: over
                    ? LinearGradient(colors: [scheme.error, scheme.error])
                    : null,
              ),
              if (over) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        size: 18, color: scheme.error),
                    const SizedBox(width: 4),
                    Text(
                      l10n.expenseOverBudget(
                          formatTripMoney(progress.overAmount, currency)),
                      key: const ValueKey('expense-over'),
                      style: TextStyle(
                          color: scheme.error, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// 花費分頁
class TripExpenseList extends StatelessWidget {
  const TripExpenseList({
    super.key,
    required this.trip,
    required this.stops,
    required this.expenses,
    required this.l10n,
    required this.onTapExpense,
    required this.onDeleteExpense,
  });

  final TripEntity trip;
  final List<TripStopEntity> stops;
  final List<TripExpenseEntity> expenses;
  final AppLocalizations l10n;

  /// 點整列或「⋮」→ 編輯：開啟記帳表單
  final ValueChanged<TripExpenseEntity> onTapExpense;

  /// 「⋮」→ 刪除：由呼叫端以共用對話框確認後刪除
  final ValueChanged<TripExpenseEntity> onDeleteExpense;

  static final _dayFormat = DateFormat('yyyy/MM/dd');
  static final _timeFormat = DateFormat('HH:mm');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = trip.currency;
    final groups = groupExpensesByDay(expenses, currency);
    final stopNames = {for (final s in stops) s.id: s.name};

    return ListView(
      // 底部留空間給浮動按鈕
      padding: const EdgeInsets.only(bottom: 96),
      children: [
        ExpenseSummaryCard(
            progress: computeBudgetProgress(expenses, trip), l10n: l10n),
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 48),
            child: Column(
              children: [
                Icon(Icons.receipt_long_outlined,
                    size: 56, color: Colors.grey[400]),
                const SizedBox(height: 10),
                Text(l10n.expenseEmpty,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: Colors.grey[600])),
              ],
            ),
          ),
        for (final g in groups) ...[
          // 日期標頭與當日小計
          Padding(
            key: ValueKey('expense-day-${g.date.toIso8601String()}'),
            padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(_dayFormat.format(g.date),
                      style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: TmPalette.of(context).primary)),
                ),
                Text(formatTripMoney(g.subtotal, currency),
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          for (final e in g.expenses)
            _ExpenseTile(
              key: ValueKey('expense-${e.id}'),
              expense: e,
              currency: currency,
              stopName: e.stopId == null ? null : stopNames[e.stopId],
              time: _timeFormat.format(e.spentAt),
              l10n: l10n,
              onTap: () => onTapExpense(e),
              onDelete: () => onDeleteExpense(e),
            ),
        ],
      ],
    );
  }
}

class _ExpenseTile extends StatelessWidget {
  const _ExpenseTile({
    super.key,
    required this.expense,
    required this.currency,
    required this.stopName,
    required this.time,
    required this.l10n,
    required this.onTap,
    required this.onDelete,
  });

  final TripExpenseEntity expense;
  final String currency;
  final String? stopName;
  final String time;
  final AppLocalizations l10n;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final category = ExpenseCategory.fromDb(expense.category);
    final note = expense.note;
    final p = TmPalette.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
      onTap: onTap,
      contentPadding: const EdgeInsets.only(left: 12, right: 2),
      leading: Container(
        width: 42,
        height: 42,
        decoration: BoxDecoration(
          color: p.chipSelected,
          borderRadius: BorderRadius.circular(TmRadius.tile),
          border: Border.all(color: p.border, width: TmThickness.side),
        ),
        child: Icon(expenseCategoryIcon(category), color: p.primary, size: 21),
      ),
      title: Text(
        note == null || note.isEmpty ? l10n.expenseCategoryName(category) : note,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        [time, if (stopName != null) stopName!].join('・'),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      // 金額 ＋ 尾端共用「⋮」：編輯、刪除（點整列也是編輯）
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            formatTripMoney(expense.amount, currency),
            style: theme.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
          ActionMenuButton(
            key: ValueKey('expense-menu-${expense.id}'),
            dense: true,
            onEdit: onTap,
            onDelete: onDelete,
          ),
        ],
      ),
      ),
    );
  }
}
