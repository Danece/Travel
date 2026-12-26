// 1.9.0 階段 C：評分印章、種類圖示、種類下拉選單
//
// - MarkerCategory：13 種、資料庫代號不變（舊資料「娛樂」仍可讀）、不認得的值當景點
// - CategoryIcon / CategoryTile：13 種都畫得出來
// - RatingStamps：前 N 枚已蓋
// - StampRatingInput：點第 N 枚＝N 分；蓋章動畫結束後停在固定傾斜、沒有位移；
//   減少動態效果時不播動畫
// - CategoryDropdownField：展開 13 項、已選項打勾、選完收起並回呼

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/theme/app_theme.dart';
import 'package:travel_mark/core/widgets/category_dropdown.dart';
import 'package:travel_mark/core/widgets/category_icon.dart';
import 'package:travel_mark/core/widgets/rating_stamps.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_category.dart';

Widget _host(Widget child, {bool reduceMotion = false}) => MaterialApp(
      theme: AppTheme.light,
      locale: const Locale('zh', 'TW'),
      supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: MediaQuery(
        data: MediaQueryData(
            size: const Size(411, 900), disableAnimations: reduceMotion),
        child: Scaffold(
          body: SingleChildScrollView(
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        ),
      ),
    );

Future<void> _pump(WidgetTester tester, Widget w) async {
  await tester.pumpWidget(w);
  await tester.pump();
}

/// 已蓋（stamped: true）的印章畫筆數
int _stampedCount(WidgetTester tester) => tester
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .where((p) => p.painter is StampPainter)
    .where((p) => (p.painter! as StampPainter).stamped)
    .length;

/// 有狀態的整數評分，讓 StampRatingInput 真的會更新
class _RatingHost extends StatefulWidget {
  const _RatingHost({this.initial = 0});
  final int initial;
  @override
  State<_RatingHost> createState() => _RatingHostState();
}

class _RatingHostState extends State<_RatingHost> {
  late int value = widget.initial;
  @override
  Widget build(BuildContext context) => Column(
        children: [
          StampRatingInput(
              value: value, onChanged: (v) => setState(() => value = v)),
          Text('value=$value'),
        ],
      );
}

void main() {
  group('MarkerCategory', () {
    test('13 種，資料庫代號固定不變', () {
      expect(MarkerCategory.values.map((c) => c.name), [
        'attraction',
        'culture',
        'food',
        'accommodation',
        'transport',
        'shopping',
        'nature',
        'nightView',
        'hotSpring',
        'cafe',
        'market',
        'entertainment',
        'other',
      ]);
    });

    test('舊資料「娛樂」仍可讀；不認得的值當景點', () {
      expect(MarkerCategory.fromString('entertainment').label, '娛樂');
      expect(MarkerCategory.fromString('hotSpring').label, '溫泉');
      expect(MarkerCategory.fromString('???'), MarkerCategory.attraction);
    });
  });

  testWidgets('13 種圖示與圖示方塊都畫得出來', (tester) async {
    await _pump(
      tester,
      _host(Wrap(children: [
        for (final c in MarkerCategory.values) ...[
          CategoryIcon(c),
          CategoryTile(c),
        ],
      ])),
    );
    expect(tester.takeException(), isNull);
    expect(find.byType(CategoryIcon), findsNWidgets(26)); // 方塊內各含一個
  });

  testWidgets('唯讀印章：前 N 枚已蓋', (tester) async {
    await _pump(tester, _host(const RatingStamps(rating: 3)));
    expect(_stampedCount(tester), 3);
    await _pump(tester, _host(const RatingStamps(rating: 9)));
    expect(_stampedCount(tester), 5, reason: '超出範圍會被夾住');
  });

  group('StampRatingInput', () {
    testWidgets('點第 N 枚＝N 分', (tester) async {
      await _pump(tester, _host(const _RatingHost()));
      expect(_stampedCount(tester), 0);

      await tester.tap(find.byKey(const Key('stamp-4')));
      await tester.pump();
      expect(find.text('value=4'), findsOneWidget);

      await tester.tap(find.byKey(const Key('stamp-2')));
      await tester.pumpAndSettle();
      expect(find.text('value=2'), findsOneWidget);
      expect(_stampedCount(tester), 2);
    });

    testWidgets('蓋章動畫約 350ms，結束後沒有縮放、旋轉或位移殘留', (tester) async {
      await _pump(tester, _host(const _RatingHost(initial: 1)));
      final before = tester.getTopLeft(find.byKey(const Key('stamp-3')));

      await tester.tap(find.byKey(const Key('stamp-3')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue, reason: '動畫進行中');

      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.hasRunningAnimations, isFalse, reason: '約 350ms 結束');

      // 結束時：版面位置不變，旋轉回到 0（只剩畫筆內固定的 -8°），縮放回到 1
      expect(tester.getTopLeft(find.byKey(const Key('stamp-3'))), before);
      final stamp3 = find.byKey(const Key('stamp-3'));
      for (final t in tester.widgetList<Transform>(
          find.descendant(of: stamp3, matching: find.byType(Transform)))) {
        expect(t.transform.isIdentity(), isTrue);
      }
    });

    testWidgets('減少動態效果：點選後直接是蓋好的樣子', (tester) async {
      await _pump(tester, _host(const _RatingHost(), reduceMotion: true));
      await tester.tap(find.byKey(const Key('stamp-5')));
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      expect(_stampedCount(tester), 5);
    });

    test('印章固定傾斜 -8°', () {
      expect(kStampTilt, closeTo(-8 * 3.141592653589793 / 180, 1e-12));
      expect(kStampDuration, const Duration(milliseconds: 350));
    });
  });

  group('CategoryDropdownField', () {
    testWidgets('展開 13 項、已選項打勾、選完收起並回呼', (tester) async {
      MarkerCategory? picked;
      await _pump(
        tester,
        _host(CategoryDropdownField(
          value: MarkerCategory.culture,
          isEn: false,
          onChanged: (c) => picked = c,
        )),
      );
      expect(find.text('文化'), findsOneWidget);
      expect(find.byKey(const Key('category-options')), findsNothing);

      await tester.tap(find.byKey(const Key('category-dropdown')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('category-options')), findsOneWidget);
      // 已選項打勾（先檢查：清單捲到底後最上面的項目會被回收）
      expect(
        find.descendant(
          of: find.byKey(const Key('category-option-culture')),
          matching: find.byIcon(Icons.check_rounded),
        ),
        findsOneWidget,
      );
      for (final c in MarkerCategory.values) {
        await tester.scrollUntilVisible(
          find.byKey(Key('category-option-${c.name}')),
          40,
          scrollable: find.descendant(
            of: find.byKey(const Key('category-options')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(find.byKey(Key('category-option-${c.name}')), findsOneWidget);
      }

      await tester.tap(find.byKey(const Key('category-option-hotSpring')));
      await tester.pumpAndSettle();
      expect(picked, MarkerCategory.hotSpring);
      expect(find.byKey(const Key('category-options')), findsNothing);
    });
  });
}
