// 天氣狀況手動調整
//
// - WeatherConditionPicker：點選選取、再點取消、清單外的目前值也會顯示
// - 新增標記頁：API 沒有結果時也可手動選；儲存的代碼、描述、圖示一致
// - 編輯標記頁：可改選、可取消；氣溫與濕度維持原值

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/core/widgets/weather_condition_picker.dart';
import 'package:travel_mark/core/widgets/weather_icon_widget.dart';
import 'package:travel_mark/features/marker/data/datasources/marker_table.dart';
import 'package:travel_mark/features/marker/domain/entities/marker_entity.dart';
import 'package:travel_mark/features/marker/presentation/pages/create_marker_page.dart';
import 'package:travel_mark/features/marker/presentation/pages/marker_detail_page.dart';
import 'package:travel_mark/features/marker/presentation/providers/marker_provider.dart';
import 'package:travel_mark/features/trip/presentation/providers/trip_arrival_settings_provider.dart';

/// 記錄 edit 呼叫的標記 Notifier（不碰資料庫）
class _RecordingMarkers extends MarkerNotifier {
  final edited = <MarkerEntity>[];

  @override
  Future<List<MarkerEntity>> build() async => [];

  @override
  Future<void> edit(MarkerEntity marker) async => edited.add(marker);
}

/// 關閉自動判定到達，避免新增標記頁測試牽動旅程資料
class _ArrivalOff extends TripArrivalSettingsNotifier {
  @override
  Future<TripArrivalSettings> build() async =>
      const TripArrivalSettings(enabled: false);
}

const _delegates = <LocalizationsDelegate<dynamic>>[
  AppLocalizations.delegate,
  GlobalMaterialLocalizations.delegate,
  GlobalWidgetsLocalizations.delegate,
  GlobalCupertinoLocalizations.delegate,
];

Widget _app(Widget home, {List<Override> overrides = const []}) =>
    ProviderScope(
      overrides: overrides,
      child: MaterialApp(
        locale: const Locale('zh', 'TW'),
        localizationsDelegates: _delegates,
        supportedLocales: const [Locale('zh', 'TW'), Locale('en')],
        home: home,
      ),
    );

void main() {
  test('陰天為獨立的天氣狀況；可選清單包含晴天、陰天、雨天', () {
    expect(weatherConditionLabel('overcast'), '陰天');
    expect(weatherConditionLabel('cloudy'), '多雲');
    expect(weatherConditionLabel('不存在'), '未知');
    expect(kSelectableWeatherConditions,
        containsAll(['clear', 'overcast', 'rain']));
  });

  group('WeatherConditionPicker', () {
    testWidgets('點選選取、再點一次取消', (tester) async {
      String? value = 'clear';
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (_, setState) => WeatherConditionPicker(
              selected: value,
              onChanged: (v) => setState(() => value = v),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('雨天'));
      await tester.pump();
      expect(value, 'rain');
      await tester.tap(find.text('雨天'));
      await tester.pump();
      expect(value, isNull);
    });

    testWidgets('目前值不在可選清單內時也會顯示並呈現選取', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: WeatherConditionPicker(
              selected: 'heavy_thunderstorm', onChanged: (_) {}),
        ),
      ));
      final chip = tester.widget<ChoiceChip>(
          find.byKey(const ValueKey('weather-option-heavy_thunderstorm')));
      expect(chip.selected, isTrue);
      expect(find.text('強雷陣雨'), findsOneWidget);
    });
  });

  group('新增標記頁', () {
    setUpAll(sqfliteFfiInit);

    late Database db;

    setUp(() async {
      SharedPreferences.setMockInitialValues(
          {'settings_default_country': 'Japan'});
      db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath,
          options: OpenDatabaseOptions(
            version: 1,
            onCreate: (db, _) => db.execute(MarkerTable.createTableSql),
          ));
      DatabaseHelper.injectForTesting(db);
    });

    tearDown(() => DatabaseHelper.instance.closeDatabase());

    testWidgets('沒有 API 結果時手動選「陰天」→ 儲存代碼、描述、圖示一致', (tester) async {
      await tester.pumpWidget(_app(const CreateMarkerPage(), overrides: [
        tripArrivalSettingsProvider.overrideWith(_ArrivalOff.new),
      ]));
      await tester.pumpAndSettle();

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), '午餐');
      await tester.enterText(fields.at(2), '35');
      await tester.enterText(fields.at(3), '139');
      await tester.pumpAndSettle();

      final overcast = find.byKey(const ValueKey('weather-option-overcast'));
      await tester.scrollUntilVisible(overcast, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(overcast);
      await tester.pump();

      await tester.runAsync(() async {
        await tester.tap(find.text('儲存').first);
        await Future<void>.delayed(const Duration(milliseconds: 300));
      });
      await tester.pumpAndSettle();

      final row = (await tester.runAsync(() => db.query('markers')))!.single;
      expect(row['weather_condition'], 'overcast');
      expect(row['weather_description'], '陰天');
      expect(row['weather_icon'], 'overcast');
      expect(row['temperature'], isNull, reason: '沒有 API 結果，不編造氣溫');
    });
  });

  group('編輯標記頁', () {
    final marker = MarkerEntity(
      id: 'm1',
      title: '淺草寺',
      country: 'Japan',
      createdAt: DateTime(2026, 12, 1, 10),
      latitude: 35.71,
      longitude: 139.79,
      rating: 4,
      weatherCondition: 'clear',
      weatherDescription: '晴天',
      weatherIcon: 'clear',
      temperature: 12.5,
      humidity: 60,
    );

    Future<_RecordingMarkers> pumpEdit(WidgetTester tester) async {
      SharedPreferences.setMockInitialValues({});
      final notifier = _RecordingMarkers();
      await tester.pumpWidget(_app(EditMarkerPage(marker: marker), overrides: [
        markerNotifierProvider.overrideWith(() => notifier),
      ]));
      await tester.pumpAndSettle();
      return notifier;
    }

    Future<void> tapChip(WidgetTester tester, String code) async {
      final chip = find.byKey(ValueKey('weather-option-$code'));
      await tester.scrollUntilVisible(chip, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(chip);
      await tester.pump();
    }

    Future<void> save(WidgetTester tester) async {
      await tester.tap(find.text('儲存').first);
      await tester.pumpAndSettle();
    }

    testWidgets('晴天改為雨天：代碼、描述、圖示一起更新，氣溫濕度不變', (tester) async {
      final notifier = await pumpEdit(tester);
      final clear = tester.widget<ChoiceChip>(
          find.byKey(const ValueKey('weather-option-clear')));
      expect(clear.selected, isTrue, reason: '預設帶入原本的天氣');

      await tapChip(tester, 'rain');
      await save(tester);

      final saved = notifier.edited.single;
      expect(saved.weatherCondition, 'rain');
      expect(saved.weatherDescription, '雨天');
      expect(saved.weatherIcon, 'rain');
      expect(saved.temperature, 12.5);
      expect(saved.humidity, 60);
    });

    testWidgets('再點一次已選的天氣 → 取消，儲存為未記錄', (tester) async {
      final notifier = await pumpEdit(tester);
      await tapChip(tester, 'clear');
      await save(tester);
      final saved = notifier.edited.single;
      expect(saved.weatherCondition, isNull);
      expect(saved.weatherDescription, isNull);
      expect(saved.weatherIcon, isNull);
    });
  });
}
