// ══════════════════════════════════════════════════════════════════════════════
// 旅程金額：幣別小數位、四捨五入、加總、輸入驗證（純函式）
// ══════════════════════════════════════════════════════════════════════════════
//
// 浮點數直接相加會出現 0.1 + 0.2 = 0.30000000000000004 之類的誤差。
// 因此所有加總都先換成「最小單位整數」（例如 TWD 的「分」、JPY 的「圓」）
// 再相加，最後換回金額；顯示一律經過 formatTripMoney（會再四捨五入一次）。

/// 小數位為 0 的幣別；其餘一律 2 位
const _zeroDecimalCurrencies = {'JPY', 'KRW', 'VND'};

/// 單筆花費金額上限（不含）。超過此值視為輸入錯誤，
/// 也確保換成最小單位後仍在 double 可精確表示的整數範圍內（2^53）。
const double kMaxExpenseAmount = 10000000000; // 100 億

/// 幣別可用的小數位數
int currencyDecimals(String currency) =>
    _zeroDecimalCurrencies.contains(currency.toUpperCase()) ? 0 : 2;

int _scale(String currency) => currencyDecimals(currency) == 0 ? 1 : 100;

/// 金額 → 最小單位整數（四捨五入）
int toMinorUnits(double amount, String currency) =>
    (amount * _scale(currency)).round();

/// 最小單位整數 → 金額
double fromMinorUnits(int minor, String currency) => minor / _scale(currency);

/// 四捨五入到該幣別的小數位
double roundMoney(double amount, String currency) =>
    fromMinorUnits(toMinorUnits(amount, currency), currency);

/// 加總（以最小單位整數相加，不累積浮點誤差）
double sumMoney(Iterable<double> amounts, String currency) => fromMinorUnits(
    amounts.fold<int>(0, (sum, a) => sum + toMinorUnits(a, currency)),
    currency);

/// 金額輸入驗證的錯誤種類
enum ExpenseAmountError {
  empty, // 未輸入
  invalid, // 不是數字
  notPositive, // 0 或負數
  tooManyDecimals, // 超出幣別小數位
  tooLarge, // 超過上限
}

/// 解析使用者輸入的金額（可含千分位逗號與前後空白）。
///
/// 成功回傳 (金額, null)；失敗回傳 (null, 錯誤種類)。
/// 規則：必須大於 0、小數位不可超過幣別限制、須小於 [kMaxExpenseAmount]。
(double?, ExpenseAmountError?) parseExpenseAmount(
    String text, String currency) {
  final raw = text.trim().replaceAll(',', '');
  if (raw.isEmpty) return (null, ExpenseAmountError.empty);
  // 只接受一般十進位寫法（不接受 1e3、NaN、Infinity、+5 等）
  if (!RegExp(r'^-?\d*\.?\d*$').hasMatch(raw) || raw == '.' || raw == '-') {
    return (null, ExpenseAmountError.invalid);
  }
  final value = double.tryParse(raw);
  if (value == null) return (null, ExpenseAmountError.invalid);
  if (value <= 0) return (null, ExpenseAmountError.notPositive);

  final dot = raw.indexOf('.');
  final decimals = dot < 0 ? 0 : raw.length - dot - 1;
  if (decimals > currencyDecimals(currency)) {
    return (null, ExpenseAmountError.tooManyDecimals);
  }
  if (value >= kMaxExpenseAmount) return (null, ExpenseAmountError.tooLarge);
  return (roundMoney(value, currency), null);
}
