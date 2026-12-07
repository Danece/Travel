// 資料庫 v3 → v4 遷移測試
//
// 驗證重點：
//   - 升級到 v4 時 markers 資料逐欄完全不變
//   - 三張旅程表與索引正確建立
//   - 遷移前會產生 travel_mark.db.pre_v4.bak，且不會覆蓋既有備份
//   - 重複開啟冪等、全新安裝也有新表
//   - 外鍵：刪除旅程連帶刪除地點與花費；刪除地標不影響旅程地點

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';

// ── 凍結的舊版 schema ──────────────────────────────────────────────────────────
//
// 刻意在測試中寫死，不引用 MarkerTable.createTableSql，
// 這樣日後即使正式程式的建表語法改動，這裡仍代表「真實存在於使用者手機上」的舊結構。

/// v3 全新安裝時建立的 markers（等同 v3 當時的 createTableSql）
const _v3FreshMarkersSql = '''
  CREATE TABLE markers (
    id                   TEXT PRIMARY KEY,
    title                TEXT NOT NULL,
    country              TEXT NOT NULL,
    created_at           INTEGER NOT NULL,
    latitude             REAL NOT NULL,
    longitude            REAL NOT NULL,
    rating               INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5),
    note                 TEXT NOT NULL DEFAULT '',
    photo_paths          TEXT NOT NULL DEFAULT '[]',
    category             TEXT NOT NULL DEFAULT 'attraction',
    weather_condition    TEXT,
    weather_description  TEXT,
    temperature          REAL,
    humidity             INTEGER,
    weather_icon         TEXT
  )
''';

/// v1 安裝、之後經 v2、v3 的 ALTER 升級上來的 markers（欄位順序與上面相同，但約束來自 ALTER）
const _v1UpgradedToV3Sql = [
  '''
  CREATE TABLE markers (
    id          TEXT PRIMARY KEY,
    title       TEXT NOT NULL,
    country     TEXT NOT NULL,
    created_at  INTEGER NOT NULL,
    latitude    REAL NOT NULL,
    longitude   REAL NOT NULL,
    rating      INTEGER NOT NULL CHECK(rating BETWEEN 1 AND 5),
    note        TEXT NOT NULL DEFAULT '',
    photo_paths TEXT NOT NULL DEFAULT '[]'
  )
  ''',
  "ALTER TABLE markers ADD COLUMN category TEXT NOT NULL DEFAULT 'attraction'",
  'ALTER TABLE markers ADD COLUMN weather_condition TEXT',
  'ALTER TABLE markers ADD COLUMN weather_description TEXT',
  'ALTER TABLE markers ADD COLUMN temperature REAL',
  'ALTER TABLE markers ADD COLUMN humidity INTEGER',
  'ALTER TABLE markers ADD COLUMN weather_icon TEXT',
];

const _tripTables = ['trips', 'trip_stops', 'trip_expenses'];

