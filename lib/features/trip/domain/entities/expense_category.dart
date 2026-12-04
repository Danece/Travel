// ── 花費分類 ──────────────────────────────────────────────────────────────────
//
// 資料庫 trip_expenses.category 以 enum 的 name 字串儲存。
// 未知字串或 NULL（舊資料、手動改過的資料）一律視為 other，不拋例外。

enum ExpenseCategory {
  food, // 餐飲
  transport, // 交通
  ticket, // 門票
  shopping, // 購物
  other; // 其他（預設）

  static const defaultValue = ExpenseCategory.other;

  static ExpenseCategory fromDb(Object? value) => values.firstWhere(
        (c) => c.name == value,
        orElse: () => defaultValue,
      );
}
