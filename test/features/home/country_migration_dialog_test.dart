// v5 國家名稱整合摘要 Dialog 測試
//
// - 明細文字：舊字串 → 英文鍵與筆數、旅程筆數、無法辨識清單（空白顯示「（空白）」）
// - 有摘要時首頁顯示一次，按「知道了」後清除，不再顯示
// - 沒有改動的摘要不顯示
// - 首頁順序：先顯示整合摘要，再顯示備份提醒（遷移會設定備份旗標）

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/features/home/domain/entities/travel_summary_entity.dart';
import 'package:travel_mark/features/home/presentation/pages/home_page.dart';
import 'package:travel_mark/features/home/presentation/providers/home_provider.dart';
import 'package:travel_mark/features/home/presentation/widgets/country_migration_dialog.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_table.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

import '../trip/support/fake_trip_repository.dart';

const _summary = CountryMigrationSummary(
  markerChanges: [
    CountryChange(from: '台灣', to: 'Taiwan', count: 133),
    CountryChange(from: '英國', to: 'United Kingdom', count: 63),
  ],
  tripChanges: [CountryChange(from: '臺灣', to: 'Taiwan', count: 2)],
  unrecognized: {'Atlantis': 1, '': 2},
);

class _EmptyMarkers extends MarkerNotifier {
  @override
  Future<List<MarkerEntity>> build() async => [];
}

Widget _home() => ProviderScope(
      overrides: [
        travelSummaryProvider.overrideWith((ref) async => TravelSummaryEntity(
              totalMarkers: 0,
              totalCountries: 0,
              averageRating: 0,
              lastUpdated: DateTime(2024),
            )),
        markerNotifierProvider.overrideWith(_EmptyMarkers.new),
        // 首頁「記一筆」捷徑會讀取旅程；以空清單取代，避免併發查詢鎖死
        tripListProvider.overrideWith((ref) async => []),
        // 啟動時的旅程狀態提示會讀取旅程：以空的記憶體 repository 取代
        tripRepositoryProvider.overrideWithValue(FakeTripRepository()),
      ],
      child: const MaterialApp(
        locale: Locale('zh', 'TW'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: [Locale('zh', 'TW'), Locale('en')],
        home: HomePage(),
      ),
    );

void main() {
  setUpAll(sqfliteFfiInit);

  setUp(() async {
    HomePage.resetStartupDialogsForTesting();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => db.execute(MarkerTable.createTableSql),
        ));
    DatabaseHelper.injectForTesting(db);
  });

  tearDown(() => DatabaseHelper.instance.closeDatabase());

  test('明細文字', () {
    final l10n = AppLocalizations(const Locale('zh', 'TW'));
    expect(
      countryMigrationDetails(_summary, l10n),
      '「台灣」→ Taiwan：133 筆\n'
      '「英國」→ United Kingdom：63 筆\n'
      '旅程：2 筆已整合\n'
      '\n'
      '以下國家名稱無法辨識，已保持原樣：\n'
      '（空白）（2 筆）\n'
      'Atlantis（1 筆）',
    );
  });

  testWidgets('首頁：先顯示整合摘要，按「知道了」後清除；備份提醒留到下次啟動', (tester) async {
    SharedPreferences.setMockInitialValues({
      'db_country_migration_v5_summary': _summary.toJsonString(),
      'backup_has_unbacked_changes': true,
    });

    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();

    expect(find.text('已整合國家名稱：共 196 筆標記'), findsOneWidget);
    expect(find.textContaining('「台灣」→ Taiwan：133 筆'), findsOneWidget);
    expect(find.textContaining('以下國家名稱無法辨識，已保持原樣：'), findsOneWidget);
    expect(find.text('提醒備份'), findsNothing, reason: '摘要先顯示');

    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    expect(await PreferencesService.instance.getCountryMigrationSummary(), isNull);
    expect(find.text('提醒備份'), findsNothing, reason: '每次啟動最多顯示一個');

    // 模擬重新啟動：輪到備份提醒
    HomePage.resetStartupDialogsForTesting();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();
    expect(find.text('提醒備份'), findsOneWidget, reason: '下次啟動輪到備份提醒');
    expect(find.textContaining('已整合國家名稱'), findsNothing);
  });

  testWidgets('按過「知道了」後再次開啟首頁不再顯示', (tester) async {
    SharedPreferences.setMockInitialValues({
      'db_country_migration_v5_summary': _summary.toJsonString(),
    });
    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();

    HomePage.resetStartupDialogsForTesting();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();
    expect(find.textContaining('已整合國家名稱'), findsNothing);
  });

  testWidgets('沒有改動的摘要不顯示，並被清除', (tester) async {
    const noChange = CountryMigrationSummary(
        markerChanges: [], tripChanges: [], unrecognized: {'Atlantis': 1});
    SharedPreferences.setMockInitialValues({
      'db_country_migration_v5_summary': noChange.toJsonString(),
    });
    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();

    expect(find.textContaining('已整合國家名稱'), findsNothing);
    expect(await PreferencesService.instance.getCountryMigrationSummary(), isNull);
  });

  testWidgets('沒有摘要時不顯示', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(_home());
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });
}
