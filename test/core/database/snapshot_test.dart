// DatabaseHelper.createSnapshot 測試
//
// 驗證重點：
//   - 快照內各表筆數與來源一致，且快照檔本身可通過驗證
//   - 快照後再寫入新資料，不影響已產生的快照
//   - 驗證失敗（筆數不一致 / 檔案損毀）時刪除快照並拋出例外
//   - 舊表不存在時筆數記 0
//   - journalMode 是 PRAGMA journal_mode 的實際結果（含 WAL 模式）

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';

void main() {
  late Directory tempDir;
  late DatabaseHelper helper;
  late Database db;
  late String snapshotPath;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('travel_mark_snapshot_');
    helper = DatabaseHelper.forPath(
      p.join(tempDir.path, 'travel_mark.db'),
      factory: databaseFactoryFfi,
    );
    db = await helper.database;
    snapshotPath = p.join(tempDir.path, 'out', 'snapshot.db');
  });

  tearDown(() async {
    await helper.closeDatabase();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  // ── 測試資料 ────────────────────────────────────────────────────────────────

  Future<void> insertMarker(String id) => db.insert('markers', {
        'id': id,
        'title': '地標 $id',
        'country': 'Taiwan',
        'created_at': DateTime(2024, 1, 1).millisecondsSinceEpoch,
        'latitude': 25.03,
        'longitude': 121.56,
        'rating': 4,
        'photo_paths': '["/data/user/0/com.travelmark.app/app_flutter/photos/1.jpg"]',
      });

  Future<void> insertTrip(String id) => db.insert('trips', {
        'id': id,
        'name': '旅程 $id',
        'start_date': '2026-12-01',
        'end_date': '2026-12-05',
        'created_at': '2026-11-29T10:00:00.000',
        'updated_at': '2026-11-29T10:00:00.000',
      });

  Future<void> insertStop(String id, String tripId) => db.insert('trip_stops', {
        'id': id,
        'trip_id': tripId,
        'day_index': 0,
        'name': '地點 $id',
        'latitude': 35.65,
        'longitude': 139.74,
      });

  Future<void> insertExpense(String id, String tripId) =>
      db.insert('trip_expenses', {
        'id': id,
        'trip_id': tripId,
        'amount': 500,
        'spent_at': '2026-12-01T12:00:00.000',
      });

  /// 5 markers、2 trips、3 stops、2 expenses
  Future<void> seed() async {
    for (var i = 0; i < 5; i++) {
      await insertMarker('m$i');
    }
    await insertTrip('t1');
    await insertTrip('t2');
    await insertStop('s1', 't1');
    await insertStop('s2', 't1');
    await insertStop('s3', 't2');
    await insertExpense('e1', 't1');
    await insertExpense('e2', 't2');
  }

  const seededCounts = SnapshotTableCounts(
    markers: 5,
    trips: 2,
    tripStops: 3,
    tripExpenses: 2,
  );

  Future<int> countIn(Database d, String table) async =>
      (await d.rawQuery('SELECT COUNT(*) AS c FROM $table')).first['c']! as int;

  Future<SnapshotTableCounts> countsIn(Database d) async => SnapshotTableCounts(
        markers: await countIn(d, 'markers'),
        trips: await countIn(d, 'trips'),
        tripStops: await countIn(d, 'trip_stops'),
        tripExpenses: await countIn(d, 'trip_expenses'),
      );

  /// 以獨立的唯讀連線開啟快照檔，讀完即關閉
  Future<SnapshotTableCounts> countsInFile(String path) async {
    final snap = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    try {
      return await countsIn(snap);
    } finally {
      await snap.close();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════

  test('快照內四張表筆數與來源一致，回傳 schema 版本與 journal 模式', () async {
    await seed();

    final snapshot = await helper.createSnapshot(snapshotPath);

    expect(snapshot.path, snapshotPath);
    expect(snapshot.schemaVersion, 5);
    expect(snapshot.counts, seededCounts);
    // 回傳的筆數 = 來源即時筆數 = 快照檔實際筆數
    expect(await countsIn(db), seededCounts);
    expect(await countsInFile(snapshotPath), seededCounts);
    expect(snapshot.counts.toJson(), {
      'markers': 5,
      'trips': 2,
      'tripStops': 3,
      'tripExpenses': 2,
    });
  });

  test('快照後再寫入新資料，不影響已產生的快照', () async {
    await seed();
    await helper.createSnapshot(snapshotPath);
    final bytesBefore = File(snapshotPath).readAsBytesSync();

    // 快照之後在來源繼續寫入
    await insertMarker('m-new');
    await insertTrip('t-new');
    await insertStop('s-new', 't-new');
    await insertExpense('e-new', 't-new');
    await db.delete('markers', where: 'id = ?', whereArgs: ['m0']);

    // 來源已改變
    expect(
      await countsIn(db),
      const SnapshotTableCounts(
          markers: 5, trips: 3, tripStops: 4, tripExpenses: 3),
    );
    // 快照不變（筆數與位元組都相同）
    expect(await countsInFile(snapshotPath), seededCounts);
    expect(File(snapshotPath).readAsBytesSync(), bytesBefore);
  });

  test('驗證失敗（模擬筆數不一致）：刪除快照並拋出 SnapshotVerificationException',
      () async {
    await seed();

    // 在複製完成、驗證之前，從快照中刪掉一筆，讓筆數與即時筆數不符
    helper.debugAfterSnapshotCopy = (path) async {
      final copy = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(singleInstance: false));
      await copy.delete('trip_expenses', where: 'id = ?', whereArgs: ['e1']);
      await copy.close();
    };

    await expectLater(
      helper.createSnapshot(snapshotPath),
      throwsA(isA<SnapshotVerificationException>().having(
          (e) => e.message, 'message', contains('trip_expenses'))),
    );

    // 快照與其輔助檔都已刪除
    for (final suffix in ['', '-journal', '-wal', '-shm']) {
      expect(File('$snapshotPath$suffix').existsSync(), isFalse,
          reason: '$suffix 應已刪除');
    }
    // 來源資料不受影響
    expect(await countsIn(db), seededCounts);
  });

  test('驗證失敗（快照檔損毀）：刪除快照並拋出例外', () async {
    await seed();

    // 把快照檔的資料頁覆寫成垃圾，保留檔頭
    helper.debugAfterSnapshotCopy = (path) async {
      final file = File(path);
      final bytes = file.readAsBytesSync();
      expect(bytes.length, greaterThan(8192), reason: '至少要有兩個資料頁');
      bytes.fillRange(4096, 8192, 0xAB); // 第 2 頁整頁變成垃圾
      file.writeAsBytesSync(bytes, flush: true);
    };

    await expectLater(helper.createSnapshot(snapshotPath), throwsA(anything));
    expect(File(snapshotPath).existsSync(), isFalse);
  });

  test('資料庫檔案不存在：拋出 DatabaseMissingException，且不建立資料庫', () async {
    final missingPath = p.join(tempDir.path, 'missing', 'travel_mark.db');
    final missing =
        DatabaseHelper.forPath(missingPath, factory: databaseFactoryFfi);

    expect(await missing.databaseFileExists(), isFalse);
    expect(await missing.markerCountIfExists(), isNull);
    await expectLater(missing.createSnapshot(snapshotPath),
        throwsA(isA<DatabaseMissingException>()));

    expect(File(missingPath).existsSync(), isFalse);
    expect(File(snapshotPath).existsSync(), isFalse);
    await missing.closeDatabase();
  });

  test('markerCountIfExists 回傳目前 markers 筆數', () async {
    expect(await helper.markerCountIfExists(), 0);
    await seed();
    expect(await helper.markerCountIfExists(), 5);
  });

  test('舊表不存在時筆數記 0', () async {
    await seed();
    // 模擬沒有 trip_expenses 表的資料庫（僅測試中這樣做）
    await db.execute('DROP TABLE trip_expenses');

    final snapshot = await helper.createSnapshot(snapshotPath);

    expect(snapshot.counts.tripExpenses, 0);
    expect(snapshot.counts.markers, 5);
    expect(snapshot.counts.toJson()['tripExpenses'], 0);
  });

  group('journalMode 為 PRAGMA journal_mode 的實際結果', () {
    test('預設模式', () async {
      await seed();
      final snapshot = await helper.createSnapshot(snapshotPath);

      final actual = (await db.rawQuery('PRAGMA journal_mode')).first.values.first;
      expect(snapshot.journalMode, '$actual'.toLowerCase());
      // sqflite_common_ffi（桌面 SQLite）未設定時為 delete
      expect(snapshot.journalMode, 'delete');
    });

    test('切換為 TRUNCATE 後回報 truncate', () async {
      await db.rawQuery('PRAGMA journal_mode = TRUNCATE');
      await seed();
      final snapshot = await helper.createSnapshot(snapshotPath);
      expect(snapshot.journalMode, 'truncate');
    });

    test('WAL 模式：checkpoint 後快照仍完整、筆數一致', () async {
      await db.rawQuery('PRAGMA journal_mode = WAL');
      await seed(); // 這些寫入先進 -wal，checkpoint 後才回到主檔

      final snapshot = await helper.createSnapshot(snapshotPath);

      expect(snapshot.journalMode, 'wal');
      expect(snapshot.counts, seededCounts);
      expect(await countsInFile(snapshotPath), seededCounts);
    });
  });
}
