import 'country_normalizer.dart';

// ── 國旗與顯示名稱（相容介面）────────────────────────────────────────────────
//
// 原本這裡另有一份英文 → 中文表（_kEnToZh）與中英文國旗表（_kCountryFlags），
// 已合併到 core/constants/country_names.dart 的 kCountries，由 CountryNormalizer 查詢。
// 保留下列函式名稱讓既有呼叫處不需更動；任何已知寫法（英文鍵、中文、別名）都可查到。

/// 依語系回傳顯示名稱；不在對照表中時回傳原字串
String countryDisplayName(String name, {required bool isZh}) =>
    CountryNormalizer.displayName(name, isEn: !isZh);

/// 國旗 emoji；不在對照表中時回傳 🌍
String countryFlag(String country) => CountryNormalizer.flag(country);

/// 畫面上顯示國家的統一格式：「國旗 名稱」。
///
/// 名稱一律經過 [CountryNormalizer.displayName]：資料庫中的英文鍵、中文或別名
/// 都依語系顯示（中文介面「🇯🇵 日本」、英文介面「🇯🇵 Japan」）；
/// 不在對照表中時顯示原字串（🌍 + 原字串）。只用於顯示，不影響存檔與匯出格式。
String countryLabel(String country, {required bool isEn}) =>
    '${countryFlag(country)} ${CountryNormalizer.displayName(country, isEn: isEn)}';
