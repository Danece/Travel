// 資料庫 v4 → v5 遷移測試：markers.country / trips.country 整合為英文鍵
//
//   a. markers：各種寫法遷移正確、Atlantis 與空字串保持原樣、其他欄位逐筆完全相同
//   b. trips：country 整合，其他欄位與 trip_stops、trip_expenses 完全不變
//   c. 冪等：連續開啟 3 次結果相同，.pre_v5.bak 只有一份且內容是遷移前資料
//   d. 遷移中途失敗（更新 trips 時）→ 版本維持 4，兩張表的 country 都未被改動
//   e. 遷移摘要：筆數正確、無法辨識清單只含 Atlantis 與空白
//   f. 還原 v4 備份 → 自動升級到 v5、產生摘要、備份旗標為 true
//   g. 全新安裝（onCreate）不產生 .bak、不產生摘要
//   h. 以 5 月備份的資料結構（v2）與分布模擬：Taiwan 133 / United Kingdom 63 /
//      France 57 / Japan 10，總數 263，無無法辨識項目

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/country_migration_v5.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/core/utils/country_normalizer.dart';
import 'package:travel_mark/core/utils/photo_path_resolver.dart';
import 'package:travel_mark/features/backup/data/restore/backup_restorer.dart';

// ── 凍結的舊版結構（不引用正式程式的建表語法）──────────────────────────────────

const _markersV3Sql = '''
  CREATE TABLE markers (
    id TEXT PRIMARY KEY, title TEXT NOT NULL, country TEXT NOT NULL,
    created_at INTEGER NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL,
    rating INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5),
    note TEXT NOT NULL DEFAULT '', photo_paths TEXT NOT NULL DEFAULT '[]',
    category TEXT NOT NULL DEFAULT 'attraction',
    weather_condition TEXT, weather_description TEXT, temperature REAL,
    humidity INTEGER, weather_icon TEXT
  )
''';

/// v4 時建立的旅程三張表與索引
const _tripTablesV4Sql = [
  '''CREATE TABLE trips (
    id TEXT PRIMARY KEY, name TEXT NOT NULL, country TEXT,
    start_date TEXT NOT NULL, end_date TEXT NOT NULL, budget REAL,
    currency TEXT NOT NULL DEFAULT 'TWD', status TEXT NOT NULL DEFAULT 'planning',
    note TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL)''',
  '''CREATE TABLE trip_stops (
    id TEXT PRIMARY KEY,
    trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
    day_index INTEGER NOT NULL, planned_time TEXT, name TEXT NOT NULL,
    latitude REAL NOT NULL, longitude REAL NOT NULL, category TEXT, budget REAL,
    status TEXT NOT NULL DEFAULT 'pending', arrived_at TEXT, arrival_source TEXT,
    marker_id TEXT, source_marker_id TEXT, sort_order INTEGER NOT NULL DEFAULT 0,
    note TEXT)''',
  '''CREATE TABLE trip_expenses (
    id TEXT PRIMARY KEY,
    trip_id TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
    stop_id TEXT REFERENCES trip_stops(id) ON DELETE SET NULL,
    amount REAL NOT NULL, category TEXT, note TEXT, spent_at TEXT NOT NULL)''',
  'CREATE INDEX idx_trip_stops_trip_day_order ON trip_stops (trip_id, day_index, sort_order)',
  'CREATE INDEX idx_trip_expenses_trip ON trip_expenses (trip_id)',
];

/// 5 月備份的結構：user_version 2（markers 只有 v1 欄位 + category）
const _markersV2Sql = [
  '''CREATE TABLE markers (
    id TEXT PRIMARY KEY, title TEXT NOT NULL, country TEXT NOT NULL,
    created_at INTEGER NOT NULL, latitude REAL NOT NULL, longitude REAL NOT NULL,
    rating INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5),
    note TEXT NOT NULL DEFAULT '', photo_paths TEXT NOT NULL DEFAULT '[]')''',
  "ALTER TABLE markers ADD COLUMN category TEXT NOT NULL DEFAULT 'attraction'",
];

/// a 的 markers：id → 遷移前 country
const _markerCountries = {
  'm01': '台灣',
  'm02': '台灣',
  'm03': '台灣',
  'm04': '英國',
  'm05': '法國',
  'm06': 'Japan',
  'm07': 'Taiwan',
  'm08': '臺灣',
  'm09': ' taiwan ',
  'm10': '台湾',
  'm11': 'Atlantis',
  'm12': '',
};

