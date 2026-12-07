import '../utils/country_normalizer.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 國家資料：全 App 唯一的國家對照來源
// ══════════════════════════════════════════════════════════════════════════════
//
// 原本有兩份英文 → 中文對照表（本檔的 countryNameMap 61 國、country_flag.dart 的
// _kEnToZh 52 國），以及兩份國旗表；兩者對同一國家有不同中文（南韓 / 韓國、
// 阿聯 / 阿聯酋）。現在統一由 [kCountries] 提供：
//   - key：資料庫儲存值（英文鍵），也是下拉選單的值
//   - zh：繁體中文顯示名稱
//   - flag：國旗 emoji
//   - aliases：其他已知寫法（中文別名、舊稱、英文縮寫等），供 CountryNormalizer 對應回 key
// 新增國家或別名只需改這一份清單。
//
// 比對時一律先做「全形轉半形、去前後空白、英文不分大小寫、臺 → 台」，
// 所以別名不需要重複列出大小寫、全形或「臺」的版本。

/// 一個國家的資料
class CountryInfo {
  const CountryInfo(this.key, this.zh, this.flag, [this.aliases = const []]);

  /// 英文鍵（資料庫儲存值）
  final String key;

  /// 繁體中文顯示名稱
  final String zh;

  /// 國旗 emoji
  final String flag;

  /// 其他已知寫法（不含 key 與 zh 本身）
  final List<String> aliases;
}

