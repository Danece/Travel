import '../constants/country_names.dart';

// ══════════════════════════════════════════════════════════════════════════════
// CountryNormalizer：國家名稱正規化（純函式，不碰資料庫）
// ══════════════════════════════════════════════════════════════════════════════
//
// 同一個國家在資料中可能有多種寫法：英文鍵（Taiwan）、中文（台灣）、
// 異體字（臺灣）、別名（Republic of China (Taiwan)、南韓、USA…）、
// 全形字、前後空白、大小寫不同。
//
// 比對規則（_lookupForm）：
//   1. 全形 ASCII（！～）轉半形，全形空白轉半形空白
//   2. 去前後空白，連續空白壓成一個
//   3. 英文轉小寫
//   4. 「臺」視為「台」
// 每個國家的英文鍵、中文名稱與 aliases 都以相同規則建立索引。
//
// 對照來源只有 core/constants/country_names.dart 的 kCountries。

abstract final class CountryNormalizer {
  /// 比對用的形式 → 英文鍵
  static final Map<String, String> _index = _buildIndex();

  /// 英文鍵 → 國家資料
  static final Map<String, CountryInfo> _byKey = {
    for (final c in kCountries) c.key: c,
  };

  static Map<String, String> _buildIndex() {
    final index = <String, String>{};
    for (final c in kCountries) {
      for (final name in [c.key, c.zh, ...c.aliases]) {
        final form = _lookupForm(name);
        final existing = index[form];
        // 同一寫法對到兩個國家代表對照表寫錯，開發期間直接提醒
        assert(existing == null || existing == c.key,
            '國家別名「$name」同時對應到 $existing 與 ${c.key}');
        index[form] = c.key;
      }
    }
    return index;
  }

  /// 全形 ASCII 與全形空白轉半形
  static String _toHalfWidth(String s) => String.fromCharCodes(s.runes.map(
        (r) => r == 0x3000
            ? 0x20
            : (r >= 0xFF01 && r <= 0xFF5E)
                ? r - 0xFEE0
                : r,
      ));

  /// 比對用的形式（不回傳給呼叫端）
  static String _lookupForm(String s) => _toHalfWidth(s)
      .trim()
      .replaceAll(RegExp(r'\s+'), ' ')
      .toLowerCase()
      .replaceAll('臺', '台');

  /// 只在對照表中查得到時回傳英文鍵，否則 null
  static String? knownKeyOf(String? raw) {
    if (raw == null) return null;
    final form = _lookupForm(raw);
    return form.isEmpty ? null : _index[form];
  }

  /// 正規化國家名稱，回傳英文鍵。
  ///
  /// - null、空字串或只有空白 → null
  /// - 對照表中的任何寫法 → 英文鍵（例：臺灣、ＴＡＩＷＡＮ、 taiwan → Taiwan）
  /// - 查不到 → 回傳 trim 後的原字串（不猜測、不丟棄）
  ///
  /// 冪等：normalize(normalize(x)) == normalize(x)
  static String? normalize(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || _lookupForm(trimmed).isEmpty) return null;
    return _index[_lookupForm(trimmed)] ?? trimmed;
  }

  /// [key] 這個國家所有已知寫法（含英文鍵本身與中文名稱），依英文鍵、中文、別名排序；
  /// 含「台」的寫法會另外補上「臺」的版本（例：台灣 → 臺灣）。
  /// [key] 不在對照表中時只回傳 [key] 自己。
  ///
  /// 用途：資料尚未整合前，篩選時把選中的國家展開成所有寫法放進 SQL IN。
  /// （SQL 是逐字比對，normalize 的「臺 = 台」規則需要在這裡展開成實際字串）
  static List<String> aliasesOf(String key) {
    final info = _byKey[normalize(key)];
    if (info == null) return [key];
    final names = [info.key, info.zh, ...info.aliases];
    return [
      ...names,
      for (final name in names)
        if (name.contains('台')) name.replaceAll('台', '臺'),
    ];
  }

  /// 依語言顯示國家名稱：中文介面顯示中文名稱、英文介面顯示英文鍵；
  /// 不在對照表中時回傳原字串
  static String displayName(String key, {required bool isEn}) {
    final info = _byKey[normalize(key)];
    if (info == null) return key;
    return isEn ? info.key : info.zh;
  }

  /// 國旗 emoji；不在對照表中時回傳 🌍
  static String flag(String key) => _byKey[normalize(key)]?.flag ?? '🌍';

  /// [raw] 正規化後是否為 [selectedKeys] 之一（記憶體內篩選用，與 SQL 展開別名的結果一致）
  static bool matchesAny(String? raw, Set<String> selectedKeys) =>
      selectedKeys.contains(normalize(raw));

  /// 依正規化後的國家分組計數（null / 空白略過），依筆數由多到少、同筆數依英文鍵排序
  static List<MapEntry<String, int>> countByCountry(Iterable<String?> raws) {
    final counts = <String, int>{};
    for (final r in raws) {
      final key = normalize(r);
      if (key != null) counts[key] = (counts[key] ?? 0) + 1;
    }
    return counts.entries.toList()
      ..sort((a, b) => b.value != a.value
          ? b.value.compareTo(a.value)
          : a.key.compareTo(b.key));
  }

  /// 一批國家字串正規化後去重（null / 空白略過），依英文鍵排序
  static List<String> distinctKeys(Iterable<String?> raws) => {
        for (final r in raws)
          if (normalize(r) case final key?) key,
      }.toList()
        ..sort();
}