/// a 的 markers：id → 遷移後預期 country
const _expectedCountries = {
  'm01': 'Taiwan',
  'm02': 'Taiwan',
  'm03': 'Taiwan',
  'm04': 'United Kingdom',
  'm05': 'France',
  'm06': 'Japan',
  'm07': 'Taiwan',
  'm08': 'Taiwan',
  'm09': 'Taiwan',
  'm10': 'Taiwan',
  'm11': 'Atlantis',
  'm12': '',
};

void main() {
  late Directory tempDir;
  late String dbPath;
  late List<CountryMigrationSummary> reported;

  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(sqfliteFfiInit);

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('travel_mark_mig_v5_');
    dbPath = p.join(tempDir.path, 'travel_mark.db');
    reported = [];
    CountryMigrationV5.debugBeforeTable = null;
  });

  tearDown(() {
    CountryMigrationV5.debugBeforeTable = null;
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  DatabaseHelper newHelper({CountryMigrationReporter? reporter}) =>
      DatabaseHelper.forPath(dbPath,
          factory: databaseFactoryFfi,
          onCountryMigration: reporter ??
              (s) async {
                reported.add(s);
              });

  Map<String, Object?> markerRow(String id, String country, int i) => {
        'id': id,
        'title': '標記 $id',
        'country': country,
        'created_at': DateTime(2019, 4, 30 + i, 8, i).millisecondsSinceEpoch,
        'latitude': 24.736 + i * 0.001,
        'longitude': 120.89 + i * 0.002,
        'rating': (i % 5) + 1,
        'note': i.isEven ? '心得 $i' : '',
        // 舊裝置的絕對路徑
        'photo_paths': jsonEncode(
            ['/data/user/0/com.travelmark.app/app_flutter/photos/15$i.jpg']),
        'category': i.isEven ? 'food' : 'attraction',
        'weather_condition': i.isEven ? 'Rain' : null,
        'weather_description': i.isEven ? '小雨' : null,
        'temperature': i.isEven ? 18.5 + i : null,
        'humidity': i.isEven ? 80 : null,
        'weather_icon': i.isEven ? '10d' : null,
      };

  /// 以 ffi 直接建立 v4 資料庫（不經過 DatabaseHelper）
  Future<void> createV4Database({
    Map<String, String> markers = _markerCountries,
    Future<void> Function(Database db)? extra,
  }) async {
    final db = await databaseFactoryFfi.openDatabase(dbPath,
        options: OpenDatabaseOptions(
          version: 4,
          singleInstance: false,
          onCreate: (db, _) async {
            await db.execute(_markersV3Sql);
            for (final sql in _tripTablesV4Sql) {
              await db.execute(sql);
            }
          },
        ));
    var i = 0;
    for (final e in markers.entries) {
      await db.insert('markers', markerRow(e.key, e.value, i++));
    }
    await extra?.call(db);
    await db.close();
  }

  Future<Database> openReadOnly(String path) => databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false));

  Future<List<Map<String, Object?>>> rows(Database db, String table) =>
      db.query(table, orderBy: 'id');

  Future<List<Map<String, Object?>>> readRows(String path, String table) async {
    final db = await openReadOnly(path);
    try {
      return await rows(db, table);
    } finally {
      await db.close();
    }
  }

  Map<String, Object?> without(Map<String, Object?> row, String column) =>
      Map.of(row)..remove(column);

  /// b 用的旅程資料：trips 的 country 涵蓋各種情況，另有地點與花費
  Future<void> insertTrips(Database db) async {
    final trips = {'t1': '臺灣', 't2': 'Japan', 't3': null, 't4': 'Narnia', 't5': '南韓'};
    var i = 0;
    for (final e in trips.entries) {
      await db.insert('trips', {
        'id': e.key,
        'name': '旅程 ${e.key}',
        'country': e.value,
        'start_date': '2026-12-0${i + 1}',
        'end_date': '2026-12-1${i + 1}',
        'budget': 1000.0 * (i + 1),
        'currency': 'JPY',
        'status': 'planning',
        'note': i.isEven ? '備註' : null,
        'created_at': '2026-11-0${i + 1}T10:00:00.000',
        'updated_at': '2026-11-0${i + 1}T11:00:00.000',
      });
      i++;
    }
    await db.insert('trip_stops', {
      'id': 's1', 'trip_id': 't1', 'day_index': 0, 'name': '九份',
      'latitude': 25.1, 'longitude': 121.8, 'category': 'nature',
      'marker_id': 'm01', 'source_marker_id': 'm01', 'sort_order': 0,
    });
    await db.insert('trip_stops', {
      'id': 's2', 'trip_id': 't2', 'day_index': 1, 'name': '淺草',
      'latitude': 35.7, 'longitude': 139.8, 'status': 'arrived',
      'arrived_at': '2026-12-02T09:00:00.000', 'arrival_source': 'auto',
      'sort_order': 3,
    });
    await db.insert('trip_expenses', {
      'id': 'e1', 'trip_id': 't1', 'stop_id': 's1', 'amount': 120.5,
      'category': 'food', 'note': '芋圓', 'spent_at': '2026-12-01T15:00:00.000',
    });
  }

  // ══════════════════════════════════════════════════════════════════════════
  // a. markers
  // ══════════════════════════════════════════════════════════════════════════

  test('a. markers：country 符合預期，Atlantis 與空字串保持原樣，其他欄位逐筆完全相同',
      () async {
    await createV4Database();
    final before = await readRows(dbPath, 'markers');

    final helper = newHelper();
    final db = await helper.database;
    expect(await db.getVersion(), 5);

    final after = await rows(db, 'markers');
    expect(after.map((r) => r['id']), before.map((r) => r['id']),
        reason: '筆數與 id 不變');
    for (var i = 0; i < before.length; i++) {
      final id = before[i]['id'] as String;
      expect(after[i]['country'], _expectedCountries[id], reason: id);
      expect(without(after[i], 'country'), equals(without(before[i], 'country')),
          reason: '$id 除 country 外的欄位（含 photo_paths、天氣、created_at）不變');
    }
    await helper.closeDatabase();
  });

  test('a-2. markers.country 不允許 NULL（NOT NULL），因此遷移不需處理 NULL', () async {
    await createV4Database(markers: {});
    final db = await databaseFactoryFfi.openDatabase(dbPath,
        options: OpenDatabaseOptions(singleInstance: false));
    await expectLater(
        db.insert('markers', markerRow('n', 'x', 0)..['country'] = null),
        throwsA(anything));
    await db.close();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // b. trips
  // ══════════════════════════════════════════════════════════════════════════

  test('b. trips：country 整合，其他欄位與 trip_stops、trip_expenses 完全不變', () async {
    await createV4Database(extra: insertTrips);
    final tripsBefore = await readRows(dbPath, 'trips');
    final stopsBefore = await readRows(dbPath, 'trip_stops');
    final expensesBefore = await readRows(dbPath, 'trip_expenses');

    final helper = newHelper();
    final db = await helper.database;

    final trips = await rows(db, 'trips');
    expect({for (final t in trips) t['id']: t['country']}, {
      't1': 'Taiwan',
      't2': 'Japan',
      't3': null,
      't4': 'Narnia',
      't5': 'South Korea',
    });
    for (var i = 0; i < trips.length; i++) {
      expect(without(trips[i], 'country'), equals(without(tripsBefore[i], 'country')));
    }
    expect(await rows(db, 'trip_stops'), equals(stopsBefore));
    expect(await rows(db, 'trip_expenses'), equals(expensesBefore));
    await helper.closeDatabase();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // c. 冪等
  // ══════════════════════════════════════════════════════════════════════════

  test('c. 連續開啟 3 次結果相同；.pre_v5.bak 只有一份且是遷移前資料', () async {
    await createV4Database(extra: insertTrips);
    final markersBefore = await readRows(dbPath, 'markers');
    final tripsBefore = await readRows(dbPath, 'trips');

    List<Map<String, Object?>>? firstMarkers;
    List<Map<String, Object?>>? firstTrips;
    for (var round = 0; round < 3; round++) {
      final helper = newHelper();
      final db = await helper.database;
      final m = await rows(db, 'markers');
      final t = await rows(db, 'trips');
      firstMarkers ??= m;
      firstTrips ??= t;
      expect(m, equals(firstMarkers), reason: '第 ${round + 1} 次');
      expect(t, equals(firstTrips), reason: '第 ${round + 1} 次');
      await helper.closeDatabase();
    }
    expect(reported, hasLength(1), reason: '只有第一次升級會回報摘要');

    final baks = tempDir
        .listSync()
        .map((e) => p.basename(e.path))
        .where((n) => n.endsWith('.bak'))
        .toList();
    expect(baks, ['travel_mark.db$kPreV5BackupSuffix'],
        reason: '從 v4 升級只產生 pre_v5，且只有一份');

    final bak = '$dbPath$kPreV5BackupSuffix';
    final bakDb = await openReadOnly(bak);
    expect(await bakDb.getVersion(), 4);
    await bakDb.close();
    expect(await readRows(bak, 'markers'), equals(markersBefore));
    expect(await readRows(bak, 'trips'), equals(tripsBefore));
  });

  test('c-2. 遷移函式本身冪等：對已遷移的資料再執行一次，沒有任何改動', () async {
    await createV4Database(extra: insertTrips);
    final helper = newHelper();
    final db = await helper.database;
    final before = await rows(db, 'markers');

    final again = await db.transaction(CountryMigrationV5.migrate);

    expect(again.hasChanges, isFalse);
    expect(again.unrecognized, {'Atlantis': 1, '': 1, 'Narnia': 1});
    expect(await rows(db, 'markers'), equals(before));
    await helper.closeDatabase();
  });

  test('c-3. .pre_v5.bak 已存在時不覆蓋', () async {
    await createV4Database();
    File('$dbPath$kPreV5BackupSuffix').writeAsStringSync('existing');
    final helper = newHelper();
    await helper.database;
    await helper.closeDatabase();
    expect(File('$dbPath$kPreV5BackupSuffix').readAsStringSync(), 'existing');
  });

  // ══════════════════════════════════════════════════════════════════════════
  // d. 中途失敗 → 回滾
  // ══════════════════════════════════════════════════════════════════════════

  test('d. 更新 trips 時失敗 → 錯誤往上拋、版本維持 4、兩張表 country 都沒被改動', () async {
    await createV4Database(extra: insertTrips);
    final markersBefore = await readRows(dbPath, 'markers');
    final tripsBefore = await readRows(dbPath, 'trips');

    // markers 已更新完、進入 trips 前失敗
    CountryMigrationV5.debugBeforeTable = (table) async {
      if (table == 'trips') throw StateError('模擬遷移 trips 時失敗');
    };

    final helper = newHelper();
    await expectLater(helper.database, throwsA(isA<StateError>()));
    await helper.closeDatabase();

    final db = await openReadOnly(dbPath);
    expect(await db.getVersion(), 4);
    await db.close();
    expect(await readRows(dbPath, 'markers'), equals(markersBefore),
        reason: 'markers 已執行的 UPDATE 也一併回滾');
    expect(await readRows(dbPath, 'trips'), equals(tripsBefore));
    expect(reported, isEmpty, reason: '失敗時不回報摘要');

    // 移除故障後可正常升級
    CountryMigrationV5.debugBeforeTable = null;
    final retry = newHelper();
    expect(await (await retry.database).getVersion(), 5);
    await retry.closeDatabase();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // e. 摘要
  // ══════════════════════════════════════════════════════════════════════════

  test('e. 摘要：各舊字串筆數正確，無法辨識只有 Atlantis 與空字串', () async {
    await createV4Database();
    final helper = newHelper();
    await helper.database;
    await helper.closeDatabase();

    final s = reported.single;
    expect(s.markerChanges.toSet(), {
      const CountryChange(from: '台灣', to: 'Taiwan', count: 3),
      const CountryChange(from: '英國', to: 'United Kingdom', count: 1),
      const CountryChange(from: '法國', to: 'France', count: 1),
      const CountryChange(from: '臺灣', to: 'Taiwan', count: 1),
      const CountryChange(from: ' taiwan ', to: 'Taiwan', count: 1),
      const CountryChange(from: '台湾', to: 'Taiwan', count: 1),
    });
    expect(s.markerChanges.first,
        const CountryChange(from: '台灣', to: 'Taiwan', count: 3),
        reason: '依筆數由多到少');
    expect(s.markerChangedCount, 8);
    expect(s.tripChanges, isEmpty);
    expect(s.unrecognized, {'Atlantis': 1, '': 1});
    expect(helper.lastCountryMigration, isNotNull);

    // JSON 往返
    final round = CountryMigrationSummary.tryParse(s.toJsonString())!;
    expect(round.markerChanges, s.markerChanges);
    expect(round.unrecognized, s.unrecognized);
  });

  test('e-2. 沒有任何改動時不回報（不寫摘要、不設備份旗標）', () async {
    await createV4Database(markers: {'a': 'Japan', 'b': 'Atlantis'});
    final helper = newHelper();
    await helper.database;
    await helper.closeDatabase();

    expect(reported, isEmpty);
    expect(helper.lastCountryMigration!.hasChanges, isFalse);
    expect(helper.lastCountryMigration!.unrecognized, {'Atlantis': 1});
  });

  test('e-3. 正式環境的回報方式：寫入摘要並設定備份旗標', () async {
    SharedPreferences.setMockInitialValues({'backup_has_unbacked_changes': false});
    await createV4Database();
    final helper = newHelper(reporter: reportCountryMigrationToPreferences);
    await helper.database;
    await helper.closeDatabase();

    final saved = CountryMigrationSummary.tryParse(
        await PreferencesService.instance.getCountryMigrationSummary());
    expect(saved!.markerChangedCount, 8);
    expect(await PreferencesService.instance.getHasUnbackedChanges(), isTrue);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // f. 還原舊版備份
  // ══════════════════════════════════════════════════════════════════════════

  test('f. 還原 v4 備份 → 自動升級到 v5、產生摘要、備份旗標為 true', () async {
    SharedPreferences.setMockInitialValues({'backup_has_unbacked_changes': false});

    // 備份內容：一份 v4 資料庫（先在暫存路徑建立再讀出位元組）
    final backupDbPath = p.join(tempDir.path, 'backup_source.db');
    final savedPath = dbPath;
    dbPath = backupDbPath;
    await createV4Database(markers: {'b1': '台灣', 'b2': '台灣', 'b3': 'Japan'});
    dbPath = savedPath;
    final archive = Archive()
      ..addFile(ArchiveFile('travel_mark.db', File(backupDbPath).lengthSync(),
          File(backupDbPath).readAsBytesSync()));
    final zipBytes = ZipEncoder().encode(archive)!;

    // 目前裝置：v5 資料庫（已整合，無摘要）
    final helper = newHelper(reporter: reportCountryMigrationToPreferences);
    await (await helper.database).insert('markers', markerRow('cur', 'Japan', 0));

    final docs = Directory(p.join(tempDir.path, 'docs'))..createSync();
    final tmp = Directory(p.join(tempDir.path, 'tmp'))..createSync();
    PhotoPathResolver.initForTest(p.join(docs.path, 'photos'));
    final restorer = BackupRestorer(
      database: helper,
      temporaryDirectory: () async => tmp,
      documentsDirectory: () async => docs,
      downloadSource: _BytesSource(zipBytes),
    );
    final prepared = await restorer.prepare('backup');
    expect(prepared.backupSchemaVersion, 4);
    final result = await restorer.apply(prepared);

    final db = await helper.database;
    expect(await db.getVersion(), 5);
    expect({for (final r in await rows(db, 'markers')) r['id']: r['country']},
        {'b1': 'Taiwan', 'b2': 'Taiwan', 'b3': 'Japan'});

    final saved = CountryMigrationSummary.tryParse(
        await PreferencesService.instance.getCountryMigrationSummary())!;
    expect(saved.markerChanges,
        [const CountryChange(from: '台灣', to: 'Taiwan', count: 2)]);
    expect(await PreferencesService.instance.getHasUnbackedChanges(), isTrue);
    expect(result.upgradeChangedData, isTrue);
    expect(result.hasUnbackedChangesAfterRestore, isTrue,
        reason: 'BackupNotifier 依此維持備份旗標為 true');
    await helper.closeDatabase();
  });

  test('f-2. 還原已是 v5 的備份 → 沒有升級改動，還原後不需標記尚未備份', () async {
    final helper = newHelper();
    final db = await helper.database;
    await db.insert('markers', markerRow('x', 'Japan', 0));
    await helper.closeDatabase();
    final bytes = File(dbPath).readAsBytesSync();
    final zip = ZipEncoder().encode(
        Archive()..addFile(ArchiveFile('travel_mark.db', bytes.length, bytes)))!;

    final docs = Directory(p.join(tempDir.path, 'docs'))..createSync();
    final tmp = Directory(p.join(tempDir.path, 'tmp'))..createSync();
    PhotoPathResolver.initForTest(p.join(docs.path, 'photos'));
    final restorer = BackupRestorer(
      database: helper,
      temporaryDirectory: () async => tmp,
      documentsDirectory: () async => docs,
      downloadSource: _BytesSource(zip),
    );
    final result = await restorer.apply(await restorer.prepare('b'));
    expect(result.upgradeChangedData, isFalse);
    expect(result.hasUnbackedChangesAfterRestore, isFalse);
    expect(reported, isEmpty);
    await helper.closeDatabase();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // g. 全新安裝
  // ══════════════════════════════════════════════════════════════════════════

  test('g. 全新安裝（onCreate）不產生 .bak、不產生摘要', () async {
    final helper = newHelper();
    final db = await helper.database;
    expect(await db.getVersion(), 5);
    await helper.closeDatabase();

    expect(tempDir.listSync().where((e) => e.path.endsWith('.bak')), isEmpty);
    expect(reported, isEmpty);
    expect(helper.lastCountryMigration, isNull);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // h. 5 月備份模擬
  // ══════════════════════════════════════════════════════════════════════════

  test('h. 5 月備份結構（v2）與分布：台灣 133、英國 63、法國 57、Japan 10', () async {
    final db = await databaseFactoryFfi.openDatabase(dbPath,
        options: OpenDatabaseOptions(
          version: 2,
          singleInstance: false,
          onCreate: (db, _) async {
            for (final sql in _markersV2Sql) {
              await db.execute(sql);
            }
          },
        ));
    var n = 0;
    for (final (country, count) in [('台灣', 133), ('英國', 63), ('法國', 57), ('Japan', 10)]) {
      for (var i = 0; i < count; i++) {
        await db.insert('markers', {
          'id': 'may-${n++}',
          'title': '標記 $n',
          'country': country,
          'created_at': DateTime(2019, 5, 1).millisecondsSinceEpoch + n,
          'latitude': 24.7,
          'longitude': 120.9,
          'rating': 3,
          'category': 'attraction',
        });
      }
    }
    await db.close();

    final helper = newHelper();
    final upgraded = await helper.database;
    expect(await upgraded.getVersion(), 5);

    final counts = {
      for (final r in await upgraded.rawQuery(
          'SELECT country, COUNT(*) AS c FROM markers GROUP BY country'))
        r['country']: r['c'],
    };
    expect(counts, {'Taiwan': 133, 'United Kingdom': 63, 'France': 57, 'Japan': 10});
    expect(counts.values.fold<int>(0, (a, b) => a + (b! as int)), 263);

    final s = reported.single;
    expect(s.markerChanges, const [
      CountryChange(from: '台灣', to: 'Taiwan', count: 133),
      CountryChange(from: '英國', to: 'United Kingdom', count: 63),
      CountryChange(from: '法國', to: 'France', count: 57),
    ]);
    expect(s.markerChangedCount, 253);
    expect(s.unrecognized, isEmpty);
    // v2 → v4 → v5：兩份遷移前備份都產生
    expect(File('$dbPath$kPreV4BackupSuffix').existsSync(), isTrue);
    expect(File('$dbPath$kPreV5BackupSuffix').existsSync(), isTrue);
    await helper.closeDatabase();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 快照
  // ══════════════════════════════════════════════════════════════════════════

  group('對照快照', () {
    test('快照共 218 筆，且每筆與目前的 runtime 正規化結果一致', () {
      expect(CountryMigrationV5.snapshot, hasLength(218));
      CountryMigrationV5.snapshot.forEach((form, key) {
        expect(CountryNormalizer.normalize(form), key, reason: form);
      });
    });

    test('lookup：寫死的比對規則（全形、空白、大小寫、臺）', () {
      expect(CountryMigrationV5.lookup('　臺灣 '), 'Taiwan');
      expect(CountryMigrationV5.lookup('ＵＳＡ'), 'United States');
      expect(CountryMigrationV5.lookup('Korea,  Republic of'), 'South Korea');
      expect(CountryMigrationV5.lookup('Atlantis'), isNull);
      expect(CountryMigrationV5.lookup(''), isNull);
      expect(CountryMigrationV5.lookup('   '), isNull);
    });
  });
}

class _BytesSource implements BackupDownloadSource {
  _BytesSource(this.bytes);
  final List<int> bytes;

  @override
  Future<void> download(String fileId, String destPath) =>
      File(destPath).writeAsBytes(bytes, flush: true);
}
