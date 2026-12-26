// 共用「⋮」選單與共用刪除確認對話框
//
// - ActionMenuButton：順序固定為 編輯 → 分享 → 頁面特有項目 → 刪除；
//   沒有的項目略過、其餘順序不變；刪除最後、紅色、前面有分隔線
// - confirmDelete：標題 / 內文 / 按鈕統一；取消、點外面回傳 false，確認回傳 true

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/widgets/action_menu.dart';
import 'package:travel_mark/core/widgets/delete_confirm_dialog.dart';
import 'package:travel_mark/core/widgets/loading/app_loading.dart';

/// 選單打開後，依畫面由上到下的項目 key（action-menu-xxx 的 xxx）
List<String> menuOrder(WidgetTester tester) {
  final items = find.byWidgetPredicate((w) =>
      w is PopupMenuItem &&
      w.key is ValueKey<String> &&
      (w.key as ValueKey<String>).value.startsWith('action-menu-'));
  final entries = [
    for (final e in items.evaluate())
      (
        tester.getTopLeft(find.byWidget(e.widget)).dy,
        (e.widget.key as ValueKey<String>).value.substring('action-menu-'.length),
      ),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return [for (final e in entries) e.$2];
}

void main() {
  group('ActionMenuButton', () {
    final calls = <String>[];

    Future<void> pumpMenu(WidgetTester tester, ActionMenuButton menu) async {
      calls.clear();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(appBar: AppBar(actions: [menu])),
      ));
      await tester.tap(find.byType(ActionMenuButton));
      await tester.pumpAndSettle();
    }

    ActionMenuExtra extra(String id) => ActionMenuExtra(
        id: id, label: id, icon: Icons.star, onSelected: () => calls.add(id));

    testWidgets('順序固定：編輯、分享、特有項目（依傳入順序）、刪除', (tester) async {
      await pumpMenu(
        tester,
        ActionMenuButton(
          // 故意以不同順序傳入參數：順序仍由元件決定
          onDelete: () => calls.add('delete'),
          extras: [extra('summary'), extra('rematch')],
          onShare: () => calls.add('share'),
          onEdit: () => calls.add('edit'),
        ),
      );
      expect(menuOrder(tester),
          ['edit', 'share', 'extra-summary', 'extra-rematch', 'delete']);
      expect(find.byType(PopupMenuDivider), findsOneWidget,
          reason: '刪除前有分隔線');

      // 刪除是紅色
      final deleteText = tester.widget<Text>(find.descendant(
          of: find.byKey(const ValueKey('action-menu-delete')),
          matching: find.text('刪除')));
      expect(deleteText.style?.color, Colors.red);
    });

    testWidgets('沒有分享：不顯示分享，其餘順序不變', (tester) async {
      await pumpMenu(
        tester,
        ActionMenuButton(
          onEdit: () {},
          extras: [extra('status')],
          onDelete: () {},
        ),
      );
      expect(menuOrder(tester), ['edit', 'extra-status', 'delete']);
      expect(find.byKey(const ValueKey('action-menu-share')), findsNothing);
    });

    testWidgets('只有刪除：沒有分隔線', (tester) async {
      await pumpMenu(tester, ActionMenuButton(onDelete: () {}));
      expect(menuOrder(tester), ['delete']);
      expect(find.byType(PopupMenuDivider), findsNothing);
    });

    testWidgets('點選項目呼叫對應的 callback', (tester) async {
      await pumpMenu(
        tester,
        ActionMenuButton(
          onEdit: () => calls.add('edit'),
          onShare: () => calls.add('share'),
          onDelete: () => calls.add('delete'),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('action-menu-share')));
      await tester.pumpAndSettle();
      expect(calls, ['share']);
    });

    testWidgets('busy / enabled=false 時停用', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Column(children: [
            ActionMenuButton(key: const ValueKey('busy'), busy: true, onDelete: () {}),
            ActionMenuButton(
                key: const ValueKey('off'), enabled: false, onDelete: () {}),
          ]),
        ),
      ));
      for (final k in ['busy', 'off']) {
        final menu = tester.widget<PopupMenuButton<String>>(find.descendant(
            of: find.byKey(ValueKey(k)),
            matching: find.byType(PopupMenuButton<String>)));
        expect(menu.enabled, isFalse, reason: k);
      }
      expect(find.byType(AppSpinner), findsOneWidget);
    });
  });

  group('confirmDelete', () {
    Future<bool?> run(WidgetTester tester, DeleteTarget target,
        {String? name, String? tap}) async {
      bool? result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async =>
                result = await confirmDelete(context, target: target, name: name),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      if (tap == null) return null;
      if (tap == 'outside') {
        await tester.tapAt(const Offset(5, 5));
      } else {
        await tester.tap(find.byKey(ValueKey(tap)));
      }
      await tester.pumpAndSettle();
      return result;
    }

    const expected = {
      DeleteTarget.trip: (
        '刪除旅程',
        '確定要刪除「東京」嗎？\n會一併刪除此旅程的所有地點與花費，不會刪除任何標記。\n此操作無法復原。'
      ),
      DeleteTarget.stop: (
        '刪除地點',
        '確定要刪除「東京」嗎？\n關聯此地點的花費會保留，但不再關聯任何地點；不會刪除任何標記。\n此操作無法復原。'
      ),
      DeleteTarget.expense: (
        '刪除花費',
        '確定要刪除「東京」嗎？\n只會刪除這一筆花費。\n此操作無法復原。'
      ),
      DeleteTarget.marker: (
        '刪除標記',
        '確定要刪除「東京」嗎？\n只會刪除這個標記；旅程中來自此標記的地點會保留。\n此操作無法復原。'
      ),
      DeleteTarget.photo: (
        '刪除照片',
        '確定要刪除「東京」嗎？\n只會從這個標記移除這張照片。\n此操作無法復原。'
      ),
    };

    for (final target in DeleteTarget.values) {
      testWidgets('${target.name}：標題、內文（含連帶影響）、按鈕文案統一', (tester) async {
        await run(tester, target, name: '東京');
        final (title, content) = expected[target]!;
        expect(find.text(title), findsOneWidget);
        expect(find.text(content), findsOneWidget);
        expect(
            find.descendant(
                of: find.byKey(const ValueKey('delete-confirm-cancel')),
                matching: find.text('取消')),
            findsOneWidget);
        final ok = tester.widget<FilledButton>(
            find.byKey(const ValueKey('delete-confirm-ok')));
        expect(ok.style?.backgroundColor?.resolve({}), Colors.red);
        expect(
            find.descendant(
                of: find.byKey(const ValueKey('delete-confirm-ok')),
                matching: find.text('刪除')),
            findsOneWidget);
      });
    }

    testWidgets('沒有名稱時內文省略名稱', (tester) async {
      await run(tester, DeleteTarget.expense);
      expect(find.text('確定要刪除嗎？\n只會刪除這一筆花費。\n此操作無法復原。'),
          findsOneWidget);
    });

    testWidgets('取消 → false；點外面 → false；刪除 → true', (tester) async {
      expect(
          await run(tester, DeleteTarget.trip, tap: 'delete-confirm-cancel'),
          isFalse);
      expect(await run(tester, DeleteTarget.trip, tap: 'outside'), isFalse);
      expect(await run(tester, DeleteTarget.trip, tap: 'delete-confirm-ok'),
          isTrue);
    });
  });
}