/// 全部國家（順序即各下拉選單的顯示順序）
///
/// 簡體寫法只在與繁體字形不同時才列入別名（例：台湾、韩国），
/// 只對應這 61 國，不做通用的簡繁轉換。
const List<CountryInfo> kCountries = [
  // ── 東北亞 ────────────────────────────────────────────────────────────────
  CountryInfo('Taiwan', '台灣', '🇹🇼', [
    'Republic of China (Taiwan)', 'Republic of China', '中華民國',
    '台湾', '中华民国', // 簡體
  ]),
  CountryInfo('Japan', '日本', '🇯🇵'),
  CountryInfo('South Korea', '韓國', '🇰🇷', [
    '南韓', '大韓民國', 'Korea, Republic of', 'Republic of Korea', 'Korea (South)',
    '韩国', '南韩', '大韩民国', // 簡體
  ]),
  CountryInfo('China', '中國', '🇨🇳', [
    '中國大陸', "People's Republic of China", 'PRC',
    '中国', '中国大陆', // 簡體
  ]),
  CountryInfo('Hong Kong', '香港', '🇭🇰', ['Hong Kong SAR']),
  CountryInfo('Macau', '澳門', '🇲🇴', [
    'Macao', 'Macao SAR', 'Macau SAR',
    '澳门', // 簡體
  ]),
  CountryInfo('Mongolia', '蒙古', '🇲🇳', [
    '蒙古國',
    '蒙古国', // 簡體
  ]),

  // ── 東南亞 ────────────────────────────────────────────────────────────────
  CountryInfo('Thailand', '泰國', '🇹🇭', ['泰国' /* 簡體 */]),
  CountryInfo('Vietnam', '越南', '🇻🇳', ['Viet Nam']),
  CountryInfo('Singapore', '新加坡', '🇸🇬'),
  CountryInfo('Malaysia', '馬來西亞', '🇲🇾', ['马来西亚' /* 簡體 */]),
  CountryInfo('Indonesia', '印尼', '🇮🇩', [
    '印度尼西亞',
    '印度尼西亚', // 簡體
  ]),
  CountryInfo('Philippines', '菲律賓', '🇵🇭', [
    'The Philippines',
    '菲律宾', // 簡體
  ]),
  CountryInfo('Cambodia', '柬埔寨', '🇰🇭'),
  CountryInfo('Myanmar', '緬甸', '🇲🇲', [
    'Burma',
    '缅甸', // 簡體
  ]),

  // ── 南亞 ──────────────────────────────────────────────────────────────────
  CountryInfo('India', '印度', '🇮🇳'),
  CountryInfo('Nepal', '尼泊爾', '🇳🇵', ['尼泊尔' /* 簡體 */]),
  CountryInfo('Sri Lanka', '斯里蘭卡', '🇱🇰', ['斯里兰卡' /* 簡體 */]),
  CountryInfo('Maldives', '馬爾地夫', '🇲🇻', [
    '馬爾代夫',
    '马尔地夫', '马尔代夫', // 簡體
  ]),
  CountryInfo('Bhutan', '不丹', '🇧🇹'),

  // ── 西歐 ──────────────────────────────────────────────────────────────────
  CountryInfo('United Kingdom', '英國', '🇬🇧', [
    'UK', 'U.K.', 'Great Britain',
    'United Kingdom of Great Britain and Northern Ireland',
    '英国', // 簡體
  ]),
  CountryInfo('France', '法國', '🇫🇷', ['法国' /* 簡體 */]),
  CountryInfo('Germany', '德國', '🇩🇪', ['德国' /* 簡體 */]),
  CountryInfo('Italy', '義大利', '🇮🇹', [
    '意大利',
    '义大利', // 簡體（「意大利」簡繁同形）
  ]),
  CountryInfo('Spain', '西班牙', '🇪🇸'),
  CountryInfo('Portugal', '葡萄牙', '🇵🇹'),
  CountryInfo('Netherlands', '荷蘭', '🇳🇱', [
    'The Netherlands', 'Holland',
    '荷兰', // 簡體
  ]),
  CountryInfo('Belgium', '比利時', '🇧🇪', ['比利时' /* 簡體 */]),
  CountryInfo('Switzerland', '瑞士', '🇨🇭'),
  CountryInfo('Austria', '奧地利', '🇦🇹', ['奥地利' /* 簡體 */]),
  CountryInfo('Ireland', '愛爾蘭', '🇮🇪', ['爱尔兰' /* 簡體 */]),

  // ── 北歐 ──────────────────────────────────────────────────────────────────
  CountryInfo('Sweden', '瑞典', '🇸🇪'),
  CountryInfo('Norway', '挪威', '🇳🇴'),
  CountryInfo('Denmark', '丹麥', '🇩🇰', ['丹麦' /* 簡體 */]),
  CountryInfo('Finland', '芬蘭', '🇫🇮', ['芬兰' /* 簡體 */]),
  CountryInfo('Iceland', '冰島', '🇮🇸', ['冰岛' /* 簡體 */]),

  // ── 南歐 / 東南歐 ─────────────────────────────────────────────────────────
  CountryInfo('Greece', '希臘', '🇬🇷', ['希腊' /* 簡體 */]),
  CountryInfo('Croatia', '克羅埃西亞', '🇭🇷', [
    '克羅地亞',
    '克罗埃西亚', '克罗地亚', // 簡體
  ]),
  CountryInfo('Slovenia', '斯洛維尼亞', '🇸🇮', [
    '斯洛文尼亞',
    '斯洛维尼亚', '斯洛文尼亚', // 簡體
  ]),

  // ── 中東歐 ────────────────────────────────────────────────────────────────
  CountryInfo('Czech Republic', '捷克', '🇨🇿', [
    'Czechia', '捷克共和國',
    '捷克共和国', // 簡體
  ]),
  CountryInfo('Hungary', '匈牙利', '🇭🇺'),
  CountryInfo('Poland', '波蘭', '🇵🇱', ['波兰' /* 簡體 */]),
  CountryInfo('Slovakia', '斯洛伐克', '🇸🇰'),
  CountryInfo('Romania', '羅馬尼亞', '🇷🇴', ['罗马尼亚' /* 簡體 */]),
  CountryInfo('Russia', '俄羅斯', '🇷🇺', [
    'Russian Federation',
    '俄罗斯', // 簡體
  ]),

  // ── 北美洲 ────────────────────────────────────────────────────────────────
  CountryInfo('United States', '美國', '🇺🇸', [
    'USA', 'U.S.A.', 'US', 'U.S.', 'United States of America',
    '美国', // 簡體
  ]),
  CountryInfo('Canada', '加拿大', '🇨🇦'),
  CountryInfo('Mexico', '墨西哥', '🇲🇽'),

  // ── 南美洲 ────────────────────────────────────────────────────────────────
  CountryInfo('Brazil', '巴西', '🇧🇷'),
  CountryInfo('Argentina', '阿根廷', '🇦🇷'),
  CountryInfo('Peru', '秘魯', '🇵🇪', ['秘鲁' /* 簡體 */]),

  // ── 大洋洲 ────────────────────────────────────────────────────────────────
  CountryInfo('Australia', '澳洲', '🇦🇺', [
    '澳大利亞',
    '澳大利亚', // 簡體
  ]),
  CountryInfo('New Zealand', '紐西蘭', '🇳🇿', [
    '新西蘭',
    '纽西兰', '新西兰', // 簡體
  ]),

  // ── 中東 ──────────────────────────────────────────────────────────────────
  CountryInfo('United Arab Emirates', '阿聯酋', '🇦🇪', [
    'UAE', 'U.A.E.', '阿聯', '阿拉伯聯合大公國',
    '阿联酋', '阿联', '阿拉伯联合大公国', // 簡體
  ]),
  CountryInfo('Israel', '以色列', '🇮🇱'),
  CountryInfo('Jordan', '約旦', '🇯🇴', ['约旦' /* 簡體 */]),
  CountryInfo('Turkey', '土耳其', '🇹🇷', ['Türkiye', 'Turkiye']),

  // ── 非洲 ──────────────────────────────────────────────────────────────────
  CountryInfo('Egypt', '埃及', '🇪🇬'),
  CountryInfo('Morocco', '摩洛哥', '🇲🇦'),
  CountryInfo('South Africa', '南非', '🇿🇦'),
  CountryInfo('Kenya', '肯亞', '🇰🇪', [
    '肯尼亞',
    '肯亚', '肯尼亚', // 簡體
  ]),
];

/// 英文鍵 → 繁體中文（由 [kCountries] 產生，順序相同）。
///
/// 保留此名稱讓既有呼叫處（下拉選單選項、顯示名稱）不需更動。
final Map<String, String> countryNameMap = {
  for (final c in kCountries) c.key: c.zh,
};

/// 將國家名稱轉為繁體中文顯示名稱。
///
/// 任何已知寫法（英文鍵、中文、別名）都會先對應回英文鍵再取中文；
/// 查不到時直接回傳原字串，確保未知名稱也能正常顯示。
String toChineseName(String name) {
  final key = CountryNormalizer.normalize(name);
  return key == null ? name : (countryNameMap[key] ?? name);
}

/// 將國家名稱（中文、別名、英文）轉回英文鍵（資料庫儲存值）。
///
/// 用途：將 GeocodingService 回傳的中文名稱對應回資料庫使用的英文鍵。
/// 不在對照表中時回傳 null（呼叫端應讓使用者手動選擇）。
String? toEnglishName(String name) => CountryNormalizer.knownKeyOf(name);
