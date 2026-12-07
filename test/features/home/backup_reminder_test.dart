import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/features/home/presentation/pages/home_page.dart';
import 'package:travel_mark/features/home/presentation/providers/home_provider.dart';
import 'package:travel_mark/features/home/domain/entities/travel_summary_entity.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_table.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';

import '../trip/support/fake_trip_repository.dart';

// HomePage 的對話框邏輯與 DB 無關；以 overrides 餵入固定資料，
// 避免 sqflite_common_ffi 在測試環境下與 travelSummaryProvider／
// markerNotifierProvider 同時併發查詢時發生鎖死。
Widget _wrapHome() {
  return ProviderScope(
    overrides: [
      travelSummaryProvider.overrideWith((ref) async => TravelSummaryEntity(
            totalMarkers: 0,
            totalCountries: 0,
            averageRating: 0,
            lastUpdated: DateTime(2024, 1, 1),
          )),
      markerNotifierProvider.overrideWith(() => _FakeMarkerNotifier()),
      // 首頁「記一筆」捷徑會讀取旅程；以空清單取代
      tripListProvider.overrideWith((ref) async => []),
      // 啟動時的旅程狀態提示會讀取旅程：以空的記憶體 repository 取代
      tripRepositoryProvider.overrideWithValue(FakeTripRepository()),
    ],
    child: MaterialApp(
      locale: const Locale('zh', 'TW'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
      home: const HomePage(),
    ),
  );
}

class _FakeMarkerNotifier extends MarkerNotifier {
  @override
  Future<List<MarkerEntity>> build() async => [];
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  setUp(() async {
    // 每個測試案例都應獨立驗證「首頁開啟時是否提醒」，重置 once-per-session 旗標
    HomePage.resetStartupDialogsForTesting();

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

  testWidgets('有尚未備份的新增/修改資料時，開啟首頁會顯示備份提醒', (tester) async {
    SharedPreferences.setMockInitialValues({
      'backup_has_unbacked_changes': true,
    });

    await tester.pumpWidget(_wrapHome());
    await tester.pumpAndSettle();

    expect(find.text('提醒備份'), findsOneWidget);
    expect(
      find.text('你已新增或修改旅遊紀錄，但尚未備份過。建議立即備份以避免資料遺失。'),
      findsOneWidget,
    );
  });

  testWidgets('已備份過但之後有新增資料時，提醒內容會顯示距上次備份的天數', (tester) async {
    final fiveDaysAgo =
        DateTime.now().subtract(const Duration(days: 5, hours: 1));
    SharedPreferences.setMockInitialValues({
      'backup_has_unbacked_changes': true,
      'backup_last_backup_at': fiveDaysAgo.toIso8601String(),
    });

    await tester.pumpWidget(_wrapHome());
    await tester.pumpAndSettle();

    expect(find.text('提醒備份'), findsOneWidget);
    expect(
      find.text('你已有新增或修改的資料，距離上次備份已經 5 天了。建議立即備份以避免資料遺失。'),
      findsOneWidget,
    );
  });

  testWidgets('沒有尚未備份的資料時，開啟首頁不會顯示備份提醒', (tester) async {
    SharedPreferences.setMockInitialValues({
      'backup_has_unbacked_changes': false,
    });

    await tester.pumpWidget(_wrapHome());
    await tester.pumpAndSettle();

    expect(find.text('提醒備份'), findsNothing);
  });

  test('新增地標後會標記「尚未備份」狀態', () async {
    SharedPreferences.setMockInitialValues({});
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(await PreferencesService.instance.getHasUnbackedChanges(), false);

    await container.read(markerNotifierProvider.notifier).add(
          title: 'Test Marker',
          country: 'Japan',
          latitude: 35.0,
          longitude: 139.0,
          rating: 5,
        );

    expect(await PreferencesService.instance.getHasUnbackedChanges(), true);
  });

  group('備份頁「上次備份」狀態文字', () {
    final l10n = AppLocalizations(const Locale('zh', 'TW'));

    test('從未備份過', () {
      expect(l10n.lastBackupNever, '尚未備份過');
    });

    test('今天已備份（0 天）', () {
      expect(l10n.lastBackupDaysAgo(0), '今天已備份');
    });

    test('N 天前備份', () {
      expect(l10n.lastBackupDaysAgo(3), '上次備份：3 天前');
    });
  });
}
