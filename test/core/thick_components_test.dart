import 'package:flutter/gestures.dart' show kPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/theme/app_theme.dart';
import 'package:travel_mark/core/widgets/thick/thick.dart';

// 1.9.0 階段 A：設計 token、厚度外型與共用元件

Widget _host(Widget child, {bool reduceMotion = false, ThemeData? theme}) =>
    MaterialApp(
      theme: theme ?? AppTheme.light,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(body: Center(child: child)),
      ),
    );

void main() {
  group('ThickShape 幾何', () {
    test('內距 = 外框寬度，下方 = 底邊寬度', () {
      const s = ThickShape(radius: 18, bottomWidth: 5);
      expect(s.dimensions, const EdgeInsets.fromLTRB(1.5, 1.5, 1.5, 5));
    });

    test('按下：下沉「底邊 − 2dp」、底邊縮成 2dp，底部位置不變', () {
      const s = ThickShape(bottomWidth: 5);
      final pressed = s.pressed();
      expect(pressed.bottomWidth, 2);
      expect(pressed.sink, 3);
      // 外框底部 = rect.bottom，兩者相同
      const rect = Rect.fromLTWH(0, 0, 100, 50);
      expect(pressed.getOuterPath(rect).getBounds().bottom,
          s.getOuterPath(rect).getBounds().bottom);
      expect(pressed.getOuterPath(rect).getBounds().top, 3);
    });

    test('內側範圍扣掉外框與底邊', () {
      const s = ThickShape(radius: 18, bottomWidth: 5);
      final inner =
          s.getInnerPath(const Rect.fromLTWH(0, 0, 100, 50)).getBounds();
      expect(inner, const Rect.fromLTRB(1.5, 1.5, 98.5, 45));
    });

    test('lerp 介於兩者之間', () {
      const a = ThickShape(bottomWidth: 5);
      final b = a.pressed();
      final mid = ThickShape.lerp(a, b, 0.5);
      expect(mid.bottomWidth, 3.5);
      expect(mid.sink, 1.5);
    });
  });

  group('主題', () {
    for (final (name, theme) in [
      ('淺色', AppTheme.light),
      ('深色', AppTheme.dark),
      ('繽紛', AppTheme.colorful),
    ]) {
      test('$name：掛上色票、卡片與按鈕都是厚度外型、內文字型 Noto Sans TC', () {
        expect(theme.extension<TmPalette>(), isNotNull);
        expect(theme.cardTheme.shape, isA<ThickShape>());
        expect(theme.filledButtonTheme.style!.shape!.resolve({}),
            isA<ThickShape>());
        expect(theme.inputDecorationTheme.border, isA<ThickInputBorder>());
        expect(theme.textTheme.bodyMedium!.fontFamily, kBodyFontFamily);
      });
    }

    test('淺色主色 = #006B5E、背景 = #F3FAF7', () {
      final t = AppTheme.light;
      expect(t.colorScheme.primary, TmColors.primary);
      expect(t.scaffoldBackgroundColor, TmColors.background);
    });

    test('繽紛主題保留原本的洋紅主色', () {
      expect(AppTheme.colorful.colorScheme.primary, const Color(0xFFCC00DD));
      expect(AppTheme.colorful.extension<TmPalette>()!.primary,
          const Color(0xFFCC00DD));
    });

    test('按鈕按下狀態的外型會下沉', () {
      final shape = AppTheme.light.filledButtonTheme.style!.shape!
          .resolve({WidgetState.pressed}) as ThickShape;
      expect(shape.sink, greaterThan(0));
      expect(shape.bottomWidth, TmThickness.pressedBottom);
    });
  });

  group('ThickButton', () {
    testWidgets('點擊會呼叫 onPressed', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(ThickButton(
        onPressed: () => taps++,
        child: const Text('儲存'),
      )));
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();
      expect(taps, 1);
    });

    testWidgets('停用時點擊無反應', (tester) async {
      await tester.pumpWidget(_host(const ThickButton(
        onPressed: null,
        child: Text('儲存'),
      )));
      await tester.tap(find.text('儲存'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    testWidgets('按住時面下沉；放開回原位', (tester) async {
      await tester.pumpWidget(_host(ThickButton(
        onPressed: () {},
        child: const Text('按我'),
      )));
      ThickShape currentShape() => tester
          .widget<Material>(find.descendant(
              of: find.byType(ThickButton), matching: find.byType(Material)))
          .shape! as ThickShape;

      expect(currentShape().sink, 0);
      final gesture =
          await tester.startGesture(tester.getCenter(find.text('按我')));
      await tester.pumpAndSettle();
      expect(currentShape().sink, 3);
      expect(currentShape().bottomWidth, 2);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(currentShape().sink, 0);
    });

    testWidgets('減少動態效果：按下直接到終態，不需等待動畫', (tester) async {
      await tester.pumpWidget(_host(
        ThickButton(onPressed: () {}, child: const Text('按我')),
        reduceMotion: true,
      ));
      await tester.startGesture(tester.getCenter(find.text('按我')));
      // 等手勢判定為「按下」（kPressTimeout），之後只再 pump 一幀
      await tester.pump(kPressTimeout);
      await tester.pump();
      final shape = tester
          .widget<Material>(find.descendant(
              of: find.byType(ThickButton), matching: find.byType(Material)))
          .shape! as ThickShape;
      // 只 pump 一幀就已經是終態（下沉 3dp），代表沒有播放按壓動畫
      expect(shape.sink, 3);
    });

    testWidgets('快捷按鈕：圖示在上、文字在下', (tester) async {
      await tester.pumpWidget(_host(ThickButton.quick(
        icon: Icons.map_outlined,
        label: '開啟地圖',
        onPressed: () {},
      )));
      final icon = tester.getCenter(find.byIcon(Icons.map_outlined));
      final text = tester.getCenter(find.text('開啟地圖'));
      expect(icon.dy, lessThan(text.dy));
      expect(tester.getSize(find.byType(ThickButton)).height,
          greaterThanOrEqualTo(88));
    });
  });

  group('其他元件', () {
    testWidgets('ThickCard 可點擊', (tester) async {
      var taps = 0;
      await tester.pumpWidget(_host(ThickCard(
        onTap: () => taps++,
        child: const Text('卡片'),
      )));
      await tester.tap(find.text('卡片'));
      expect(taps, 1);
    });

    testWidgets('StatusChip：已到達顯示勾勾，略過不顯示', (tester) async {
      await tester.pumpWidget(_host(const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          StatusChip(label: '已到達', kind: StatusChipKind.ok),
          StatusChip(label: '略過', kind: StatusChipKind.warn),
        ],
      )));
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      expect(find.text('略過'), findsOneWidget);
      expect(tester.getSize(find.byType(StatusChip).first).height, 22);
    });

    testWidgets('ThickProgressBar：超出範圍會夾在 0–100%', (tester) async {
      await tester.pumpWidget(_host(const SizedBox(
        width: 200,
        child: ThickProgressBar(value: 1.7, semanticsLabel: '進度'),
      )));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byType(ThickProgressBar)),
        matchesSemantics(label: '進度', value: '100%'),
      );
    });

    testWidgets('ThickSwitch 點擊切換', (tester) async {
      var value = false;
      await tester.pumpWidget(_host(StatefulBuilder(
        builder: (context, setState) => ThickSwitch(
          value: value,
          onChanged: (v) => setState(() => value = v),
        ),
      )));
      expect(tester.getSize(find.byType(ThickSwitch)),
          const Size(ThickSwitch.width, ThickSwitch.height));
      await tester.tap(find.byType(ThickSwitch));
      await tester.pumpAndSettle();
      expect(value, isTrue);
    });

    testWidgets('ThickSegmented 點選切換', (tester) async {
      var selected = 'plan';
      await tester.pumpWidget(_host(StatefulBuilder(
        builder: (context, setState) => SizedBox(
          width: 300,
          child: ThickSegmented<String>(
            segments: const [
              ThickSegment(value: 'plan', label: '旅程規劃'),
              ThickSegment(value: 'record', label: '旅程紀錄'),
            ],
            selected: selected,
            onChanged: (v) => setState(() => selected = v),
          ),
        ),
      )));
      await tester.tap(find.text('旅程紀錄'));
      await tester.pumpAndSettle();
      expect(selected, 'record');
    });
  });
}
