import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite/sqflite.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 資料庫 v5 遷移：markers.country 與 trips.country 整合為英文鍵
// ══════════════════════════════════════════════════════════════════════════════
//
// 規則：
//   - 只 UPDATE markers.country 與 trips.country，不動其他欄位、表、結構
//   - 對照使用本檔內寫死的快照 [CountryMigrationV5.snapshot]，
//     不引用 runtime 的 kCountries / CountryNormalizer：日後新增別名不會影響
//     已完成的遷移，也讓同一份舊資料在任何版本遷移的結果都相同
//   - 查不到對照的字串（含空字串）保持原樣，不猜測；NULL 不處理
//   - 冪等：已是英文鍵的資料不會再被改動，重複執行結果相同
//   - 在 onUpgrade 的 transaction 內執行：任何錯誤都會讓整個升級回滾
//
// 比對方式（與產生快照時相同，寫死於本檔）：
//   全形 ASCII → 半形、全形空白 → 半形、去前後空白、連續空白壓成一個、
//   英文轉小寫、「臺」→「台」

/// 一種舊寫法被改成英文鍵的筆數
class CountryChange {
  const CountryChange({
    required this.from,
    required this.to,
    required this.count,
  });

  factory CountryChange.fromJson(Map<String, dynamic> json) => CountryChange(
        from: json['from'] as String,
        to: json['to'] as String,
        count: json['count'] as int,
      );

  /// 遷移前的字串（原樣，含空白）
  final String from;

  /// 遷移後的英文鍵
  final String to;
  final int count;

  Map<String, dynamic> toJson() => {'from': from, 'to': to, 'count': count};

  @override
  bool operator ==(Object other) =>
      other is CountryChange &&
      other.from == from &&
      other.to == to &&
      other.count == count;

  @override
  int get hashCode => Object.hash(from, to, count);

  @override
  String toString() => '$from→$to：$count';
}

/// 遷移摘要（寫入 SharedPreferences，首頁顯示一次）
class CountryMigrationSummary {
  const CountryMigrationSummary({
    required this.markerChanges,
    required this.tripChanges,
    required this.unrecognized,
  });

  factory CountryMigrationSummary.fromJson(Map<String, dynamic> json) =>
      CountryMigrationSummary(
        markerChanges: [
          for (final c in json['markerChanges'] as List)
            CountryChange.fromJson(c as Map<String, dynamic>),
        ],
        tripChanges: [
          for (final c in json['tripChanges'] as List)
            CountryChange.fromJson(c as Map<String, dynamic>),
        ],
        unrecognized: {
          for (final e in (json['unrecognized'] as Map).entries)
            e.key as String: e.value as int,
        },
      );

  /// 解析失敗（格式錯誤）時回傳 null
  static CountryMigrationSummary? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      return CountryMigrationSummary.fromJson(
          jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  /// markers：舊字串 → 英文鍵 與筆數（依筆數由多到少）
  final List<CountryChange> markerChanges;

  /// trips：舊字串 → 英文鍵 與筆數（依筆數由多到少）
  final List<CountryChange> tripChanges;

  /// 無法辨識、保持原樣的字串與筆數（markers 與 trips 合計）
  final Map<String, int> unrecognized;

  int get markerChangedCount =>
      markerChanges.fold(0, (sum, c) => sum + c.count);
  int get tripChangedCount => tripChanges.fold(0, (sum, c) => sum + c.count);

  /// 是否有任何資料被改動（沒有改動時不顯示摘要、不設定備份旗標）
  bool get hasChanges => markerChanges.isNotEmpty || tripChanges.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'markerChanges': [for (final c in markerChanges) c.toJson()],
        'tripChanges': [for (final c in tripChanges) c.toJson()],
        'unrecognized': unrecognized,
      };

  String toJsonString() => jsonEncode(toJson());
}

abstract final class CountryMigrationV5 {
  /// 僅供測試使用：處理某張表之前呼叫，可拋出例外以模擬遷移中途失敗
  @visibleForTesting
  static Future<void> Function(String table)? debugBeforeTable;

