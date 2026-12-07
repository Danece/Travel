import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../../features/marker/data/datasources/marker_table.dart';
import '../services/preferences_service.dart';
import 'country_migration_v5.dart';
import 'database_snapshot.dart';

export 'country_migration_v5.dart' show CountryChange, CountryMigrationSummary;
export 'database_snapshot.dart';

// ── 資料庫版本紀錄 ────────────────────────────────────────────────────────────
//
// v1 → 初始建表（markers）
// v2 → markers 新增 category 欄位
// v3 → markers 新增天氣相關欄位（weather_condition / weather_description /
//       temperature / humidity / weather_icon）
// v4 → 新增旅程規劃三張表（trips / trip_stops / trip_expenses）
//       ※ 不修改 markers 表；遷移只做 CREATE TABLE/INDEX IF NOT EXISTS
// v5 → markers.country 與 trips.country 整合為英文鍵（見 country_migration_v5.dart）
//       ※ 只 UPDATE 這兩個欄位；不改結構、不刪資料

const int _kDatabaseVersion = 5;
const String _kDatabaseFileName = 'travel_mark.db';

/// 升級到 v4 前，舊版資料庫的保護性備份副檔名
/// 例：travel_mark.db → travel_mark.db.pre_v4.bak
const String kPreV4BackupSuffix = '.pre_v4.bak';

/// 升級到 v5 前，舊版資料庫的保護性備份副檔名
/// 例：travel_mark.db → travel_mark.db.pre_v5.bak
const String kPreV5BackupSuffix = '.pre_v5.bak';

/// 遷移前保護備份：版本小於 [beforeVersion] 時建立 [suffix] 的備份
const List<({int beforeVersion, String suffix})> _kPreMigrationBackups = [
  (beforeVersion: 4, suffix: kPreV4BackupSuffix),
  (beforeVersion: 5, suffix: kPreV5BackupSuffix),
];

/// v5 國家名稱遷移完成且有資料被改動時的回報（交易已提交後才呼叫）
typedef CountryMigrationReporter = Future<void> Function(
    CountryMigrationSummary summary);

/// 正式環境的回報方式：寫入一次性摘要（首頁顯示）並標記「有尚未備份的資料」
Future<void> reportCountryMigrationToPreferences(
    CountryMigrationSummary summary) async {
  await PreferencesService.instance
      .setCountryMigrationSummary(summary.toJsonString());
  await PreferencesService.instance.setHasUnbackedChanges(true);
}

class DatabaseHelper {
  DatabaseHelper._({
    String? path,
    DatabaseFactory? factory,
    CountryMigrationReporter? onCountryMigration,
  })  : _pathOverride = path,
        _factoryOverride = factory,
        _onCountryMigration = onCountryMigration;

  /// 正式環境使用的單例：路徑為平台預設的 databases 目錄；
  /// v5 遷移摘要寫入 SharedPreferences
  static final DatabaseHelper instance = DatabaseHelper._(
      onCountryMigration: reportCountryMigrationToPreferences);

  /// 建立指向 [path] 的獨立實例（不是單例，不影響 [instance]）
  ///
  /// 主要給測試使用，例如搭配 sqflite_common_ffi 與暫存資料夾：
  /// `DatabaseHelper.forPath(p, factory: databaseFactoryFfi)`。
  /// [factory] 省略時使用 sqflite 的全域 [databaseFactory]。
  /// [onCountryMigration] 省略時不回報 v5 遷移摘要（測試不需 SharedPreferences）。
  factory DatabaseHelper.forPath(
    String path, {
    DatabaseFactory? factory,
    CountryMigrationReporter? onCountryMigration,
  }) =>
      DatabaseHelper._(
          path: path, factory: factory, onCountryMigration: onCountryMigration);

  final String? _pathOverride;
  final DatabaseFactory? _factoryOverride;
  final CountryMigrationReporter? _onCountryMigration;

  /// 最近一次開啟資料庫時執行的 v5 國家遷移摘要（沒有執行遷移時為 null）。
  /// 還原流程用它判斷「還原的舊備份是否在升級時被改動」。
  CountryMigrationSummary? get lastCountryMigration => _lastCountryMigration;
  CountryMigrationSummary? _lastCountryMigration;

