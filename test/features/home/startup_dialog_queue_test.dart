// e. 啟動對話框佇列：每次啟動最多一個、順序正確、下次啟動輪到下一個
// d. 旅程狀態提示的按鈕行為：切換、稍後、不再提醒、查看總結（同時改為已完成）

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
import 'package:travel_mark/features/home/presentation/startup_dialog_queue.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_table.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/domain/entities/trip_status.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_provider.dart';
import 'package:travel_mark/features/trip/presentation/widgets/trip_status_prompt.dart';

import '../trip/support/fake_trip_repository.dart';

class _EmptyMarkers extends MarkerNotifier {
  @override
  Future<List<MarkerEntity>> build() async => [];
}

const _summary = CountryMigrationSummary(
  markerChanges: [
    CountryChange(from: '台灣', to: 'Taiwan', count: 3),
  ],
  tripChanges: [],
  unrecognized: {},
);

const _localizations = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

void main() {
  late FakeTripRepository repo;
  final today = DateTime(2026, 12, 2, 9);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    HomePage.resetStartupDialogsForTesting();
    HomePage.clockForTesting = () => today;
    repo = FakeTripRepository();
    final db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) => db.execute(MarkerTable.createTableSql),
        ));
    DatabaseHelper.injectForTesting(db);
  });

  tearDown(() async {
    HomePage.clockForTesting = null;
    await DatabaseHelper.instance.closeDatabase();
  });

  Widget home() => ProviderScope(
        overrides: [
          travelSummaryProvider.overrideWith((ref) async => TravelSummaryEntity(
                totalMarkers: 0,
                totalCountries: 0,
                averageRating: 0,
                lastUpdated: DateTime(2024),
              )),
          markerNotifierProvider.overrideWith(_EmptyMarkers.new),
          tripListProvider.overrideWith((ref) async => []),
          tripRepositoryProvider.overrideWithValue(repo),
        ],
        child: const MaterialApp(
          locale: Locale('zh', 'TW'),
          localizationsDelegates: _localizations,
          supportedLocales: [Locale('zh', 'TW'), Locale('en')],
          home: HomePage(),
        ),
      );

  /// 模擬重新啟動 App 並開啟首頁
  Future<void> launch(WidgetTester tester) async {
    HomePage.resetStartupDialogsForTesting();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(home());
    await tester.pumpAndSettle();
  }

  final migrationTitle = find.textContaining('已整合國家名稱');
  final tripPrompt = find.text('「東京五日遊」今天開始，要切換為進行中嗎？');
  final backupTitle = find.text('提醒備份');

  testWidgets('e. 三個條件同時成立：每次啟動只出現一個，依序輪替', (tester) async {
    SharedPreferences.setMockInitialValues({
      'db_country_migration_v5_summary': _summary.toJsonString(),
      'backup_has_unbacked_changes': true,
    });
    repo.trips['t'] = testTrip('t',
        name: '東京五日遊', start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 5));

    // 第 1 次啟動：國家整合摘要（最高優先），其他都不出現
    await launch(tester);
    expect(migrationTitle, findsOneWidget);
    expect(tripPrompt, findsNothing);
    expect(backupTitle, findsNothing);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('知道了'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing, reason: '關掉後同一次啟動不再接著彈出');

    // 第 2 次啟動：旅程狀態提示；按「稍後」
    await launch(tester);
    expect(tripPrompt, findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('稍後'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(repo.trips['t']!.status, TripStatus.planning, reason: '稍後不改狀態');

    // 第 3 次啟動：輪到備份提醒（不會因為一直按稍後而被旅程提示擋住）
    await launch(tester);
    expect(backupTitle, findsOneWidget);
    expect(tripPrompt, findsNothing);
    await tester.tap(find.text('稍後提醒'));
    await tester.pumpAndSettle();

    // 第 4 次啟動：摘要已清除，回到旅程提示
    await launch(tester);
    expect(migrationTitle, findsNothing);
    expect(tripPrompt, findsOneWidget);
  });

  testWidgets('同一次執行中回到首頁不會再顯示', (tester) async {
    SharedPreferences.setMockInitialValues({'backup_has_unbacked_changes': true});
    await launch(tester);
    expect(backupTitle, findsOneWidget);
    await tester.tap(find.text('稍後提醒'));
    await tester.pumpAndSettle();

    // 沒有重置旗標：模擬切換分頁後回到首頁
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(home());
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
  });

  group('d. 旅程狀態提示的按鈕', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
      repo.trips['t'] = testTrip('t',
          name: '東京五日遊', start: DateTime(2026, 12, 1), end: DateTime(2026, 12, 5));
    });

    testWidgets('切換 → 改為進行中，並設定備份旗標', (tester) async {
      await launch(tester);
      await tester.tap(find.text('切換'));
      await tester.pumpAndSettle();
      expect(repo.trips['t']!.status, TripStatus.ongoing);
      expect(await PreferencesService.instance.getHasUnbackedChanges(), isTrue);

      await launch(tester);
      expect(tripPrompt, findsNothing, reason: '已是進行中、尚未結束 → 不再提示');
    });

    testWidgets('不再提醒此旅程 → 記住 id，之後不再提示，狀態不變', (tester) async {
      await launch(tester);
      await tester.tap(find.text('不再提醒此旅程'));
      await tester.pumpAndSettle();
      expect(await PreferencesService.instance.getTripPromptDismissedIds(), {'t'});
      expect(repo.trips['t']!.status, TripStatus.planning);

      await launch(tester);
      expect(tripPrompt, findsNothing);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('結束日已過的進行中旅程：查看總結 → 改為已完成並開啟總結', (tester) async {
      repo.trips['t'] = repo.trips['t']!.copyWith(
          status: TripStatus.ongoing, endDate: DateTime(2026, 12, 1));
      final opened = <String>[];
      await tester.pumpWidget(ProviderScope(
        overrides: [tripRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(
          localizationsDelegates: _localizations,
          locale: const Locale('zh', 'TW'),
          supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
          home: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => maybeShowTripStatusPrompt(context, ref,
                  clock: () => today,
                  openSummary: (_, id) => opened.add(id)),
              child: const Text('start'),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('start'));
      await tester.pumpAndSettle();

      expect(find.text('「東京五日遊」已結束，要查看總結並標記為已完成嗎？'), findsOneWidget);
      await tester.tap(find.text('查看總結'));
      await tester.pumpAndSettle();
      expect(repo.trips['t']!.status, TripStatus.done);
      expect(opened, ['t']);

      // 已完成：不再提示
      await tester.tap(find.text('start'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('runStartupDialogQueue（不依賴畫面）', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('只顯示第一個條件成立者；全都不成立回傳 null 且不記錄', () async {
      final calls = <StartupDialogKind>[];
      StartupDialogEntry e(StartupDialogKind k, bool show) =>
          StartupDialogEntry(k, () async {
            calls.add(k);
            return show;
          });

      final shown = await runStartupDialogQueue([
        e(StartupDialogKind.countryMigration, false),
        e(StartupDialogKind.tripStatus, true),
        e(StartupDialogKind.backupReminder, true),
      ]);
      expect(shown, StartupDialogKind.tripStatus);
      expect(calls, [StartupDialogKind.countryMigration, StartupDialogKind.tripStatus],
          reason: '顯示一個後就停止，不檢查後面的');

      calls.clear();
      SharedPreferences.setMockInitialValues({});
      expect(
          await runStartupDialogQueue([
            e(StartupDialogKind.countryMigration, false),
            e(StartupDialogKind.backupReminder, false),
          ]),
          isNull);
      expect(await PreferencesService.instance.getLastStartupDialog(), isNull);
    });

    test('從上次顯示的下一個開始輪替，到尾端回到開頭', () async {
      StartupDialogEntry always(StartupDialogKind k) =>
          StartupDialogEntry(k, () async => true);
      final entries = [
        always(StartupDialogKind.countryMigration),
        always(StartupDialogKind.tripStatus),
        always(StartupDialogKind.backupReminder),
      ];
      final order = [
        for (var i = 0; i < 4; i++) await runStartupDialogQueue(entries),
      ];
      expect(order, [
        StartupDialogKind.countryMigration,
        StartupDialogKind.tripStatus,
        StartupDialogKind.backupReminder,
        StartupDialogKind.countryMigration,
      ]);
    });

    test('單一項目拋出例外時略過，繼續下一個', () async {
      final shown = await runStartupDialogQueue([
        StartupDialogEntry(StartupDialogKind.countryMigration,
            () async => throw StateError('壞掉')),
        StartupDialogEntry(StartupDialogKind.tripStatus, () async => true),
      ]);
      expect(shown, StartupDialogKind.tripStatus);
    });
  });
}
