import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

import '../../features/marker/data/datasources/marker_table.dart';

// ── 資料庫版本紀錄 ────────────────────────────────────────────────────────────
//
// v1 → 初始建表（markers）
// v2 → markers 新增 category 欄位
// v3 → markers 新增天氣相關欄位（weather_condition / weather_description /
//       temperature / humidity / weather_icon）
// v4 → 新增旅程規劃三張表（trips / trip_stops / trip_expenses）
//       ※ 不修改 markers 表；遷移只做 CREATE TABLE/INDEX IF NOT EXISTS

const int _kDatabaseVersion = 4;
const String _kDatabaseFileName = 'travel_mark.db';

/// 升級到 v4 前，舊版資料庫的保護性備份副檔名
/// 例：travel_mark.db → travel_mark.db.pre_v4.bak
const String kPreV4BackupSuffix = '.pre_v4.bak';

class DatabaseHelper {
  DatabaseHelper._({String? path, DatabaseFactory? factory})
      : _pathOverride = path,
        _factoryOverride = factory;

  /// 正式環境使用的單例：路徑為平台預設的 databases 目錄
  static final DatabaseHelper instance = DatabaseHelper._();

  /// 建立指向 [path] 的獨立實例（不是單例，不影響 [instance]）
  ///
  /// 主要給測試使用，例如搭配 sqflite_common_ffi 與暫存資料夾：
  /// `DatabaseHelper.forPath(p, factory: databaseFactoryFfi)`。
  /// [factory] 省略時使用 sqflite 的全域 [databaseFactory]。
  factory DatabaseHelper.forPath(String path, {DatabaseFactory? factory}) =>
      DatabaseHelper._(path: path, factory: factory);

  final String? _pathOverride;
  final DatabaseFactory? _factoryOverride;

  Database? _db;

  /// 開啟中的 Future；避免多個呼叫端同時第一次取用時重複執行開啟與遷移
  Future<Database>? _opening;

  DatabaseFactory get _factory => _factoryOverride ?? databaseFactory;

  Future<Database> get database async {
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

    // 遷移前保護：舊版（< v4）資料庫先複製一份 .pre_v4.bak
    await _backupBeforeV4Migration(path);

    return _factory.openDatabase(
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
        },
      ),
    );
  }

  /// 若資料庫檔案存在且版本 < 4，在遷移前先複製一份備份。
  ///
  /// - 以唯讀方式開啟讀取版本後立即關閉，不觸發任何遷移
  /// - 主檔與旁邊的 -journal / -wal（若存在）都以相同後綴複製
  /// - 主檔的 .pre_v4.bak 已存在時整組略過，不覆蓋，
  ///   以免第一次升級前的原始資料被之後的檔案取代
  /// - 任何錯誤都往上拋：沒備份成功就不進行遷移
  Future<void> _backupBeforeV4Migration(String path) async {
    if (!await File(path).exists()) return; // 全新安裝，無需備份

    final mainBackup = File('$path$kPreV4BackupSuffix');
    if (await mainBackup.exists()) return; // 已備份過，不覆蓋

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

    if (version >= _kDatabaseVersion) return;

    for (final suffix in const ['', '-journal', '-wal']) {
      final src = File('$path$suffix');
      if (await src.exists()) {
        await src.copy('$path$suffix$kPreV4BackupSuffix');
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
