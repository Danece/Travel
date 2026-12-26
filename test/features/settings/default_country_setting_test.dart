import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_table.dart';
import 'package:travel_mark/features/marker/presentation/pages/create_marker_page.dart';
import 'package:travel_mark/features/settings/presentation/pages/settings_page.dart';

Widget _wrap(Widget child) {
  return ProviderScope(
    child: MaterialApp(
      locale: const Locale('zh', 'TW'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
      home: child,
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    final db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (db, _) async {
          await db.execute(MarkerTable.createTableSql);
        },
      ),
    );
    DatabaseHelper.injectForTesting(db);
  });

  tearDown(() async {
    await DatabaseHelper.instance.closeDatabase();
  });

  testWidgets('設定頁：預設國家可選擇並持久化到 SharedPreferences', (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(_wrap(const SettingsPage()));
    await tester.pumpAndSettle();

    // 「預設國家」位於頁面下方，先捲動至可見範圍
    await tester.scrollUntilVisible(find.text('預設國家'), 300);
    await tester.pumpAndSettle();

    // 初始應顯示「未設定」
    expect(find.text('未設定'), findsOneWidget);

    // 開啟下拉選單並選擇「日本」
    await tester.tap(find.text('未設定'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日本').last);
    await tester.pumpAndSettle();

    // UI 應更新為「日本」
    expect(find.text('日本'), findsOneWidget);

    // 實際持久化到 SharedPreferences
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('settings_default_country'), 'Japan');

    // 再選回「未設定」應清除持久化值：先把欄位捲到畫面中間，
    // 下拉選單才不會被畫面上緣切到（1.9.0 設定頁多了地圖標記樣式區塊）
    await Scrollable.ensureVisible(tester.element(find.text('日本')),
        alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(find.text('日本'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('未設定').last);
    await tester.pumpAndSettle();

    expect(prefs.getString('settings_default_country'), '');
  });

  testWidgets('新增地標頁：未手動選擇時自動套用預設國家', (tester) async {
    SharedPreferences.setMockInitialValues({
      'settings_default_country': 'Japan',
    });

    await tester.pumpWidget(_wrap(const CreateMarkerPage()));
    await tester.pumpAndSettle();

    // 國家欄位應已自動帶入「日本」，無需手動選擇
    expect(find.text('日本'), findsOneWidget);
  });

  testWidgets('新增地標頁：手動選擇國家會覆蓋預設國家', (tester) async {
    SharedPreferences.setMockInitialValues({
      'settings_default_country': 'Japan',
    });

    await tester.pumpWidget(_wrap(const CreateMarkerPage()));
    await tester.pumpAndSettle();
    expect(find.text('日本'), findsOneWidget);

    // 手動開啟下拉選單，改選「泰國」
    await tester.tap(find.text('日本'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('泰國').last);
    await tester.pumpAndSettle();

    expect(find.text('泰國'), findsOneWidget);
    expect(find.text('日本'), findsNothing);
  });
}