  Database? _db;

  /// 開啟中的 Future；避免多個呼叫端同時第一次取用時重複執行開啟與遷移
  Future<Database>? _opening;

  DatabaseFactory get _factory => _factoryOverride ?? databaseFactory;

  /// 目前 App 的資料庫 schema 版本（還原時用來拒絕較新版本的備份）
  static const int currentSchemaVersion = _kDatabaseVersion;

  /// 此實例使用的 sqflite factory（還原流程以唯讀方式開啟暫存資料庫時使用同一個）
  DatabaseFactory get factory => _factory;

  // ── 維護鎖（還原替換資料庫期間使用）──────────────────────────────────────
  //
  // 還原時會關閉資料庫、替換檔案、再重新開啟。若這段期間 UI 或其他 provider
  // 呼叫 [database]，可能在檔案替換到一半時開啟舊檔，造成半還原狀態。
  // 因此 [runExclusive] 執行期間，只有在其 Zone 內的呼叫可以取得資料庫，
  // 其他呼叫端會等待維護結束後才繼續。

  static final Object _maintenanceZoneKey = Object();
  Completer<void>? _maintenance;

  bool get _inOwnMaintenanceZone =>
      identical(Zone.current[_maintenanceZoneKey], this);

  /// 獨佔執行 [action]；期間其他地方對 [database] 的呼叫會等待
  Future<T> runExclusive<T>(Future<T> Function() action) async {
    if (_inOwnMaintenanceZone) return action(); // 已在維護中（巢狀呼叫）
    while (_maintenance != null) {
      await _maintenance!.future; // 另一個維護作業進行中，排隊
    }
    final lock = Completer<void>();
    _maintenance = lock;
    try {
      return await runZoned(action, zoneValues: {_maintenanceZoneKey: this});
    } finally {
      _maintenance = null;
      lock.complete();
    }
  }

  Future<Database> get database async {
    // 維護期間，維護流程以外的呼叫端先等待
    while (_maintenance != null && !_inOwnMaintenanceZone) {
      await _maintenance!.future;
    }

    final db = _db;
    if (db != null) return db;

    _opening ??= _open().then((opened) {
      _db = opened;
      return opened;
    });

    try {
      return await _opening!;
    } catch (_) {
      // 開啟或遷移失敗：清掉快取讓下次可以重試，錯誤原樣往上拋
      _opening = null;
      rethrow;
    }
  }

