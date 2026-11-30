// CountryNormalizer 與單一國家對照來源的測試（純函式，不碰資料庫）

import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/constants/country_names.dart';
import 'package:travel_mark/core/utils/country_capitals.dart';
import 'package:travel_mark/core/utils/country_flag.dart';
import 'package:travel_mark/core/utils/country_normalizer.dart';

void main() {
  const n = CountryNormalizer.normalize;

  group('normalize：各種寫法 → 英文鍵', () {
    final cases = <String, List<String>>{
      'Taiwan': [
        '台灣', '臺灣', 'Taiwan', 'taiwan', 'TAIWAN', '  Taiwan  ',
        'ＴＡＩＷＡＮ', '　台灣　', 'Republic of China (Taiwan)',
        'republic of china  (taiwan)', '中華民國',
      ],
      'South Korea': [
        '南韓', '韓國', 'South Korea', 'Korea, Republic of', 'korea, republic of',
        'Republic of Korea', '大韓民國',
      ],
      'United States': [
        'USA', 'usa', 'U.S.A.', 'US', 'United States of America', '美國',
      ],
      'United Kingdom': ['UK', 'uk', 'U.K.', 'Great Britain', '英國'],
      'United Arab Emirates': ['UAE', '阿聯', '阿聯酋', 'United Arab Emirates'],
      'Japan': ['日本', 'Japan', 'ｊａｐａｎ'],
      'Czech Republic': ['Czechia', '捷克'],
      'Turkey': ['Türkiye', '土耳其'],
    };
    cases.forEach((key, variants) {
      for (final v in variants) {
        test('「$v」→ $key', () => expect(n(v), key));
      }
    });
  });

  test('null、空字串、只有空白（含全形空白）→ null', () {
    for (final v in [null, '', ' ', '   ', '\t\n', '　', '　 　']) {
      expect(n(v), isNull, reason: '「$v」');
    }
  });

  test('對照表查不到 → 回傳 trim 後的原字串（不猜測、不丟棄）', () {
    expect(n('  Atlantis  '), 'Atlantis');
    expect(n('Narnia 王國'), 'Narnia 王國');
    expect(n('Korea'), 'Korea', reason: '單獨的 Korea 可能指南北韓，不猜測');
    expect(n('England'), 'England', reason: '英格蘭不自動歸到英國');
    expect(n('ＡＢＣ'), 'ＡＢＣ', reason: '查不到時回傳原字串，不做全形轉換');
  });

  test('冪等：normalize(normalize(x)) == normalize(x)', () {
    final samples = [
      for (final c in kCountries) ...[c.key, c.zh, ...c.aliases],
      '臺灣', 'ＴＡＩＷＡＮ', '  Atlantis ', 'Narnia 王國', 'Korea', '', '   ',
    ];
    for (final s in samples) {
      expect(n(n(s)), n(s), reason: '「$s」');
    }
  });

  group('aliasesOf 與 normalize 一致', () {
    test('每個國家：aliasesOf 含英文鍵與中文，且每個寫法都正規化回該鍵', () {
      for (final c in kCountries) {
        final aliases = CountryNormalizer.aliasesOf(c.key);
        expect(aliases.first, c.key);
        expect(aliases, contains(c.zh));
        for (final a in aliases) {
          expect(n(a), c.key, reason: '${c.key} 的別名「$a」');
          // 從任一寫法查 aliasesOf 都得到同一組
          expect(CountryNormalizer.aliasesOf(a), aliases);
        }
      }
    });

    test('別名不會同時對應到兩個國家', () {
      final seen = <String, String>{};
      for (final c in kCountries) {
        for (final a in CountryNormalizer.aliasesOf(c.key)) {
          final form = a.toLowerCase().replaceAll('臺', '台');
          expect(seen[form], anyOf(isNull, c.key), reason: '「$a」重複');
          seen[form] = c.key;
        }
      }
    });

    test('查不到的鍵：aliasesOf 只回傳自己', () {
      expect(CountryNormalizer.aliasesOf('Atlantis'), ['Atlantis']);
    });
  });

  group('displayName / flag', () {
    test('依語言顯示；任何寫法都能查到；查不到時原樣顯示', () {
      expect(CountryNormalizer.displayName('Taiwan', isEn: false), '台灣');
      expect(CountryNormalizer.displayName('臺灣', isEn: true), 'Taiwan');
      expect(CountryNormalizer.displayName('South Korea', isEn: false), '韓國');
      expect(CountryNormalizer.displayName('南韓', isEn: false), '韓國');
      expect(CountryNormalizer.displayName('Atlantis', isEn: false), 'Atlantis');
    });

    test('flag：任何寫法都能查到；查不到回傳 🌍', () {
      expect(CountryNormalizer.flag('Taiwan'), '🇹🇼');
      expect(CountryNormalizer.flag('臺灣'), '🇹🇼');
      expect(CountryNormalizer.flag('南韓'), '🇰🇷');
      expect(CountryNormalizer.flag('UAE'), '🇦🇪');
      expect(CountryNormalizer.flag('Atlantis'), '🌍');
    });
  });

  group('計數與去重', () {
    test('countByCountry：不同寫法合併計數', () {
      final result = CountryNormalizer.countByCountry(
          ['台灣', 'Taiwan', '臺灣', 'Japan', '日本', null, '  ', 'Atlantis']);
      expect(result.map((e) => (e.key, e.value)).toList(), [
        ('Taiwan', 3),
        ('Japan', 2),
        ('Atlantis', 1),
      ]);
    });

    test('distinctKeys：正規化後去重並排序', () {
      expect(
        CountryNormalizer.distinctKeys(['台灣', 'Taiwan', '南韓', '韓國', null, '']),
        ['South Korea', 'Taiwan'],
      );
    });

    test('matchesAny', () {
      expect(CountryNormalizer.matchesAny('臺灣', {'Taiwan'}), isTrue);
      expect(CountryNormalizer.matchesAny('日本', {'Taiwan'}), isFalse);
      expect(CountryNormalizer.matchesAny(null, {'Taiwan'}), isFalse);
    });
  });

  group('單一來源與相容介面', () {
    test('countryNameMap 由 kCountries 產生：61 國、順序相同', () {
      expect(countryNameMap, hasLength(61));
      expect(countryNameMap.keys.toList(), [for (final c in kCountries) c.key]);
    });

    test('韓國統一顯示「韓國」，「南韓」為別名', () {
      expect(countryNameMap['South Korea'], '韓國');
      expect(countryDisplayName('South Korea', isZh: true), '韓國');
      expect(toEnglishName('南韓'), 'South Korea');
      expect(countryFlag('南韓'), '🇰🇷');
    });

    test('前往首都清單的每個國家都在對照表中，顯示名稱與表單一致', () {
      for (final key in kCountryCapitals.keys) {
        expect(countryNameMap.containsKey(key), isTrue, reason: key);
        expect(countryDisplayName(key, isZh: true), countryNameMap[key]);
        expect(countryDisplayName(key, isZh: false), key);
        expect(countryFlag(key), isNot('🌍'), reason: key);
      }
    });

    test('toChineseName / toEnglishName 使用同一套正規化', () {
      expect(toChineseName('Korea, Republic of'), '韓國');
      expect(toChineseName('Atlantis'), 'Atlantis');
      expect(toEnglishName('臺灣'), 'Taiwan');
      expect(toEnglishName('未知國家'), isNull);
    });
  });
}
