// 安全還原流程測試（BackupRestorer；sqflite_common_ffi + 暫存資料夾，不連網）
//
// 對應需求的測試項目：
//   a. 沒有 manifest 的 v3 備份可還原並自動遷移，markers 逐筆一致
//   b. 本次手機備份格式（schemaVersion 4、含 manifest）可還原
//   c. user_version 較新的備份被拒絕，現有資料與檔案完全不變
//   d. 暫存資料庫 integrity_check 失敗 → 現有資料不變
//   e. markers 表不存在 → 被拒絕
//   f. 第 6 步之後模擬失敗 → 資料回復到還原前（逐筆比對）
//   g. 殘留的 -journal 等檔案 → 還原後被清除且資料正確
//   h. ZIP 路徑穿越 / 絕對路徑 → 被拒絕，沒有檔案寫到暫存資料夾外
//   i. 照片：同名不覆蓋、備份沒有的現有照片仍在
//   j. 全新安裝（無現有資料庫）可還原，且不報保險副本錯誤
//   k. 確認對話框取消 → 資料不動、暫存已清理
//   l. 還原後 DB 版本為 4，三張旅程表存在

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/utils/photo_path_resolver.dart';
import 'package:travel_mark/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:travel_mark/features/backup/data/restore/backup_restorer.dart';
import 'package:travel_mark/features/backup/domain/entities/backup_file_entity.dart';
import 'package:travel_mark/features/backup/domain/entities/restore_entities.dart';

// ── 凍結的 v3 markers 結構（v3 當時的建表語法）─────────────────────────────────

