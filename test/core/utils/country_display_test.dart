// 國家名稱顯示一致性
//
// - countryLabel / tripCountryLabel：英文鍵、中文、別名（台灣、ＪＡＰＡＮ）都依語系顯示，
//   不在對照表中時顯示原字串
// - 標記分享卡：資料庫存英文鍵時，中文介面顯示中文名稱
// - 原始碼稽核：畫面程式不可再直接顯示 xxx.country 原始值，
//   也不可繞過 CountryNormalizer 直接查 countryNameMap 顯示

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/utils/country_flag.dart';
import 'package:travel_mark/core/widgets/share_card_widget.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_widgets.dart';

void main() {
  group('countryLabel', () {
    test('英文鍵、中文、別名：依語系顯示同一個名稱', () {
      for (final raw in ['Japan', '日本', 'ＪＡＰＡＮ', ' japan ']) {
        expect(countryLabel(raw, isEn: false), '🇯🇵 日本', reason: raw);
        expect(countryLabel(raw, isEn: true), '🇯🇵 Japan', reason: raw);
      }
      for (final raw in ['Taiwan', '台灣', '臺灣']) {
        expect(countryLabel(raw, isEn: false), '🇹🇼 台灣', reason: raw);
        expect(countryLabel(raw, isEn: true), '🇹🇼 Taiwan', reason: raw);
      }
    });

    test('不在對照表中：顯示原字串，不崩潰', () {
      expect(countryLabel('Atlantis', isEn: false), '🌍 Atlantis');
      expect(countryLabel('Atlantis', isEn: true), '🌍 Atlantis');
    });

    test('旅程的國家標籤與其他畫面一致（別名也能顯示中文）', () {
      final zh = AppLocalizations(const Locale('zh', 'TW'));
      final en = AppLocalizations(const Locale('en'));
      expect(tripCountryLabel('台灣', zh), '🇹🇼 台灣');
      expect(tripCountryLabel('台灣', en), '🇹🇼 Taiwan');
      expect(tripCountryLabel('Japan', zh), countryLabel('Japan', isEn: false));
    });
  });

  group('標記分享卡', () {
    MarkerEntity marker(String country) => MarkerEntity(
          id: 'm1',
          title: '淺草寺',
          country: country,
          createdAt: DateTime(2026, 12, 1),
          latitude: 35.71,
          longitude: 139.79,
          rating: 5,
        );

    Future<void> pump(
        WidgetTester tester, String country, Locale locale) async {
      await tester.pumpWidget(MaterialApp(
          locale: locale,
          supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          home: Scaffold(
              body: SingleChildScrollView(
                  child: ShareCardWidget(marker: marker(country)))),
      ));
      await tester.pumpAndSettle(); // 等語系載入
    }

    testWidgets('中文介面：英文鍵顯示為中文名稱', (tester) async {
      await pump(tester, 'Japan', const Locale('zh', 'TW'));
      expect(find.text('日本'), findsOneWidget);
      expect(find.text('Japan'), findsNothing);
    });

    testWidgets('英文介面：中文寫法顯示為英文名稱', (tester) async {
      await pump(tester, '日本', const Locale('en'));
      expect(find.text('Japan'), findsOneWidget);
      expect(find.text('日本'), findsNothing);
    });
  });

  test('原始碼稽核：畫面不直接顯示國家原始值、不繞過 CountryNormalizer', () {
    // 只檢查畫面與共用元件；資料層、遷移、匯出（CSV 存檔格式）不在此限
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) =>
            f.path.endsWith('.dart') &&
            !f.path.endsWith('.g.dart') &&
            !f.path.endsWith('.freezed.dart') &&
            (f.path.contains('presentation') ||
                f.path.contains('${Platform.pathSeparator}widgets${Platform.pathSeparator}')));

    final rawInterpolation = RegExp(r'\$\{\w+\.country!?\}');
    final rawText = RegExp(r'Text\(\s*\w+\.country!?\s*[,)]');
    final rawMapLookup = RegExp(r'countryNameMap\[\w+\]\s*\?\?');

    // PDF 的 TripPdfStopRow.country 已是 TripShareData 轉好的顯示名稱（countryLabel），不是原始值
    final allowed = {'trip_pdf_builder.dart'};

    final offenders = <String>[];
    for (final f in files.where(
        (f) => !allowed.contains(f.uri.pathSegments.last))) {
      final src = f.readAsStringSync();
      for (final re in [rawInterpolation, rawText, rawMapLookup]) {
        for (final m in re.allMatches(src)) {
          offenders.add('${f.path}: ${m.group(0)}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