  Future<Database> _open() async {
    final path = await getDatabasePath();

    // 遷移前保護：舊版資料庫先複製 .pre_v4.bak / .pre_v5.bak
    await _backupBeforeMigration(path);

    // v5 國家遷移的摘要；在 onUpgrade（交易內）產生，交易提交後才回報
    CountryMigrationSummary? countrySummary;
    _lastCountryMigration = null;

    final opened = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: _kDatabaseVersion,
        // 每條連線都要開啟外鍵，ON DELETE CASCADE / SET NULL 才會生效
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, _) async {
          await db.execute(MarkerTable.createTableSql);
          await _createTripTables(db);
        },
        // 注意：這裡的例外不可吞掉，必須讓 openDatabase 失敗並往上拋，
        // sqflite 會把整個 onUpgrade 包在交易中，失敗時自動 rollback。
        onUpgrade: (db, oldVersion, newVersion) async {
          if (oldVersion < 2) {
            await db.execute(
              'ALTER TABLE ${MarkerTable.tableName} ADD COLUMN '
              '${MarkerTable.colCategory} TEXT NOT NULL DEFAULT \'attraction\'',
            );
          }
          if (oldVersion < 3) {
            // 天氣欄位全部允許 NULL，不指定 DEFAULT，舊資料自動以 NULL 填充
            await db.execute(
              'ALTER TABLE ${MarkerTable.tableName} ADD COLUMN '
              '${MarkerTable.colWeatherCondition} TEXT',
            );
            await db.execute(
              'ALTER TABLE ${MarkerTable.tableName} ADD COLUMN '
              '${MarkerTable.colWeatherDescription} TEXT',
            );
            await db.execute(
              'ALTER TABLE ${MarkerTable.tableName} ADD COLUMN '
              '${MarkerTable.colTemperature} REAL',
            );
            await db.execute(
              'ALTER TABLE ${MarkerTable.tableName} ADD COLUMN '
              '${MarkerTable.colHumidity} INTEGER',
            );
            await db.execute(
              'ALTER TABLE ${MarkerTable.tableName} ADD COLUMN '
              '${MarkerTable.colWeatherIcon} TEXT',
            );
          }
          if (oldVersion < 4) {
            // 只新增旅程相關的表與索引，不碰 markers
            await _createTripTables(db);
          }
          if (oldVersion < 5) {
            // 只 UPDATE markers.country 與 trips.country；失敗會讓整個升級回滾
            countrySummary = await CountryMigrationV5.migrate(db);
          }
        },
      ),
    );

    // 交易已提交：有資料被改動時才回報（寫入摘要、標記尚未備份）
    final summary = countrySummary;
    _lastCountryMigration = summary;
    final reporter = _onCountryMigration;
    if (summary != null && summary.hasChanges && reporter != null) {
      try {
        await reporter(summary);
      } catch (e) {
        // 遷移本身已成功；摘要寫入失敗不應讓資料庫無法開啟
        debugPrint('寫入國家遷移摘要失敗：$e');
      }
    }
    return opened;
  }

  /// 若資料庫檔案存在且版本較舊，在遷移前先複製保護備份。
  ///
  /// - 以唯讀方式開啟讀取版本後立即關閉，不觸發任何遷移
  /// - 版本 < 4 → .pre_v4.bak；版本 < 5 → .pre_v5.bak（兩者可同時產生）
  /// - 主檔與旁邊的 -journal / -wal（若存在）都以相同後綴複製
  /// - 某個後綴的主檔備份已存在時該組略過，不覆蓋，
  ///   以免第一次升級前的原始資料被之後的檔案取代
  /// - 任何錯誤都往上拋：沒備份成功就不進行遷移
  Future<void> _backupBeforeMigration(String path) async {
    if (!await File(path).exists()) return; // 全新安裝，無需備份

    final pending = [
      for (final b in _kPreMigrationBackups)
        if (!await File('$path${b.suffix}').exists()) b,
    ];
    if (pending.isEmpty) return; // 都已備份過，不覆蓋

    final readOnlyDb = await _factory.openDatabase(
      path,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    final int version;
    try {
      version = await readOnlyDb.getVersion();
    } finally {
      await readOnlyDb.close();
    }

    for (final b in pending) {
      if (version >= b.beforeVersion) continue;
      for (final side in const ['', '-journal', '-wal']) {
        final src = File('$path$side');
        if (await src.exists()) {
          await src.copy('$path$side${b.suffix}');
        }
      }
    }
  }

  /// 取得 DB 檔案的完整路徑（備份用）
  Future<String> getDatabasePath() async {
    final override = _pathOverride;
    if (override != null) return override;
    final dbPath = await getDatabasesPath();
    return join(dbPath, _kDatabaseFileName);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 一致性快照（建立備份用）
  // ══════════════════════════════════════════════════════════════════════════

  /// 僅供測試使用：快照檔複製完成、驗證之前呼叫，可用來竄改快照以模擬驗證失敗
  @visibleForTesting
  Future<void> Function(String snapshotPath)? debugAfterSnapshotCopy;

  /// 把目前資料庫複製成一份一致的快照到 [destPath]，並驗證後回傳結果。
  ///
  /// 流程：
  ///   a. PRAGMA wal_checkpoint(TRUNCATE)：WAL 模式下把資料寫回主檔；
  ///      rollback journal 模式下無作用、無害
  ///   b. 在同一個 transaction 內讀取各表即時筆數並複製主檔；
  ///      transaction 持有讀取鎖，複製期間不會有其他寫入提交進主檔，
  ///      本 App 其他對同一連線的操作也會排隊等待
  ///   c. 以唯讀方式開啟快照：integrity_check 必須為 ok、各表筆數必須與 b 一致
  ///   d. 讀取 PRAGMA journal_mode 回傳，讓 manifest 記錄實機實際模式
  ///
  /// 任何一步失敗都會刪除 [destPath]（含其旁邊的 -journal/-wal/-shm）並把錯誤往上拋。
  ///
  /// 資料庫檔案不存在時拋出 [DatabaseMissingException]，
  /// 且不會開啟資料庫（避免 openDatabase 自動建立一個空資料庫）。
  Future<DatabaseSnapshot> createSnapshot(String destPath) async {
    if (!await databaseFileExists()) throw const DatabaseMissingException();

    final db = await database;
    final srcPath = await getDatabasePath();

    try {
      // a. checkpoint
      await db.rawQuery('PRAGMA wal_checkpoint(TRUNCATE)');

      // b. 同一個 transaction 內：計數 + 複製主檔
      late final Map<String, int> liveCounts;
      await db.transaction((txn) async {
        liveCounts = await _countSnapshotTables(txn);
        await _copyFileStreaming(srcPath, destPath);
      });

      await debugAfterSnapshotCopy?.call(destPath);

      // c. 驗證快照
      await _verifySnapshot(destPath, liveCounts);

      // d. journal_mode 與 schema 版本
      final journalRows = await db.rawQuery('PRAGMA journal_mode');
      final journalMode =
          '${journalRows.first.values.first}'.toLowerCase();
      final schemaVersion = await db.getVersion();

      return DatabaseSnapshot(
        path: destPath,
        schemaVersion: schemaVersion,
        journalMode: journalMode,
        counts: SnapshotTableCounts.fromTableMap(liveCounts),
      );
    } catch (_) {
      await _deleteDatabaseFiles(destPath);
      rethrow;
    }
  }

  /// 讀取快照相關各表的筆數；表不存在時記 0
  static Future<Map<String, int>> _countSnapshotTables(
      DatabaseExecutor db) async {
    final existing = (await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table'",
    ))
        .map((r) => r['name'] as String)
        .toSet();

    final counts = <String, int>{};
    for (final table in SnapshotTableCounts.tableNames) {
      if (!existing.contains(table)) {
        counts[table] = 0;
        continue;
      }
      final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM $table');
      counts[table] = rows.first['c']! as int;
    }
    return counts;
  }

  /// 唯讀開啟快照檢查完整性與筆數；不符時拋出 [SnapshotVerificationException]
  Future<void> _verifySnapshot(
      String snapshotPath, Map<String, int> expectedCounts) async {
    final snap = await _factory.openDatabase(
      snapshotPath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      final integrity = await snap.rawQuery('PRAGMA integrity_check');
      final results = integrity.map((r) => '${r.values.first}').toList();
      if (results.length != 1 || results.single != 'ok') {
        throw SnapshotVerificationException(
          'integrity_check 失敗：${results.join('; ')}',
        );
      }

      final actualCounts = await _countSnapshotTables(snap);
      for (final table in SnapshotTableCounts.tableNames) {
        if (actualCounts[table] != expectedCounts[table]) {
          throw SnapshotVerificationException(
            '$table 筆數不一致：即時 ${expectedCounts[table]}，'
            '快照 ${actualCounts[table]}',
          );
        }
      }
    } finally {
      await snap.close();
    }
  }

  /// 以串流方式複製檔案（不把整個 DB 載入記憶體）
  static Future<void> _copyFileStreaming(String src, String dest) async {
    await File(dest).parent.create(recursive: true);
    final sink = File(dest).openWrite();
    try {
      await sink.addStream(File(src).openRead());
      await sink.flush();
    } finally {
      await sink.close();
    }
  }

  /// 資料庫主檔是否存在（不會開啟或建立資料庫）
  Future<bool> databaseFileExists() async =>
      File(await getDatabasePath()).exists();

  /// 目前 markers 筆數；資料庫檔案不存在時回傳 null，且不會建立資料庫
  Future<int?> markerCountIfExists() async {
    if (!await databaseFileExists()) return null;
    final db = await database;
    final rows = await db
        .rawQuery('SELECT COUNT(*) AS c FROM ${MarkerTable.tableName}');
    return rows.first['c']! as int;
  }

  /// 目前各表筆數（markers / trips / trip_stops / trip_expenses，表不存在為 0）；
  /// 資料庫檔案不存在時回傳 null，且不會建立資料庫
  Future<SnapshotTableCounts?> tableCountsIfExists() async {
    if (!await databaseFileExists()) return null;
    return SnapshotTableCounts.fromTableMap(
        await _countSnapshotTables(await database));
  }

  /// 刪除快照檔（含旁邊的 -journal / -wal / -shm）；檔案不存在時不做事
  static Future<void> deleteSnapshot(String path) => _deleteDatabaseFiles(path);

  /// 刪除資料庫檔與旁邊可能產生的 -journal / -wal / -shm
  static Future<void> _deleteDatabaseFiles(String path) async {
    for (final suffix in const ['', '-journal', '-wal', '-shm']) {
      final f = File('$path$suffix');
      if (await f.exists()) await f.delete();
    }
  }

  /// 關閉並清除快取，讓下次 [database] 重新開啟（還原備份後呼叫）
  Future<void> closeDatabase() async {
    final opening = _opening;
    _opening = null;
    var db = _db;
    if (db == null && opening != null) {
      // 仍在開啟中：等它完成後再關閉。開啟失敗的錯誤已由 [database]
      // 拋給原本的呼叫端，這裡只是要關閉，不需重複拋出。
      try {
        db = await opening;
      } catch (_) {}
    }
    _db = null;
    await db?.close();
  }

  /// 僅供測試使用：直接注入已開啟的 [Database]（例如 sqflite_common_ffi 的 in-memory DB）
  @visibleForTesting
  static void injectForTesting(Database db) {
    instance._opening = null;
    instance._db = db;
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// v4：旅程規劃相關資料表
// ══════════════════════════════════════════════════════════════════════════════
//
// 全部使用 IF NOT EXISTS，onCreate 與 onUpgrade 共用，重複執行也安全。
// trip_stops.marker_id / source_marker_id 刻意不加外鍵：
//   刪除地標時不能連帶刪除旅程地點，改由程式自行清空 marker_id。

Future<void> _createTripTables(DatabaseExecutor db) async {
  // 旅程主表
  await db.execute('''
    CREATE TABLE IF NOT EXISTS trips (
      id          TEXT PRIMARY KEY,
      name        TEXT NOT NULL,
      country     TEXT,
      start_date  TEXT NOT NULL,
      end_date    TEXT NOT NULL,
      budget      REAL,
      currency    TEXT NOT NULL DEFAULT 'TWD',
      status      TEXT NOT NULL DEFAULT 'planning',
      note        TEXT,
      created_at  TEXT NOT NULL,
      updated_at  TEXT NOT NULL
    )
  ''');

  // 旅程中的每日地點；刪除旅程時連帶刪除
  await db.execute('''
    CREATE TABLE IF NOT EXISTS trip_stops (
      id                TEXT PRIMARY KEY,
      trip_id           TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      day_index         INTEGER NOT NULL,
      planned_time      TEXT,
      name              TEXT NOT NULL,
      latitude          REAL NOT NULL,
      longitude         REAL NOT NULL,
      category          TEXT,
      budget            REAL,
      status            TEXT NOT NULL DEFAULT 'pending',
      arrived_at        TEXT,
      arrival_source    TEXT,
      marker_id         TEXT,
      source_marker_id  TEXT,
      sort_order        INTEGER NOT NULL DEFAULT 0,
      note              TEXT
    )
  ''');

  // 旅程花費；刪除旅程時連帶刪除，刪除地點時 stop_id 設為 NULL
  await db.execute('''
    CREATE TABLE IF NOT EXISTS trip_expenses (
      id        TEXT PRIMARY KEY,
      trip_id   TEXT NOT NULL REFERENCES trips(id) ON DELETE CASCADE,
      stop_id   TEXT REFERENCES trip_stops(id) ON DELETE SET NULL,
      amount    REAL NOT NULL,
      category  TEXT,
      note      TEXT,
      spent_at  TEXT NOT NULL
    )
  ''');

  // 依旅程 → 天數 → 排序 讀取地點
  await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_trip_stops_trip_day_order
      ON trip_stops (trip_id, day_index, sort_order)
  ''');

  // 依旅程讀取花費
  await db.execute('''
    CREATE INDEX IF NOT EXISTS idx_trip_expenses_trip
      ON trip_expenses (trip_id)
  ''');
}