const _v3MarkersSql = '''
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

const _tripTables = ['trips', 'trip_stops', 'trip_expenses'];

// ── 假的下載來源：fileId → ZIP 位元組 ─────────────────────────────────────────

class FakeDownloadSource implements BackupDownloadSource {
  final files = <String, List<int>>{};

  @override
  Future<void> download(String fileId, String destPath) async {
    final bytes = files[fileId];
    if (bytes == null) throw StateError('no such backup: $fileId');
    await File(destPath).writeAsBytes(bytes, flush: true);
  }
}

/// 建立備份時用的假上傳目標：只把 ZIP 位元組留下來
class CapturingUploadTarget implements BackupUploadTarget {
  List<int>? bytes;

  @override
  Future<String> prepareFolder() async => 'folder';

  @override
  Future<BackupFileEntity> upload(
    String folderId,
    String zipPath,
    String fileName, {
    void Function(int sent, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    bytes = File(zipPath).readAsBytesSync();
    return BackupFileEntity(
        id: 'id', name: fileName, sizeBytes: bytes!.length, createdTime: DateTime(2026));
  }

  @override
  Future<void> pruneOldBackups(String folderId) async {}
}

void main() {
  late Directory root;
  late Directory tmpDir;
  late Directory docsDir;
  late String dbPath;
  late DatabaseHelper helper;
  late FakeDownloadSource source;
  late BackupRestorer restorer;

  setUpAll(sqfliteFfiInit);

  setUp(() {
    root = Directory.systemTemp.createTempSync('travel_mark_restore_');
    tmpDir = Directory(p.join(root.path, 'tmp'))..createSync();
    docsDir = Directory(p.join(root.path, 'docs'))..createSync();
    dbPath = p.join(root.path, 'databases', 'travel_mark.db');
    helper = DatabaseHelper.forPath(dbPath, factory: databaseFactoryFfi);
    source = FakeDownloadSource();
    PhotoPathResolver.initForTest(p.join(docsDir.path, 'photos'));

    var tick = DateTime(2026, 11, 29, 12);
    restorer = BackupRestorer(
      database: helper,
      temporaryDirectory: () async => tmpDir,
      documentsDirectory: () async => docsDir,
      downloadSource: source,
      // 每次取時間 +1ms，保險副本檔名不會撞名
      clock: () => tick = tick.add(const Duration(milliseconds: 1)),
    );
  });

  tearDown(() async {
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 測試輔助
  // ══════════════════════════════════════════════════════════════════════════

  Map<String, Object?> markerRow(String id, {List<String> photos = const []}) =>
      {
        'id': id,
        'title': '地標 $id',
        'country': 'Japan',
        'created_at': DateTime(2024, 3, 1).millisecondsSinceEpoch,
        'latitude': 35.6586,
        'longitude': 139.7454,
        'rating': 4,
        'note': '備註 $id',
        'photo_paths': jsonEncode(photos),
        'category': 'food',
        'weather_condition': 'Clear',
        'weather_description': '晴朗',
        'temperature': 21.5,
        'humidity': 55,
        'weather_icon': '01d',
      };

  Map<String, Object?> tripRow(String id) => {
        'id': id,
        'name': '旅程 $id',
        'country': 'Japan',
        'start_date': '2026-12-01',
        'end_date': '2026-12-05',
        'budget': 30000.0,
        'currency': 'JPY',
        'status': 'planning',
        'note': null,
        'created_at': '2026-11-29T00:00:00.000',
        'updated_at': '2026-11-29T00:00:00.000',
      };

  /// 目前裝置上的資料（經由受測的 helper 寫入）
  Future<void> seedCurrent({int markers = 0, int trips = 0}) async {
    final db = await helper.database;
    for (var i = 0; i < markers; i++) {
      await db.insert('markers', markerRow('current-$i'));
    }
    for (var i = 0; i < trips; i++) {
      await db.insert('trips', tripRow('current-trip-$i'));
    }
  }

  Future<List<Map<String, Object?>>> rows(Database db, String table) =>
      db.query(table, orderBy: 'id');

  /// 以 ffi 直接建立指定版本 / 結構的備份資料庫檔，回傳位元組
  Future<List<int>> buildDbBytes({
    required int version,
    required List<String> schema,
    List<Map<String, Object?>> markers = const [],
  }) async {
    final path = p.join(root.path, 'build_${DateTime.now().microsecondsSinceEpoch}.db');
    final db = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: version,
          singleInstance: false,
          onCreate: (db, _) async {
            for (final sql in schema) {
              await db.execute(sql);
            }
          },
        ));
    for (final m in markers) {
      await db.insert('markers', m);
    }
    await db.close();
    final bytes = File(path).readAsBytesSync();
    File(path).deleteSync();
    return bytes;
  }

  /// 以正式的 DatabaseHelper 建立 v4 備份資料庫檔，回傳位元組
  Future<List<int>> buildV4DbBytes({
    List<Map<String, Object?>> markers = const [],
    List<Map<String, Object?>> trips = const [],
  }) async {
    final path = p.join(root.path, 'v4_${DateTime.now().microsecondsSinceEpoch}.db');
    final h = DatabaseHelper.forPath(path, factory: databaseFactoryFfi);
    final db = await h.database;
    for (final m in markers) {
      await db.insert('markers', m);
    }
    for (final t in trips) {
      await db.insert('trips', t);
    }
    await h.closeDatabase();
    final bytes = File(path).readAsBytesSync();
    File(path).deleteSync();
    return bytes;
  }

  List<int> zipOf(Map<String, List<int>> entries) {
    final archive = Archive();
    entries.forEach((name, bytes) {
      archive.addFile(ArchiveFile(name, bytes.length, bytes));
    });
    return ZipEncoder().encode(archive)!;
  }

  List<int> text(String s) => utf8.encode(s);

  void writePhoto(String relative, String content) {
    final f = File(p.joinAll([docsDir.path, 'photos', ...relative.split('/')]));
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(content);
  }

  String readPhoto(String relative) => File(
          p.joinAll([docsDir.path, 'photos', ...relative.split('/')]))
      .readAsStringSync();

  bool photoExists(String relative) => File(
          p.joinAll([docsDir.path, 'photos', ...relative.split('/')]))
      .existsSync();

  /// 某資料夾內所有檔案的「相對路徑 → 位元組長度」，用來確認檔案完全沒變
  Map<String, int> listing(Directory dir) => {
        if (dir.existsSync())
          for (final f in dir.listSync(recursive: true).whereType<File>())
            p.relative(f.path, from: dir.path): f.lengthSync(),
      };

  Future<RestoreResult> restore(String fileId) async =>
      restorer.apply(await restorer.prepare(fileId));

  void expectTempCleaned() {
    expect(Directory(p.join(tmpDir.path, BackupRestorer.workDirName)).existsSync(),
        isFalse, reason: 'restore_tmp/ 應已清理');
    expect(tmpDir.listSync(), isEmpty, reason: '暫存 ZIP 應已清理');
    expect(File('$dbPath.new').existsSync(), isFalse, reason: '.new 應已清理');
  }

  Future<Set<String>> tableNames(Database db) async => (await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table'"))
      .map((r) => r['name']! as String)
      .toSet();

  // ══════════════════════════════════════════════════════════════════════════
  // a / l. v3 舊備份（沒有 manifest）
  // ══════════════════════════════════════════════════════════════════════════

  test('a + l. 沒有 manifest 的 v3 備份：可還原、自動遷移到 v4、markers 逐筆一致',
      () async {
    await seedCurrent(markers: 2);

    final backupMarkers = [
      for (var i = 0; i < 10; i++)
        markerRow('backup-$i',
            photos: ['/data/user/0/com.travelmark.app/app_flutter/photos/$i.jpg'])
          ..['weather_condition'] = i.isEven ? 'Rain' : null
          ..['temperature'] = i.isEven ? 10.0 + i : null,
    ];
    source.files['v3'] = zipOf({
      'travel_mark.db': await buildDbBytes(
          version: 3, schema: [_v3MarkersSql], markers: backupMarkers),
    });

    final prepared = await restorer.prepare('v3');
    expect(prepared.hasManifest, isFalse);
    expect(prepared.backupSchemaVersion, 3);
    expect(prepared.backupMarkerCount, 10);
    expect(prepared.backupTripCount, 0);
    expect(prepared.currentMarkerCount, 2);

    final result = await restorer.apply(prepared);
    expect(result.restoredMarkerCount, 10);
    expect(result.safetyCopyPath, isNotNull);

    final db = await helper.database;
    expect(await rows(db, 'markers'), equals(backupMarkers));
    // l. 版本 4、三張旅程表存在
    expect(await db.getVersion(), 5); // 升級路徑一路到目前版本 v5
    expect(await tableNames(db), containsAll(_tripTables));

    // 保險副本是還原前的 2 筆資料
    final safety = await databaseFactoryFfi.openDatabase(result.safetyCopyPath!,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    expect((await rows(safety, 'markers')).map((r) => r['id']),
        ['current-0', 'current-1']);
    await safety.close();

    expectTempCleaned();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // b / l. 本次的手機備份格式（以正式的 createBackup 產生）
  // ══════════════════════════════════════════════════════════════════════════

  test('b + l. schemaVersion 4、含 manifest 的新格式備份可還原', () async {
    // 用另一個資料庫當「另一支手機」，以正式流程產生備份 ZIP
    final otherDocs = Directory(p.join(root.path, 'other_docs'))..createSync();
    final otherTmp = Directory(p.join(root.path, 'other_tmp'))..createSync();
    final other = DatabaseHelper.forPath(
        p.join(root.path, 'other', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final otherDb = await other.database;
    for (var i = 0; i < 4; i++) {
      await otherDb.insert('markers', markerRow('phone-$i'));
    }
    await otherDb.insert('trips', tripRow('phone-trip'));
    await otherDb.insert('trip_stops', {
      'id': 'stop-1',
      'trip_id': 'phone-trip',
      'day_index': 0,
      'name': '淺草寺',
      'latitude': 35.71,
      'longitude': 139.79,
    });
    final expectedMarkers = await rows(otherDb, 'markers');
    final expectedTrips = await rows(otherDb, 'trips');

    final upload = CapturingUploadTarget();
    await BackupRepositoryImpl(
      databaseHelper: other,
      uploadTargetFactory: () => upload,
      temporaryDirectory: () async => otherTmp,
      documentsDirectory: () async => otherDocs,
      downloadsDirectory: () async => otherTmp,
      appVersion: () async => '1.5.1+16',
    ).createBackup();
    await other.closeDatabase();
    source.files['phone'] = upload.bytes!;

    await seedCurrent(markers: 1, trips: 1);

    final prepared = await restorer.prepare('phone');
    expect(prepared.hasManifest, isTrue);
    expect(prepared.backupSchemaVersion, 5);
    expect(prepared.backupMarkerCount, 4);
    expect(prepared.backupTripCount, 1);
    expect(prepared.currentTripCount, 1);

    await restorer.apply(prepared);

    final db = await helper.database;
    expect(await db.getVersion(), 5); // 升級路徑一路到目前版本 v5
    expect(await tableNames(db), containsAll(_tripTables));
    expect(await rows(db, 'markers'), equals(expectedMarkers));
    expect(await rows(db, 'trips'), equals(expectedTrips));
    expect((await rows(db, 'trip_stops')).single['name'], '淺草寺');
    expectTempCleaned();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // c / d / e. 驗證不通過：現有資料與檔案完全不變
  // ══════════════════════════════════════════════════════════════════════════

  group('驗證不通過時現有資料與檔案完全不變', () {
    late List<Map<String, Object?>> markersBefore;
    late Map<String, int> dbDirBefore;
    late Map<String, int> docsBefore;

    setUp(() async {
      await seedCurrent(markers: 3, trips: 1);
      writePhoto('keep.jpg', 'keep');
      markersBefore = await rows(await helper.database, 'markers');
      dbDirBefore = listing(Directory(p.dirname(dbPath)));
      docsBefore = listing(docsDir);
    });

    Future<void> expectUnchanged() async {
      expect(await rows(await helper.database, 'markers'), markersBefore);
      expect(listing(Directory(p.dirname(dbPath))), dbDirBefore);
      expect(listing(docsDir), docsBefore);
      expect(Directory(p.join(docsDir.path, BackupRestorer.safetyDirName))
          .existsSync(), isFalse, reason: '不應建立保險副本');
      expectTempCleaned();
    }

    Matcher rejectedWith(RestoreRejectReason reason) => throwsA(
        isA<RestoreRejectedException>().having((e) => e.reason, 'reason', reason));

    test('c. user_version 較新的備份被拒絕', () async {
      source.files['newer'] = zipOf({
        'travel_mark.db': await buildDbBytes(
            version: DatabaseHelper.currentSchemaVersion + 1,
            schema: [_v3MarkersSql],
            markers: [markerRow('future')]),
        'manifest.json': text('{"schemaVersion": 3}'), // manifest 寫什麼都不採信
      });

      await expectLater(restorer.prepare('newer'),
          rejectedWith(RestoreRejectReason.newerVersion));
      expect(RestoreRejectReason.newerVersion.defaultMessage,
          '此備份來自較新版本，請先更新 App');
      await expectUnchanged();
    });

    test('d. integrity_check 失敗（資料頁損毀）', () async {
      final bytes = await buildDbBytes(
          version: 3,
          schema: [_v3MarkersSql],
          markers: [for (var i = 0; i < 40; i++) markerRow('m$i')]);
      expect(bytes.length, greaterThan(8192));
      bytes.fillRange(4096, 8192, 0xAB);
      source.files['corrupt'] = zipOf({'travel_mark.db': bytes});

      await expectLater(restorer.prepare('corrupt'),
          rejectedWith(RestoreRejectReason.integrityFailed));
      await expectUnchanged();
    });

    test('d-2. travel_mark.db 根本不是 SQLite 檔', () async {
      source.files['garbage'] =
          zipOf({'travel_mark.db': text('this is not a database' * 100)});

      await expectLater(restorer.prepare('garbage'),
          rejectedWith(RestoreRejectReason.integrityFailed));
      await expectUnchanged();
    });

    test('e. markers 表不存在 → 不是有效的 TravelMark 備份', () async {
      source.files['foreign'] = zipOf({
        'travel_mark.db': await buildDbBytes(
            version: 1, schema: ['CREATE TABLE notes (id TEXT)']),
      });

      await expectLater(restorer.prepare('foreign'),
          rejectedWith(RestoreRejectReason.notTravelMarkBackup));
      await expectUnchanged();
    });

    test('ZIP 中沒有 travel_mark.db → 備份檔中找不到資料庫', () async {
      source.files['nodb'] = zipOf({
        'manifest.json': text('{}'),
        'photos/a.jpg': text('a'),
      });

      await expectLater(restorer.prepare('nodb'),
          rejectedWith(RestoreRejectReason.databaseMissing));
      expect(RestoreRejectReason.databaseMissing.defaultMessage, '備份檔中找不到資料庫');
      await expectUnchanged();
    });

    // h. 路徑穿越 / 絕對路徑
    for (final evil in [
      '../evil.txt',
      'photos/../../evil.txt',
      '/travelmark_abs_evil.txt',
      r'C:\travelmark_abs_evil.txt',
      r'photos\..\..\evil.txt',
    ]) {
      test('h. ZIP 含 "$evil" → 整份拒絕，沒有檔案寫到暫存資料夾外', () async {
        source.files['evil'] = zipOf({
          'travel_mark.db': await buildV4DbBytes(markers: [markerRow('x')]),
          'photos/ok.jpg': text('ok'),
          evil: text('pwned'),
        });

        await expectLater(restorer.prepare('evil'),
            rejectedWith(RestoreRejectReason.unsafePath));

        // 暫存資料夾外：tmp/、root/、docs/ 都沒有 evil.txt；絕對路徑目標也不存在
        expect(File(p.join(tmpDir.path, 'evil.txt')).existsSync(), isFalse);
        expect(File(p.join(root.path, 'evil.txt')).existsSync(), isFalse);
        expect(File(p.join(docsDir.path, 'evil.txt')).existsSync(), isFalse);
        expect(File('/travelmark_abs_evil.txt').existsSync(), isFalse);
        // 連合法的 photos/ok.jpg 也沒寫入（先檢查全部項目才解壓）
        expect(photoExists('ok.jpg'), isFalse);
        await expectUnchanged();
      });
    }
  });

  test('h-2. isUnsafeEntryName 判斷', () {
    for (final bad in [
      '../a',
      'a/../b',
      'photos/..',
      '/etc/passwd',
      r'\windows\x',
      'C:/x',
      r'D:\x',
      r'photos\..\x',
    ]) {
      expect(BackupRestorer.isUnsafeEntryName(bad), isTrue, reason: bad);
    }
    for (final ok in [
      'travel_mark.db',
      'manifest.json',
      'photos/1.jpg',
      'photos/sub/2.png',
      'other/file.txt',
      // 檔名中含連續句點，但沒有任何片段恰好是 ".."
      'photos/a..jpg',
      'photos/..hidden.jpg',
      'photos/x.../y.jpg',
      'photos/.../z.jpg',
    ]) {
      expect(BackupRestorer.isUnsafeEntryName(ok), isFalse, reason: ok);
    }
  });

  test('h-3. "photos/a..jpg" 這類含連續句點的合法檔名可正常還原', () async {
    await seedCurrent(markers: 1);
    source.files['dots'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: [markerRow('x')]),
      'photos/a..jpg': text('double-dot'),
    });

    final result = await restore('dots');

    expect(result.restoredMarkerCount, 1);
    expect(readPhoto('a..jpg'), 'double-dot');
    expectTempCleaned();
  });

  test('只接受 travel_mark.db、manifest.json、photos/；其他項目忽略', () async {
    source.files['extra'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: [markerRow('x')]),
      'restore_safety/old.db': text('x'),
      'notes.txt': text('x'),
      'photos/a.jpg': text('a'),
    });

    final prepared = await restorer.prepare('extra');
    final staged = listing(Directory(prepared.workDirPath)).keys
        .map((k) => k.replaceAll(r'\', '/'))
        .toSet();
    expect(staged, {'travel_mark.db', 'photos/a.jpg'});
    await restorer.cancel(prepared);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // f. 第 6 步之後失敗 → 回復
  // ══════════════════════════════════════════════════════════════════════════

  for (final stage in [
    RestoreStage.afterClose,
    RestoreStage.afterReplace,
    RestoreStage.afterReopen,
    RestoreStage.afterPhotos,
  ]) {
    test('f. ${stage.name} 失敗 → 資料逐筆回復到還原前，新增的照片移除', () async {
      await seedCurrent(markers: 3, trips: 2);
      writePhoto('existing.jpg', 'existing');
      final db0 = await helper.database;
      final markersBefore = await rows(db0, 'markers');
      final tripsBefore = await rows(db0, 'trips');

      source.files['b'] = zipOf({
        'travel_mark.db': await buildDbBytes(
            version: 3,
            schema: [_v3MarkersSql],
            markers: [markerRow('backup-only')]),
        'photos/new.jpg': text('new'),
        'photos/existing.jpg': text('from-backup'),
      });

      restorer.debugHook = (s) async {
        if (s == stage) throw StateError('模擬 ${s.name} 失敗');
      };

      await expectLater(
        restore('b'),
        throwsA(isA<RestoreFailedException>()
            .having((e) => e.rolledBack, 'rolledBack', isTrue)
            .having((e) => e.rollbackError, 'rollbackError', isNull)
            .having((e) => '${e.cause}', 'cause', contains(stage.name))),
      );

      final db = await helper.database;
      expect(await rows(db, 'markers'), equals(markersBefore));
      expect(await rows(db, 'trips'), equals(tripsBefore));
      expect(await db.getVersion(), 5); // 升級路徑一路到目前版本 v5

      expect(readPhoto('existing.jpg'), 'existing');
      expect(photoExists('new.jpg'), isFalse, reason: '還原新增的照片要移除');
      for (final suffix in ['-journal', '-wal', '-shm']) {
        expect(File('$dbPath$suffix').existsSync(), isFalse);
      }
      // 還原過程中因舊版備份產生的 .pre_v4.bak / .pre_v5.bak 也要移除
      expect(File('$dbPath$kPreV4BackupSuffix').existsSync(), isFalse);
      expect(File('$dbPath$kPreV5BackupSuffix').existsSync(), isFalse);
      expectTempCleaned();
    });
  }

  test('f-2. 建立保險副本失敗 → 中止，資料與檔案完全不變', () async {
    await seedCurrent(markers: 2);
    final before = await rows(await helper.database, 'markers');
    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: [markerRow('x')]),
    });

    helper.debugAfterSnapshotCopy = (path) async {
      final copy = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(singleInstance: false));
      await copy.delete('markers'); // 讓保險副本驗證失敗
      await copy.close();
    };

    await expectLater(
        restore('b'), throwsA(isA<SnapshotVerificationException>()));
    helper.debugAfterSnapshotCopy = null;

    expect(await rows(await helper.database, 'markers'), before);
    expectTempCleaned();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // g. 殘留的 -journal / -wal / -shm
  // ══════════════════════════════════════════════════════════════════════════

  test('g. 正式位置旁有內容的 -journal 等殘留檔 → 替換前被刪除，資料正確', () async {
    await seedCurrent(markers: 2);
    final backupMarkers = [markerRow('b1'), markerRow('b2'), markerRow('b3')];
    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: backupMarkers),
    });

    restorer.debugHook = (stage) async {
      if (stage == RestoreStage.afterSafetyCopy) {
        // 模擬上次異常留下、且有內容的日誌檔
        for (final suffix in ['-journal', '-wal', '-shm']) {
          File('$dbPath$suffix').writeAsBytesSync(List.filled(2048, 0x5A));
        }
      }
      if (stage == RestoreStage.afterClose) {
        // 6b 之後、替換之前就必須已刪除（確認是還原流程刪的）
        for (final suffix in ['-journal', '-wal', '-shm']) {
          expect(File('$dbPath$suffix').existsSync(), isFalse,
              reason: '$suffix 應在替換前刪除');
        }
      }
    };

    final result = await restore('b');

    expect(result.restoredMarkerCount, 3);
    final db = await helper.database;
    expect(await rows(db, 'markers'), equals(backupMarkers));
    final integrity = await db.rawQuery('PRAGMA integrity_check');
    expect(integrity.single.values.single, 'ok');
    for (final suffix in ['-journal', '-wal', '-shm']) {
      expect(File('$dbPath$suffix').existsSync(), isFalse);
    }
  });

  // ══════════════════════════════════════════════════════════════════════════
  // i. 照片只補缺
  // ══════════════════════════════════════════════════════════════════════════

  test('i. 照片：同名不覆蓋、只補缺、現有照片保留；回報找不到的照片數', () async {
    await seedCurrent(markers: 1);
    writePhoto('a.jpg', 'current-a');
    writePhoto('c.jpg', 'current-c');

    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: [
        // 舊裝置絕對路徑：b.jpg 會隨備份補上；zzz.jpg 備份中沒有
        markerRow('m1', photos: [
          '/data/user/0/old.device/app_flutter/photos/b.jpg',
          '/data/user/0/old.device/app_flutter/photos/zzz.jpg',
        ]),
        markerRow('m2', photos: ['/somewhere/a.jpg']),
      ]),
      'photos/a.jpg': text('backup-a'),
      'photos/b.jpg': text('backup-b'),
      'photos/sub/d.jpg': text('backup-d'),
    });

    final result = await restore('b');

    expect(readPhoto('a.jpg'), 'current-a', reason: '同名不覆蓋');
    expect(readPhoto('b.jpg'), 'backup-b', reason: '缺少的補上');
    expect(readPhoto('sub/d.jpg'), 'backup-d');
    expect(readPhoto('c.jpg'), 'current-c', reason: '備份沒有的現有照片仍在');
    expect(result.missingPhotoCount, 1, reason: '只有 zzz.jpg 找不到');
  });

  // ══════════════════════════════════════════════════════════════════════════
  // j. 全新安裝
  // ══════════════════════════════════════════════════════════════════════════

  test('j. 全新安裝（無現有資料庫）可還原，且不建立保險副本', () async {
    expect(File(dbPath).existsSync(), isFalse);
    final backupMarkers = [markerRow('b1'), markerRow('b2')];
    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: backupMarkers),
    });

    final prepared = await restorer.prepare('b');
    expect(prepared.currentMarkerCount, 0);
    expect(prepared.currentTripCount, 0);
    expect(File(dbPath).existsSync(), isFalse, reason: 'prepare 不可建立資料庫');

    final result = await restorer.apply(prepared);

    expect(result.safetyCopyPath, isNull);
    expect(Directory(p.join(docsDir.path, BackupRestorer.safetyDirName))
        .existsSync(), isFalse);
    expect(await rows(await helper.database, 'markers'), equals(backupMarkers));
    expectTempCleaned();
  });

  test('j-2. 全新安裝時第 6 步之後失敗 → 刪除未完成的資料庫並回報失敗', () async {
    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: [markerRow('b1')]),
    });
    restorer.debugHook = (s) async {
      if (s == RestoreStage.afterReopen) throw StateError('boom');
    };

    await expectLater(
      restore('b'),
      throwsA(isA<RestoreFailedException>()
          .having((e) => e.rolledBack, 'rolledBack', isFalse)
          .having((e) => e.rollbackError, 'rollbackError', isNull)),
    );
    expect(File(dbPath).existsSync(), isFalse);
    expectTempCleaned();
  });

  // ══════════════════════════════════════════════════════════════════════════
  // k. 使用者取消
  // ══════════════════════════════════════════════════════════════════════════

  test('k. 確認對話框取消 → 資料不動、暫存已清理，之後不可再套用', () async {
    await seedCurrent(markers: 2);
    final before = await rows(await helper.database, 'markers');
    final dbDirBefore = listing(Directory(p.dirname(dbPath)));
    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: [markerRow('x')]),
      'photos/new.jpg': text('new'),
    });

    final prepared = await restorer.prepare('b');
    expect(Directory(prepared.workDirPath).existsSync(), isTrue);

    await restorer.cancel(prepared);

    expect(await rows(await helper.database, 'markers'), before);
    expect(listing(Directory(p.dirname(dbPath))), dbDirBefore);
    expect(photoExists('new.jpg'), isFalse);
    expectTempCleaned();
    await expectLater(restorer.apply(prepared), throwsStateError);
  });

  // ══════════════════════════════════════════════════════════════════════════
  // 其他：保險副本數量、維護鎖、確認對話框資料
  // ══════════════════════════════════════════════════════════════════════════

  test('保險副本只保留最近 3 份', () async {
    await seedCurrent(markers: 1);
    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(markers: [markerRow('x')]),
    });

    final created = <String>[];
    for (var i = 0; i < 4; i++) {
      created.add((await restore('b')).safetyCopyPath!);
    }

    final dir = Directory(p.join(docsDir.path, BackupRestorer.safetyDirName));
    final remaining = dir.listSync().map((e) => e.path).toSet();
    expect(remaining, created.skip(1).toSet(), reason: '最舊的一份應被刪除');
  });

  test('還原期間其他呼叫端取得資料庫要等還原完成（不會拿到替換中的檔案）', () async {
    await seedCurrent(markers: 2);
    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(
          markers: [markerRow('b1'), markerRow('b2'), markerRow('b3')]),
    });

    Future<Database>? outsider;
    var outsiderDone = false;
    restorer.debugHook = (stage) async {
      if (stage == RestoreStage.afterClose) {
        // 從維護 Zone 之外（模擬 UI）要求資料庫
        final pending = Zone.root.run(() => helper.database);
        outsider = pending;
        unawaited(pending.then((_) => outsiderDone = true));
      }
      if (stage == RestoreStage.afterPhotos) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(outsiderDone, isFalse, reason: '還原完成前不可取得資料庫');
      }
    };

    await restore('b');

    final db = await outsider!;
    final c = (await db.rawQuery('SELECT COUNT(*) AS c FROM markers'))
        .first['c'];
    expect(c, 3, reason: '等到的是還原後的資料庫');
  });

  test('確認對話框用的筆數：備份標記比目前少時 backupHasFewerMarkers 為 true',
      () async {
    await seedCurrent(markers: 5, trips: 2);
    source.files['b'] = zipOf({
      'travel_mark.db': await buildV4DbBytes(
          markers: [markerRow('x')], trips: [tripRow('t')]),
    });

    final prepared = await restorer.prepare('b');
    expect(prepared.backupMarkerCount, 1);
    expect(prepared.backupTripCount, 1);
    expect(prepared.currentMarkerCount, 5);
    expect(prepared.currentTripCount, 2);
    expect(prepared.backupHasFewerMarkers, isTrue);
    await restorer.cancel(prepared);
  });
}
