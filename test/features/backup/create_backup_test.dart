// BackupRepositoryImpl.createBackup 測試（不連網：以假的上傳目標取代 Google Drive）
//
// 驗證重點：
//   - ZIP 只含 travel_mark.db、manifest.json、photos/（排除暫存與 SQLite 輔助檔）
//   - ZIP 內的 travel_mark.db 是快照，筆數與 manifest、來源一致
//   - 既有行為：Downloads 複製、上傳、保留最近幾份（prune）都有執行
//   - 快照驗證失敗：不產生 ZIP、不複製到 Downloads、不上傳
//   - 成功或失敗都刪除暫存快照與暫存 ZIP

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:travel_mark/features/backup/domain/entities/backup_file_entity.dart';

// ── 假的上傳目標：記錄呼叫，並在上傳當下把 ZIP 內容讀出來（暫存 ZIP 之後會被刪） ──

class FakeUploadTarget implements BackupUploadTarget {
  FakeUploadTarget({this.failPrepare = false, this.failUpload = false});

  final bool failPrepare;
  final bool failUpload;
  int prepareCalls = 0;
  final uploadedNames = <String>[];
  final uploadedBytes = <List<int>>[];
  final prunedFolders = <String>[];

  @override
  Future<String> prepareFolder() async {
    prepareCalls++;
    if (failPrepare) throw StateError('請先登入 Google 帳號後再進行備份');
    return 'folder-1';
  }

  @override
  Future<BackupFileEntity> upload(
    String folderId,
    String zipPath,
    String fileName, {
    void Function(int sent, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (failUpload) throw const SocketException('上傳中斷');
    uploadedNames.add(fileName);
    uploadedBytes.add(File(zipPath).readAsBytesSync());
    return BackupFileEntity(
      id: 'drive-file-1',
      name: fileName,
      sizeBytes: uploadedBytes.last.length,
      createdTime: DateTime(2026, 11, 29),
    );
  }

  @override
  Future<void> pruneOldBackups(String folderId) async =>
      prunedFolders.add(folderId);
}

void main() {
  late Directory root;
  late Directory tmpDir;
  late Directory docsDir;
  late Directory downloadsDir;
  late DatabaseHelper helper;
  late Database db;
  late FakeUploadTarget target;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('travel_mark_backup_');
    tmpDir = Directory(p.join(root.path, 'tmp'))..createSync();
    docsDir = Directory(p.join(root.path, 'docs'))..createSync();
    downloadsDir = Directory(p.join(root.path, 'downloads'))..createSync();

    helper = DatabaseHelper.forPath(
      p.join(root.path, 'databases', 'travel_mark.db'),
      factory: databaseFactoryFfi,
    );
    db = await helper.database;
    target = FakeUploadTarget();
  });