  /// 比對用形式（寫死，不引用 runtime 的 CountryNormalizer）
  static String _form(String s) => String.fromCharCodes(s.runes.map(
        (r) => r == 0x3000
            ? 0x20
            : (r >= 0xFF01 && r <= 0xFF5E)
                ? r - 0xFEE0
                : r,
      ))
          .trim()
          .replaceAll(RegExp(r'\s+'), ' ')
          .toLowerCase()
          .replaceAll('臺', '台');

  /// 依快照查英文鍵；查不到（含空字串）回傳 null
  static String? lookup(String raw) {
    final form = _form(raw);
    return form.isEmpty ? null : snapshot[form];
  }

  /// 執行遷移（呼叫端負責 transaction；onUpgrade 本身已在 transaction 內）
  static Future<CountryMigrationSummary> migrate(DatabaseExecutor db) async {
    final unrecognized = <String, int>{};
    await debugBeforeTable?.call('markers');
    final markerChanges = await _migrateTable(db, 'markers', unrecognized);
    await debugBeforeTable?.call('trips');
    final tripChanges = await _migrateTable(db, 'trips', unrecognized);
    return CountryMigrationSummary(
      markerChanges: markerChanges,
      tripChanges: tripChanges,
      unrecognized: unrecognized,
    );
  }

  /// 以「完全相同的字串」為單位分組：每組查快照，需要時整組 UPDATE。
  /// WHERE country = ? 使用預設的 BINARY 比對，只會改到該字串本身。
  static Future<List<CountryChange>> _migrateTable(
    DatabaseExecutor db,
    String table,
    Map<String, int> unrecognized,
  ) async {
    final groups = await db.rawQuery(
      'SELECT country, COUNT(*) AS c FROM $table '
      'WHERE country IS NOT NULL GROUP BY country',
    );

    final changes = <CountryChange>[];
    for (final row in groups) {
      final from = row['country']! as String;
      final count = row['c']! as int;
      final key = lookup(from);
      if (key == null) {
        unrecognized[from] = (unrecognized[from] ?? 0) + count; // 保持原樣
        continue;
      }
      if (key == from) continue; // 已是英文鍵

      await db.rawUpdate(
        'UPDATE $table SET country = ? WHERE country = ?',
        [key, from],
      );
      changes.add(CountryChange(from: from, to: key, count: count));
    }
    changes.sort((a, b) => b.count.compareTo(a.count));
    return changes;
  }

