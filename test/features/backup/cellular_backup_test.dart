// 備份前的行動網路提示
//
// - confirmCellularBackup：非行動網路 / 偵測失敗 → 直接備份不提示；
//   行動網路 → 提示一次，「仍要備份」才繼續，取消或關閉對話框不備份
// - NetworkTypeService：原生端回傳 true / false；null、錯誤、未實作 → 視為非行動網路
// - showCellularBackupDialog：文案與按鈕回傳值

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/services/network_type_service.dart';
import 'package:travel_mark/features/backup/domain/backup_guards.dart';
import 'package:travel_mark/features/backup/presentation/pages/backup_page.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('confirmCellularBackup', () {
    Future<(bool, int)> run(
        Future<bool> Function() isCellular, bool? answer) async {
      var asked = 0;
      final proceed = await confirmCellularBackup(
        isCellular: isCellular,
        ask: () async {
          asked++;
          return answer;
        },
      );
      return (proceed, asked);
    }

    test('非行動網路：直接備份，不提示', () async {
      expect(await run(() async => false, false), (true, 0));
    });

    test('偵測失敗：視為非行動網路，直接備份，不提示', () async {
      expect(await run(() async => throw StateError('x'), false), (true, 0));
    });

    test('行動網路 + 仍要備份：提示一次後繼續', () async {
      expect(await run(() async => true, true), (true, 1));
    });

    test('行動網路 + 取消：不備份', () async {
      expect(await run(() async => true, false), (false, 1));
    });

    test('行動網路 + 點外面關閉對話框：不備份', () async {
      expect(await run(() async => true, null), (false, 1));
    });
  });

  group('NetworkTypeService', () {
    const channel = MethodChannel(NetworkTypeService.channelName);
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    Future<bool> withHandler(Future<Object?> Function(MethodCall) h) {
      messenger.setMockMethodCallHandler(channel, h);
      return NetworkTypeService().isCellular();
    }

    test('原生端回傳 true / false', () async {
      expect(await withHandler((c) async {
        expect(c.method, 'isCellular');
        return true;
      }), isTrue);
      expect(await withHandler((_) async => false), isFalse);
    });

    test('null、原生端錯誤、未實作：視為非行動網路', () async {
      expect(await withHandler((_) async => null), isFalse);
      expect(
          await withHandler(
              (_) async => throw PlatformException(code: 'NETWORK_ERROR')),
          isFalse);
      messenger.setMockMethodCallHandler(channel, null); // MissingPlugin
      expect(await NetworkTypeService().isCellular(), isFalse);
    });
  });

  group('showCellularBackupDialog', () {
    final l10n = AppLocalizations(const Locale('zh', 'TW'));

    Future<bool?> pump(WidgetTester tester, String? tapKey) async {
      bool? result = false;
      var done = false;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              result = await showCellularBackupDialog(context, l10n);
              done = true;
            },
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('目前使用行動網路，備份檔較大，建議連上 Wi-Fi。仍要備份嗎？'),
          findsOneWidget);
      if (tapKey != null) {
        await tester.tap(find.byKey(ValueKey(tapKey)));
      } else {
        await tester.tapAt(const Offset(5, 5)); // 點對話框外面
      }
      await tester.pumpAndSettle();
      expect(done, isTrue);
      return result;
    }

    testWidgets('仍要備份 → true', (tester) async {
      expect(await pump(tester, 'cellular-backup-confirm'), isTrue);
    });

    testWidgets('取消 → false', (tester) async {
      expect(await pump(tester, 'cellular-backup-cancel'), isFalse);
    });

    testWidgets('點外面關閉 → null', (tester) async {
      expect(await pump(tester, null), isNull);
    });
  });
}
