// 帶按鈕的 SnackBar 必須時間到自動消失
//
// Flutter 3.41 起 SnackBar 的 persist 預設為「有 action 就常駐」，
// 會讓「目前沒有進行中的行程」這類提示一直停在畫面上。
// - 行為：persist: false 的 SnackBar 在 duration 後消失；未設定時則常駐（確認 SDK 行為）
// - 原始碼守門：lib/ 內每個帶 SnackBarAction 的 SnackBar 都明確設定 persist: false

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Future<void> showBar(WidgetTester tester, {bool? persist}) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: const Text('提示'),
                duration: const Duration(seconds: 4),
                persist: persist,
                action: SnackBarAction(label: '按鈕', onPressed: () {}),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('提示'), findsOneWidget);
  }

  testWidgets('persist: false：帶按鈕的提示在時間到後自動消失', (tester) async {
    await showBar(tester, persist: false);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('提示'), findsNothing);
  });

  testWidgets('SDK 預設：帶按鈕且未設定 persist 會常駐（因此必須明確設定）',
      (tester) async {
    await showBar(tester);
    await tester.pump(const Duration(seconds: 10));
    await tester.pumpAndSettle();
    expect(find.text('提示'), findsOneWidget);
  });

  test('lib/ 內每個帶 SnackBarAction 的 SnackBar 都設定 persist: false', () {
    final offenders = <String>[];
    var actionCount = 0;
    for (final f in Directory('lib').listSync(recursive: true)) {
      if (f is! File || !f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      // 每個 action: SnackBarAction( 往回找到所屬的 SnackBar( 起點，檢查中間有 persist: false
      for (final m in RegExp(r'action:\s*SnackBarAction\(').allMatches(src)) {
        actionCount++;
        final start = src.lastIndexOf('SnackBar(', m.start);
        final segment = src.substring(start < 0 ? 0 : start, m.start);
        if (!segment.contains('persist: false')) {
          final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
          offenders.add('${f.path}:$line');
        }
      }
    }
    expect(actionCount, greaterThan(0), reason: '應掃描到帶按鈕的 SnackBar');
    expect(offenders, isEmpty, reason: '這些 SnackBar 會常駐不消失');
  });
}
