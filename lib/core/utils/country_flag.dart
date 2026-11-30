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