  tearDown(() async {
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  BackupRepositoryImpl repo([FakeUploadTarget? t]) => BackupRepositoryImpl(
        databaseHelper: helper,
        uploadTargetFactory: () => t ?? target,
        temporaryDirectory: () async => tmpDir,
        documentsDirectory: () async => docsDir,
        downloadsDirectory: () async => downloadsDir,
        appVersion: () async => '1.5.1+16',
      );

  /// 3 markers、1 trip、2 stops、1 expense
  Future<void> seed() async {
    for (var i = 0; i < 3; i++) {
      await db.insert('markers', {
        'id': 'm$i',
        'title': '地標 $i',
        'country': 'Japan',
        'created_at': DateTime(2024, 1, 1).millisecondsSinceEpoch,
        'latitude': 35.0,
        'longitude': 139.0,
        'rating': 5,
      });
    }
    await db.insert('trips', {
      'id': 't1',
      'name': '東京',
      'start_date': '2026-12-01',
      'end_date': '2026-12-05',
      'created_at': '2026-11-29T00:00:00.000',
      'updated_at': '2026-11-29T00:00:00.000',
    });
    for (final s in ['s1', 's2']) {
      await db.insert('trip_stops', {
        'id': s,
        'trip_id': 't1',
        'day_index': 0,
        'name': s,
        'latitude': 35.0,
        'longitude': 139.0,
      });
    }
    await db.insert('trip_expenses', {
      'id': 'e1',
      'trip_id': 't1',
      'amount': 100,
      'spent_at': '2026-12-01T00:00:00.000',
    });
  }

  /// 建立照片與各種應被排除的檔案
  void createPhotoFiles() {
    void write(String rel, String content) {
      final f = File(p.joinAll([docsDir.path, ...rel.split('/')]));
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(content);
    }

    // 應進入 ZIP
    write('photos/1700000000001.jpg', 'jpg-bytes');
    write('photos/sub/1700000000002.png', 'png-bytes');
    // 應排除
    write('photos/old.bak', 'x');
    write('photos/cache.db-journal', 'x');
    write('photos/cache.db-wal', 'x');
    write('photos/cache.db-shm', 'x');
    write('photos/restore_tmp/1.jpg', 'x');
    write('photos/restore_safety/2.jpg', 'x');
    // photos/ 以外的東西本來就不進 ZIP
    write('restore_safety/travel_mark.db', 'x');
    write('restore_tmp/3.jpg', 'x');
    write('travel_mark.db.pre_v4.bak', 'x');
  }

  Archive decode(List<int> bytes) => ZipDecoder().decodeBytes(bytes);

  Set<String> fileNames(Archive a) =>
      a.files.where((f) => f.isFile).map((f) => f.name).toSet();

  /// 暫存資料夾內是否還有殘留（快照、ZIP、-journal 等）
  List<String> leftoversIn(Directory d) =>
      d.listSync(recursive: true).map((e) => p.basename(e.path)).toList();

  // ══════════════════════════════════════════════════════════════════════════

  test('成功：ZIP 內容、manifest、快照筆數，且 Downloads / 上傳 / prune 皆執行',
      () async {
    await seed();
    createPhotoFiles();

    final entity = await repo().createBackup();

    // ── 既有行為：上傳一次、prune 一次、Downloads 有同名同內容的檔案 ──────────
    expect(target.prepareCalls, 1);
    expect(target.uploadedNames, hasLength(1));
    final fileName = target.uploadedNames.single;
    expect(fileName, matches(RegExp(r'^backup_\d{8}_\d{6}\.zip$')));
    expect(target.prunedFolders, ['folder-1']);

    final localCopy = File(p.join(downloadsDir.path, fileName));
    expect(localCopy.existsSync(), isTrue);
    expect(localCopy.readAsBytesSync(), target.uploadedBytes.single);
    expect(entity.localPath, localCopy.path);
    expect(entity.name, fileName);

    // ── ZIP 內容只有 db、manifest、photos/（排除項目都不在）──────────────────
    final archive = decode(target.uploadedBytes.single);
    expect(fileNames(archive), {
      'travel_mark.db',
      'manifest.json',
      'photos/1700000000001.jpg',
      'photos/sub/1700000000002.png',
    });
    expect(
      utf8.decode(archive.findFile('photos/sub/1700000000002.png')!.content
          as List<int>),
      'png-bytes',
    );

    // ── manifest.json ─────────────────────────────────────────────────────
    final manifest = jsonDecode(utf8.decode(
            archive.findFile('manifest.json')!.content as List<int>))
        as Map<String, dynamic>;
    expect(manifest.keys.toSet(), {
      'schemaVersion',
      'appVersion',
      'createdAt',
      'journalMode',
      'counts',
      'settings', // 1.9.0：App 設定
    });
    // 沒有設定過地圖標記樣式 → 寫入 standard
    expect(manifest['settings'], {'map_marker_style': 'standard'});
    expect(manifest['schemaVersion'], 5);
    expect(manifest['appVersion'], '1.5.1+16');
    expect(DateTime.tryParse(manifest['createdAt'] as String), isNotNull);
    final actualMode =
        (await db.rawQuery('PRAGMA journal_mode')).first.values.first;
    expect(manifest['journalMode'], '$actualMode'.toLowerCase());
    expect(manifest['counts'],
        {'markers': 3, 'trips': 1, 'tripStops': 2, 'tripExpenses': 1});

    // ── ZIP 內的 travel_mark.db 是完整快照，筆數與 manifest 一致 ─────────────
    final extracted = File(p.join(root.path, 'extracted.db'))
      ..writeAsBytesSync(
          archive.findFile('travel_mark.db')!.content as List<int>);
    final snap = await databaseFactoryFfi.openDatabase(extracted.path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false));
    Future<int> c(String t) async =>
        (await snap.rawQuery('SELECT COUNT(*) AS c FROM $t')).first['c']!
            as int;
    expect(await snap.getVersion(), 5);
    expect(
      {
        'markers': await c('markers'),
        'trips': await c('trips'),
        'tripStops': await c('trip_stops'),
        'tripExpenses': await c('trip_expenses'),
      },
      manifest['counts'],
    );
    await snap.close();

    // ── 暫存快照與暫存 ZIP 都已刪除 ────────────────────────────────────────
    expect(leftoversIn(tmpDir), isEmpty);
  });

  test('快照驗證失敗：不產生 ZIP、不複製到 Downloads、不上傳，暫存檔清空', () async {
    await seed();
    createPhotoFiles();

    // 模擬筆數不一致：複製後、驗證前從快照刪掉一筆
    helper.debugAfterSnapshotCopy = (path) async {
      final copy = await databaseFactoryFfi.openDatabase(path,
          options: OpenDatabaseOptions(singleInstance: false));
      await copy.delete('markers', where: 'id = ?', whereArgs: ['m0']);
      await copy.close();
    };

    await expectLater(
      repo().createBackup(),
      throwsA(isA<SnapshotVerificationException>()),
    );

    expect(target.uploadedNames, isEmpty, reason: '不可上傳');
    expect(target.prunedFolders, isEmpty, reason: '不可刪除雲端舊備份');
    expect(leftoversIn(downloadsDir), isEmpty, reason: '不可複製到 Downloads');
    expect(leftoversIn(tmpDir), isEmpty, reason: '不可留下 ZIP 或快照');

    // 來源資料庫不受影響
    final rows = await db.rawQuery('SELECT COUNT(*) AS c FROM markers');
    expect(rows.first['c'], 3);
  });

  test('未登入（prepareFolder 失敗）：與原本相同，在建立快照前就失敗', () async {
    await seed();
    final failing = FakeUploadTarget(failPrepare: true);

    await expectLater(repo(failing).createBackup(), throwsA(isA<StateError>()));

    expect(failing.uploadedNames, isEmpty);
    expect(leftoversIn(tmpDir), isEmpty);
    expect(leftoversIn(downloadsDir), isEmpty);
  });

  test('資料庫不存在：回報錯誤，不建立空資料庫、不產生 ZIP、不上傳、不 prune', () async {
    createPhotoFiles();
    final missingDbPath = p.join(root.path, 'gone', 'travel_mark.db');
    final missingHelper =
        DatabaseHelper.forPath(missingDbPath, factory: databaseFactoryFfi);
    final r = BackupRepositoryImpl(
      databaseHelper: missingHelper,
      uploadTargetFactory: () => target,
      temporaryDirectory: () async => tmpDir,
      documentsDirectory: () async => docsDir,
      downloadsDirectory: () async => downloadsDir,
      appVersion: () async => '1.5.1+16',
    );

    await expectLater(
      r.createBackup(),
      throwsA(isA<DatabaseMissingException>().having(
          (e) => e.toString(), 'message', '找不到資料庫，無法備份')),
    );

    expect(File(missingDbPath).existsSync(), isFalse, reason: '不可建立空資料庫');
    expect(Directory(p.dirname(missingDbPath)).existsSync(), isFalse);
    expect(target.prepareCalls, 0, reason: '不需連 Drive');
    expect(target.uploadedNames, isEmpty, reason: '不可上傳');
    expect(target.prunedFolders, isEmpty, reason: '不可清理 Drive 舊備份');
    expect(leftoversIn(tmpDir), isEmpty, reason: '不可產生 ZIP 或快照');
    expect(leftoversIn(downloadsDir), isEmpty);

    await missingHelper.closeDatabase();
  });

  test('上傳失敗：不執行 Drive 舊備份清理，暫存檔清空（沿用原本流程順序）', () async {
    await seed();
    final failing = FakeUploadTarget(failUpload: true);

    await expectLater(
        repo(failing).createBackup(), throwsA(isA<SocketException>()));

    expect(failing.prepareCalls, 1);
    expect(failing.uploadedNames, isEmpty);
    expect(failing.prunedFolders, isEmpty, reason: '上傳失敗不可清理舊備份');
    expect(leftoversIn(tmpDir), isEmpty, reason: '暫存快照與 ZIP 要刪除');
    // 原本的順序是「先複製到 Downloads 再上傳」，所以本機副本仍會留下
    expect(leftoversIn(downloadsDir), hasLength(1));
  });

  test('沒有 photos/ 資料夾時，ZIP 只含 travel_mark.db 與 manifest.json', () async {
    await seed();

    await repo().createBackup();

    expect(fileNames(decode(target.uploadedBytes.single)),
        {'travel_mark.db', 'manifest.json'});
  });
}