void main() {
  late Directory tempDir;
  late String dbPath;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('travel_mark_mig_v4_');
    dbPath = p.join(tempDir.path, 'travel_mark.db');
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  // ── 測試輔助 ────────────────────────────────────────────────────────────────

  DatabaseHelper newHelper() =>
      DatabaseHelper.forPath(dbPath, factory: databaseFactoryFfi);

  /// 產生 10 筆 markers，涵蓋天氣欄位有值 / 全 NULL、舊式絕對路徑照片、特殊字元
  List<Map<String, Object?>> sampleMarkers() => List.generate(10, (i) {
        final hasWeather = i.isEven;
        return <String, Object?>{
          'id': 'marker-${i.toString().padLeft(2, '0')}',
          'title': i == 3 ? '台北 101 "觀景台" \'夜景\'' : '地標 $i',
          'country': i < 5 ? 'Taiwan' : 'Japan',
          'created_at': DateTime(2024, 1, 1 + i, 8, 30).millisecondsSinceEpoch,
          'latitude': 25.033964 + i * 0.123456789,
          'longitude': 121.564468 - i * 0.987654321,
          'rating': (i % 5) + 1,
          'note': i == 7 ? '第一行\n第二行，含 emoji 🗼' : '',
          // 舊式：存的是舊裝置上的絕對路徑
          'photo_paths': jsonEncode([
            '/data/user/0/com.travelmark.app/app_flutter/photos/17000000000$i.jpg',
            if (i.isOdd)
              '/data/user/0/com.travelmark.app/app_flutter/photos/17000000001$i.png',
          ]),
          'category': i.isEven ? 'attraction' : 'food',
          'weather_condition': hasWeather ? 'Clear' : null,
          'weather_description': hasWeather ? '晴朗' : null,
          'temperature': hasWeather ? 23.5 + i : null,
          'humidity': hasWeather ? 60 + i : null,
          'weather_icon': hasWeather ? '01d' : null,
        };
      });

  /// 以 ffi 直接建立 v3 結構資料庫並寫入資料，模擬使用者手機上的舊版 DB
  Future<void> createV3Database(
    List<String> schemaSql,
    List<Map<String, Object?>> rows,
  ) async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          for (final sql in schemaSql) {
            await db.execute(sql);
          }
        },
      ),
    );
    for (final row in rows) {
      await db.insert('markers', row);
    }
    await db.close();
  }

  Future<List<Map<String, Object?>>> allMarkers(Database db) =>
      db.query('markers', orderBy: 'id');

  Future<Set<String>> tableNames(Database db) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    );
    return rows.map((r) => r['name']! as String).toSet();
  }

  Future<Set<String>> indexNames(Database db) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index'",
    );
    return rows.map((r) => r['name']! as String).toSet();
  }

  /// 取查詢結果第一列第一欄的整數值（COUNT、PRAGMA 等）
  int firstInt(List<Map<String, Object?>> rows) =>
      rows.first.values.first! as int;

  Future<int> count(Database db, String table) async =>
      firstInt(await db.rawQuery('SELECT COUNT(*) FROM $table'));

  Future<void> insertTrip(Database db, String id) => db.insert('trips', {
        'id': id,
        'name': '東京五日遊',
        'country': 'Japan',
        'start_date': '2026-12-01',
        'end_date': '2026-12-05',
        'created_at': '2026-11-28T10:00:00.000',
        'updated_at': '2026-11-28T10:00:00.000',
      });

  Future<void> insertStop(
    Database db,
    String id,
    String tripId, {
    String? markerId,
  }) =>
      db.insert('trip_stops', {
        'id': id,
        'trip_id': tripId,
        'day_index': 0,
        'name': '東京鐵塔',
        'latitude': 35.6586,
        'longitude': 139.7454,
        'marker_id': markerId,
        'source_marker_id': markerId,
      });

  Future<void> insertExpense(
    Database db,
    String id,
    String tripId, {
    String? stopId,
  }) =>
      db.insert('trip_expenses', {
        'id': id,
        'trip_id': tripId,
        'stop_id': stopId,
        'amount': 1200,
        'spent_at': '2026-12-01T12:00:00.000',
      });

  // ══════════════════════════════════════════════════════════════════════════
  // a. v3 → v4 升級：markers 完全不變、新表存在、備份已產生
  // ══════════════════════════════════════════════════════════════════════════

  group('a. v3 → v4 升級', () {
    final shapes = <String, List<String>>{
      'v3 全新安裝的結構': [_v3FreshMarkersSql],
      'v1 經 ALTER 升級到 v3 的結構': _v1UpgradedToV3Sql,
    };

    for (final MapEntry(key: label, value: schema) in shapes.entries) {
      test('$label：10 筆 markers 逐欄相同，三張新表存在，產生 .pre_v4.bak',
          () async {
        final rows = sampleMarkers();
        await createV3Database(schema, rows);

        // 升級前：以獨立連線讀出原始資料作為比對基準
        final before = await databaseFactoryFfi.openDatabase(dbPath,
            options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
        final beforeRows = await allMarkers(before);
        await before.close();
        expect(beforeRows, hasLength(10));

        // 以新版 DatabaseHelper 開啟（觸發 onUpgrade 3 → 4）
        final helper = newHelper();
        final db = await helper.database;

        expect(await db.getVersion(), 5); // 升級路徑一路到目前版本 v5

        // markers 筆數相同，每筆每欄完全相同（含 NULL、浮點數、舊式絕對路徑）
        final afterRows = await allMarkers(db);
        expect(afterRows, hasLength(beforeRows.length));
        for (var i = 0; i < beforeRows.length; i++) {
          expect(afterRows[i], equals(beforeRows[i]),
              reason: '第 $i 筆（${beforeRows[i]['id']}）在升級後不一致');
        }
        // 也與原始寫入值逐欄相同
        expect(afterRows, equals(rows));

        // 三張新表與索引存在
        expect(await tableNames(db), containsAll(_tripTables));
        expect(
          await indexNames(db),
          containsAll(
              ['idx_trip_stops_trip_day_order', 'idx_trip_expenses_trip']),
        );

        await helper.closeDatabase();

        // 遷移前備份已產生，且內容是 v3、markers 也是原本的 10 筆
        final bak = File('$dbPath$kPreV4BackupSuffix');
        expect(bak.existsSync(), isTrue);
        final bakDb = await databaseFactoryFfi.openDatabase(bak.path,
            options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
        expect(await bakDb.getVersion(), 3);
        expect(await allMarkers(bakDb), equals(beforeRows));
        expect(await tableNames(bakDb), isNot(contains('trips')));
        await bakDb.close();
      });
    }

    test('.pre_v4.bak 已存在時不覆蓋', () async {
      await createV3Database([_v3FreshMarkersSql], sampleMarkers());
      final bak = File('$dbPath$kPreV4BackupSuffix');
      bak.writeAsStringSync('existing backup');

      final helper = newHelper();
      await helper.database;
      await helper.closeDatabase();

      expect(bak.readAsStringSync(), 'existing backup');
    });
  });

  // ══════════════════════════════════════════════════════════════════════════
  // b. 冪等：重複開啟不報錯、資料不變、備份不重複產生
  // ══════════════════════════════════════════════════════════════════════════

  test('b. 重複開啟不報錯（冪等）', () async {
    final rows = sampleMarkers();
    await createV3Database([_v3FreshMarkersSql], rows);

    for (var round = 0; round < 3; round++) {
      final helper = newHelper();
      final db = await helper.database;
      expect(await db.getVersion(), 5); // 升級路徑一路到目前版本 v5
      expect(await allMarkers(db), equals(rows));
      expect(await tableNames(db), containsAll(_tripTables));
      await helper.closeDatabase();
    }

    // 同一實例 close 後再次開啟也正常
    final helper = newHelper();
    await helper.database;
    await helper.closeDatabase();
    final db = await helper.database;
    expect(await count(db, 'markers'), 10);
    await helper.closeDatabase();

    // 只有升級前那一次會產生備份；資料夾內沒有其他意外的 .bak
    final baks = tempDir
        .listSync()
        .map((e) => p.basename(e.path))
        .where((n) => n.endsWith('.bak'))
        .toList();
    // 升級前那一次會產生 v4 與 v5 的遷移前備份（各一份），沒有其他意外的 .bak
    expect(baks..sort(), ['travel_mark.db$kPreV4BackupSuffix', 'travel_mark.db$kPreV5BackupSuffix']);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // c. 全新安裝：onCreate 直接建立 v4
  // ══════════════════════════════════════════════════════════════════════════

  test('c. 全新安裝（onCreate）三張新表存在，且不產生備份', () async {
    final helper = newHelper();
    final db = await helper.database;

    expect(await db.getVersion(), 5); // 升級路徑一路到目前版本 v5
    expect(await tableNames(db), containsAll(['markers', ..._tripTables]));
    expect(
      await indexNames(db),
      containsAll(['idx_trip_stops_trip_day_order', 'idx_trip_expenses_trip']),
    );
    await helper.closeDatabase();

    expect(File('$dbPath$kPreV4BackupSuffix').existsSync(), isFalse);
    expect(File('$dbPath$kPreV5BackupSuffix').existsSync(), isFalse);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // d. 刪除旅程：地點與花費連帶消失，markers 不受影響
  // ══════════════════════════════════════════════════════════════════════════

  test('d. 刪除旅程後，其地點與花費消失，markers 筆數不變', () async {
    await createV3Database([_v3FreshMarkersSql], sampleMarkers());
    final helper = newHelper();
    final db = await helper.database;

    await insertTrip(db, 'trip-1');
    await insertTrip(db, 'trip-2');
    await insertStop(db, 'stop-1', 'trip-1', markerId: 'marker-00');
    await insertStop(db, 'stop-2', 'trip-1');
    await insertStop(db, 'stop-3', 'trip-2');
    await insertExpense(db, 'exp-1', 'trip-1', stopId: 'stop-1');
    await insertExpense(db, 'exp-2', 'trip-1');
    await insertExpense(db, 'exp-3', 'trip-2', stopId: 'stop-3');

    await db.delete('trips', where: 'id = ?', whereArgs: ['trip-1']);

    // trip-1 的地點與花費全部消失，trip-2 的保留
    final stops = await db.query('trip_stops', orderBy: 'id');
    expect(stops.map((r) => r['id']), ['stop-3']);
    final expenses = await db.query('trip_expenses', orderBy: 'id');
    expect(expenses.map((r) => r['id']), ['exp-3']);

    // markers 完全不受影響
    expect(await count(db, 'markers'), 10);

    await helper.closeDatabase();
  });

  test('d-2. 刪除地點時，花費保留且 stop_id 變為 NULL', () async {
    final helper = newHelper();
    final db = await helper.database;

    await insertTrip(db, 'trip-1');
    await insertStop(db, 'stop-1', 'trip-1');
    await insertExpense(db, 'exp-1', 'trip-1', stopId: 'stop-1');

    await db.delete('trip_stops', where: 'id = ?', whereArgs: ['stop-1']);

    final expenses = await db.query('trip_expenses');
    expect(expenses, hasLength(1));
    expect(expenses.single['stop_id'], isNull);

    await helper.closeDatabase();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // e. 刪除地標：trip_stops 不受影響（marker_id 無外鍵）
  // ══════════════════════════════════════════════════════════════════════════

  test('e. 刪除 markers 中的一筆後，trip_stops 仍存在', () async {
    await createV3Database([_v3FreshMarkersSql], sampleMarkers());
    final helper = newHelper();
    final db = await helper.database;

    // 確認外鍵確實開啟，否則 d 的 CASCADE 是假通過
    final fk = firstInt(await db.rawQuery('PRAGMA foreign_keys'));
    expect(fk, 1);

    await insertTrip(db, 'trip-1');
    await insertStop(db, 'stop-1', 'trip-1', markerId: 'marker-00');

    await db.delete('markers', where: 'id = ?', whereArgs: ['marker-00']);

    expect(await count(db, 'markers'), 9);
    final stops = await db.query('trip_stops');
    expect(stops, hasLength(1));
    // 不會被自動清空，交由程式處理
    expect(stops.single['marker_id'], 'marker-00');

    await helper.closeDatabase();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 錯誤往上拋：遷移失敗不可被吞掉
  // ══════════════════════════════════════════════════════════════════════════

  test('遷移失敗時錯誤往上拋，且版本維持 v3', () async {
    // 預先放一張缺少欄位的 trip_stops：CREATE TABLE IF NOT EXISTS 會略過它，
    // 接著建立 (trip_id, day_index, sort_order) 索引時因欄位不存在而失敗
    await createV3Database(
      [_v3FreshMarkersSql, 'CREATE TABLE trip_stops (id TEXT PRIMARY KEY)'],
      sampleMarkers(),
    );

    final helper = newHelper();
    await expectLater(helper.database, throwsA(anything));
    await helper.closeDatabase();

    // onUpgrade 在交易中執行：失敗後 rollback，版本與資料都維持原狀
    final db = await databaseFactoryFfi.openDatabase(dbPath,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    expect(await db.getVersion(), 3);
    expect(await count(db, 'markers'), 10);
    // 同一交易中先建好的 trips 也一起 rollback
    expect(await tableNames(db), isNot(contains('trips')));
    await db.close();
  });
}