  /// v5 遷移當時的對照快照：比對用形式 → 英文鍵（共 218 筆）。
  /// 由當時的 kCountries（61 國，含簡體別名）產生後寫死，之後不得修改。
  static const Map<String, String> snapshot = {
    // Taiwan
    'taiwan': 'Taiwan',
    '台灣': 'Taiwan',
    'republic of china (taiwan)': 'Taiwan',
    'republic of china': 'Taiwan',
    '中華民國': 'Taiwan',
    '台湾': 'Taiwan',
    '中华民国': 'Taiwan',
    // Japan
    'japan': 'Japan',
    '日本': 'Japan',
    // South Korea
    'south korea': 'South Korea',
    '韓國': 'South Korea',
    '南韓': 'South Korea',
    '大韓民國': 'South Korea',
    'korea, republic of': 'South Korea',
    'republic of korea': 'South Korea',
    'korea (south)': 'South Korea',
    '韩国': 'South Korea',
    '南韩': 'South Korea',
    '大韩民国': 'South Korea',
    // China
    'china': 'China',
    '中國': 'China',
    '中國大陸': 'China',
    "people's republic of china": 'China',
    'prc': 'China',
    '中国': 'China',
    '中国大陆': 'China',
    // Hong Kong
    'hong kong': 'Hong Kong',
    '香港': 'Hong Kong',
    'hong kong sar': 'Hong Kong',
    // Macau
    'macau': 'Macau',
    '澳門': 'Macau',
    'macao': 'Macau',
    'macao sar': 'Macau',
    'macau sar': 'Macau',
    '澳门': 'Macau',
    // Mongolia
    'mongolia': 'Mongolia',
    '蒙古': 'Mongolia',
    '蒙古國': 'Mongolia',
    '蒙古国': 'Mongolia',
    // Thailand
    'thailand': 'Thailand',
    '泰國': 'Thailand',
    '泰国': 'Thailand',
    // Vietnam
    'vietnam': 'Vietnam',
    '越南': 'Vietnam',
    'viet nam': 'Vietnam',
    // Singapore
    'singapore': 'Singapore',
    '新加坡': 'Singapore',
    // Malaysia
    'malaysia': 'Malaysia',
    '馬來西亞': 'Malaysia',
    '马来西亚': 'Malaysia',
    // Indonesia
    'indonesia': 'Indonesia',
    '印尼': 'Indonesia',
    '印度尼西亞': 'Indonesia',
    '印度尼西亚': 'Indonesia',
    // Philippines
    'philippines': 'Philippines',
    '菲律賓': 'Philippines',
    'the philippines': 'Philippines',
    '菲律宾': 'Philippines',
    // Cambodia
    'cambodia': 'Cambodia',
    '柬埔寨': 'Cambodia',
    // Myanmar
    'myanmar': 'Myanmar',
    '緬甸': 'Myanmar',
    'burma': 'Myanmar',
    '缅甸': 'Myanmar',
    // India
    'india': 'India',
    '印度': 'India',
    // Nepal
    'nepal': 'Nepal',
    '尼泊爾': 'Nepal',
    '尼泊尔': 'Nepal',
    // Sri Lanka
    'sri lanka': 'Sri Lanka',
    '斯里蘭卡': 'Sri Lanka',
    '斯里兰卡': 'Sri Lanka',
    // Maldives
    'maldives': 'Maldives',
    '馬爾地夫': 'Maldives',
    '馬爾代夫': 'Maldives',
    '马尔地夫': 'Maldives',
    '马尔代夫': 'Maldives',
    // Bhutan
    'bhutan': 'Bhutan',
    '不丹': 'Bhutan',
    // United Kingdom
    'united kingdom': 'United Kingdom',
    '英國': 'United Kingdom',
    'uk': 'United Kingdom',
    'u.k.': 'United Kingdom',
    'great britain': 'United Kingdom',
    'united kingdom of great britain and northern ireland': 'United Kingdom',
    '英国': 'United Kingdom',
    // France
    'france': 'France',
    '法國': 'France',
    '法国': 'France',
    // Germany
    'germany': 'Germany',
    '德國': 'Germany',
    '德国': 'Germany',
    // Italy
    'italy': 'Italy',
    '義大利': 'Italy',
    '意大利': 'Italy',
    '义大利': 'Italy',
    // Spain
    'spain': 'Spain',
    '西班牙': 'Spain',
    // Portugal
    'portugal': 'Portugal',
    '葡萄牙': 'Portugal',
    // Netherlands
    'netherlands': 'Netherlands',
    '荷蘭': 'Netherlands',
    'the netherlands': 'Netherlands',
    'holland': 'Netherlands',
    '荷兰': 'Netherlands',
    // Belgium
    'belgium': 'Belgium',
    '比利時': 'Belgium',
    '比利时': 'Belgium',
    // Switzerland
    'switzerland': 'Switzerland',
    '瑞士': 'Switzerland',
    // Austria
    'austria': 'Austria',
    '奧地利': 'Austria',
    '奥地利': 'Austria',
    // Ireland
    'ireland': 'Ireland',
    '愛爾蘭': 'Ireland',
    '爱尔兰': 'Ireland',
    // Sweden
    'sweden': 'Sweden',
    '瑞典': 'Sweden',
    // Norway
    'norway': 'Norway',
    '挪威': 'Norway',
    // Denmark
    'denmark': 'Denmark',
    '丹麥': 'Denmark',
    '丹麦': 'Denmark',
    // Finland
    'finland': 'Finland',
    '芬蘭': 'Finland',
    '芬兰': 'Finland',
    // Iceland
    'iceland': 'Iceland',
    '冰島': 'Iceland',
    '冰岛': 'Iceland',
    // Greece
    'greece': 'Greece',
    '希臘': 'Greece',
    '希腊': 'Greece',
    // Croatia
    'croatia': 'Croatia',
    '克羅埃西亞': 'Croatia',
    '克羅地亞': 'Croatia',
    '克罗埃西亚': 'Croatia',
    '克罗地亚': 'Croatia',
    // Slovenia
    'slovenia': 'Slovenia',
    '斯洛維尼亞': 'Slovenia',
    '斯洛文尼亞': 'Slovenia',
    '斯洛维尼亚': 'Slovenia',
    '斯洛文尼亚': 'Slovenia',
    // Czech Republic
    'czech republic': 'Czech Republic',
    '捷克': 'Czech Republic',
    'czechia': 'Czech Republic',
    '捷克共和國': 'Czech Republic',
    '捷克共和国': 'Czech Republic',
    // Hungary
    'hungary': 'Hungary',
    '匈牙利': 'Hungary',
    // Poland
    'poland': 'Poland',
    '波蘭': 'Poland',
    '波兰': 'Poland',
    // Slovakia
    'slovakia': 'Slovakia',
    '斯洛伐克': 'Slovakia',
    // Romania
    'romania': 'Romania',
    '羅馬尼亞': 'Romania',
    '罗马尼亚': 'Romania',
    // Russia
    'russia': 'Russia',
    '俄羅斯': 'Russia',
    'russian federation': 'Russia',
    '俄罗斯': 'Russia',
    // United States
    'united states': 'United States',
    '美國': 'United States',
    'usa': 'United States',
    'u.s.a.': 'United States',
    'us': 'United States',
    'u.s.': 'United States',
    'united states of america': 'United States',
    '美国': 'United States',
    // Canada
    'canada': 'Canada',
    '加拿大': 'Canada',
    // Mexico
    'mexico': 'Mexico',
    '墨西哥': 'Mexico',
    // Brazil
    'brazil': 'Brazil',
    '巴西': 'Brazil',
    // Argentina
    'argentina': 'Argentina',
    '阿根廷': 'Argentina',
    // Peru
    'peru': 'Peru',
    '秘魯': 'Peru',
    '秘鲁': 'Peru',
    // Australia
    'australia': 'Australia',
    '澳洲': 'Australia',
    '澳大利亞': 'Australia',
    '澳大利亚': 'Australia',
    // New Zealand
    'new zealand': 'New Zealand',
    '紐西蘭': 'New Zealand',
    '新西蘭': 'New Zealand',
    '纽西兰': 'New Zealand',
    '新西兰': 'New Zealand',
    // United Arab Emirates
    'united arab emirates': 'United Arab Emirates',
    '阿聯酋': 'United Arab Emirates',
    'uae': 'United Arab Emirates',
    'u.a.e.': 'United Arab Emirates',
    '阿聯': 'United Arab Emirates',
    '阿拉伯聯合大公國': 'United Arab Emirates',
    '阿联酋': 'United Arab Emirates',
    '阿联': 'United Arab Emirates',
    '阿拉伯联合大公国': 'United Arab Emirates',
    // Israel
    'israel': 'Israel',
    '以色列': 'Israel',
    // Jordan
    'jordan': 'Jordan',
    '約旦': 'Jordan',
    '约旦': 'Jordan',
    // Turkey
    'turkey': 'Turkey',
    '土耳其': 'Turkey',
    'türkiye': 'Turkey',
    'turkiye': 'Turkey',
    // Egypt
    'egypt': 'Egypt',
    '埃及': 'Egypt',
    // Morocco
    'morocco': 'Morocco',
    '摩洛哥': 'Morocco',
    // South Africa
    'south africa': 'South Africa',
    '南非': 'South Africa',
    // Kenya
    'kenya': 'Kenya',
    '肯亞': 'Kenya',
    '肯尼亞': 'Kenya',
    '肯亚': 'Kenya',
    '肯尼亚': 'Kenya',
  };
}
