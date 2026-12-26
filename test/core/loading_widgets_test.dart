// 1.9.0 階段 B：載入元件與進度對話框
//
// - AppSpinner / TopLoadingLine：一般情況持續動畫；「減少動態效果」時靜止
// - OperationProgressDialog：百分比、步驟狀態（完成／進行中／未開始）、補充文字、取消鍵可否按
// - MapLoadingCard：顯示「已載入 / 總數」，總數未知時不顯示

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/theme/app_theme.dart';
import 'package:travel_mark/core/widgets/loading/app_loading.dart';
import 'package:travel_mark/core/widgets/loading/progress_dialog.dart';
import 'package:travel_mark/features/map/presentation/widgets/map_loading_card.dart';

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
        data: MediaQueryData(disableAnimations: reduceMotion),
        child: Scaffold(body: Center(child: child)),
      ),
    );

/// 掛上畫面後再多跑一幀：AppLocalizations 載入是非同步的，第一幀還是空白
Future<void> _pump(WidgetTester tester, Widget w) async {
  await tester.pumpWidget(w);
  await tester.pump();
}

void main() {
  group('動畫元件與減少動態效果', () {
    testWidgets('AppSpinner 一般情況持續轉動', (tester) async {
      await _pump(tester, _host(const AppSpinner()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('AppSpinner 減少動態效果時靜止', (tester) async {
      await _pump(tester, _host(const AppSpinner(), reduceMotion: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byType(AppSpinner), findsOneWidget);
    });

    testWidgets('TopLoadingLine 一般情況持續滑動', (tester) async {
      await _pump(tester, _host(const TopLoadingLine()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isTrue);
    });

    testWidgets('TopLoadingLine 減少動態效果時靜止', (tester) async {
      await _pump(tester, _host(const TopLoadingLine(), reduceMotion: true));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });

    testWidgets('骨架卡片在減少動態效果時不閃爍', (tester) async {
      await _pump(
          tester,
          _host(
            const SizedBox(
                width: 300,
                child: SkeletonCard(child: SkeletonBox(height: 80))),
            reduceMotion: true,
          ));
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.hasRunningAnimations, isFalse);
    });
  });

  group('OperationProgressDialog', () {
    const steps = ['打包', '上傳', '驗證'];

    Widget dialog(ValueNotifier<OperationProgress> n,
            {VoidCallback? onCancel}) =>
        _host(
          OperationProgressDialog(
            title: '正在備份',
            subtitle: '請勿關閉 App',
            steps: steps,
            progress: n,
            cancelLabel: '取消備份',
            cancellingLabel: '正在取消…',
            onCancel: onCancel,
          ),
          reduceMotion: true,
        );

    testWidgets('顯示百分比、步驟與補充文字，隨進度更新', (tester) async {
      final n = ValueNotifier(
          const OperationProgress(step: 0, overall: 0.15, detail: '照片 5 / 10'));
      await _pump(tester, dialog(n, onCancel: () {}));

      expect(find.text('15%'), findsOneWidget);
      expect(find.textContaining('照片 5 / 10'), findsOneWidget);
      for (var i = 0; i < steps.length; i++) {
        expect(find.byKey(Key('progress-step-$i')), findsOneWidget);
      }
      // 進行中的步驟有小轉圈，已完成的步驟有勾
      expect(find.byType(AppSpinner), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNothing);

      n.value = const OperationProgress(step: 2, overall: 0.9);
      await tester.pump();
      expect(find.text('90%'), findsOneWidget);
      expect(find.byIcon(Icons.check_rounded), findsNWidgets(2));
      expect(find.textContaining('照片 5 / 10'), findsNothing);
    });

    testWidgets('可取消時按下會呼叫；驗證中或取消中不可按', (tester) async {
      var cancelled = 0;
      final n = ValueNotifier(const OperationProgress(step: 1, overall: 0.5));
      await _pump(tester, dialog(n, onCancel: () => cancelled++));

      await tester.tap(find.byKey(const Key('progress-cancel')));
      await tester.pump();
      expect(cancelled, 1);

      n.value = n.value.copyWith(cancelling: true);
      await tester.pump();
      expect(find.text('正在取消…'), findsOneWidget);
      await tester.tap(find.byKey(const Key('progress-cancel')));
      await tester.pump();
      expect(cancelled, 1);

      n.value =
          const OperationProgress(step: 2, overall: 0.95, cancellable: false);
      await tester.pump();
      await tester.tap(find.byKey(const Key('progress-cancel')));
      await tester.pump();
      expect(cancelled, 1);
    });

    testWidgets('沒有 onCancel 時不顯示取消鍵', (tester) async {
      final n = ValueNotifier(const OperationProgress(step: 2));
      await _pump(tester, dialog(n));
      expect(find.byKey(const Key('progress-cancel')), findsNothing);
    });

    testWidgets('對話框不能用返回鍵或點外面關閉', (tester) async {
      final n = ValueNotifier(const OperationProgress(step: 0, overall: 0));
      await _pump(
          tester,
          _host(
              Builder(
                builder: (context) => TextButton(
                  onPressed: () => showOperationProgressDialog(
                    context,
                    title: '正在備份',
                    subtitle: '請勿關閉 App',
                    steps: steps,
                    progress: n,
                  ),
                  child: const Text('open'),
                ),
              ),
              reduceMotion: true));
      await tester.tap(find.text('open'));
      await tester.pump(
          const Duration(milliseconds: 500)); // 對話框裡的轉圈不會停，不能用 pumpAndSettle
      expect(
          find.byKey(const Key('operation-progress-dialog')), findsOneWidget);

      await tester.tapAt(const Offset(5, 5));
      await tester.pump(
          const Duration(milliseconds: 500)); // 對話框裡的轉圈不會停，不能用 pumpAndSettle
      expect(
          find.byKey(const Key('operation-progress-dialog')), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump(
          const Duration(milliseconds: 500)); // 對話框裡的轉圈不會停，不能用 pumpAndSettle
      expect(
          find.byKey(const Key('operation-progress-dialog')), findsOneWidget);
    });
  });

  group('MapLoadingCard', () {
    testWidgets('顯示已載入 / 總數', (tester) async {
      await _pump(
          tester,
          _host(
            const SizedBox(
                width: 320, child: MapLoadingCard(loaded: 40, total: 100)),
            reduceMotion: true,
          ));
      expect(find.text('正在載入標記…'), findsOneWidget);
      expect(find.text('40 / 100'), findsOneWidget);
    });

    testWidgets('總數未知時不顯示數字', (tester) async {
      await _pump(
          tester,
          _host(
            const SizedBox(
                width: 320, child: MapLoadingCard(loaded: 0, total: 0)),
            reduceMotion: true,
          ));
      expect(find.byKey(const Key('map-loading-count')), findsNothing);
    });
  });
}
