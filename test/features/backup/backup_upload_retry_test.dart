// 建立備份（BackupRepositoryImpl + DriveUploadTarget + DriveResumableUploader）
// 搭配 createBackupAndRecord 的端對端測試：假的 Drive 伺服器、假的 SharedPreferences
//
// 驗證重點：
//   - 第 1、2 次失敗、第 3 次成功 → 備份成功，之後才清理舊備份、更新備份時間與旗標
//   - 全部失敗 → 不 prune、不刪 Drive 上任何檔案、不更新備份時間、
//     未備份旗標維持 true、Downloads 副本保留、Drive 上沒有半成品
//   - 401 不重試，同樣不 prune、不更新狀態
//   - 完成後大小不符 → 刪除該檔、不 prune、不更新狀態

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/services/preferences_service.dart';
import 'package:travel_mark/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:travel_mark/features/backup/data/upload/drive_resumable_uploader.dart';
import 'package:travel_mark/features/backup/domain/backup_upload_errors.dart';
import 'package:travel_mark/features/backup/presentation/providers/backup_provider.dart';

import 'support/fake_drive_server.dart';

void main() {
  late Directory root;
  late Directory tmpDir;
  late Directory downloadsDir;
  late DatabaseHelper helper;
  late List<Duration> waits;
  final prefs = PreferencesService.instance;
  final fixedNow = DateTime(2026, 12, 10, 12);

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('travel_mark_upload_');
    tmpDir = Directory(p.join(root.path, 'tmp'))..createSync();
    downloadsDir = Directory(p.join(root.path, 'downloads'))..createSync();
    final docsDir = Directory(p.join(root.path, 'docs'))..createSync();
    helper = DatabaseHelper.forPath(
        p.join(root.path, 'databases', 'travel_mark.db'),
        factory: databaseFactoryFfi);
    final db = await helper.database;
    await db.insert('markers', {
      'id': 'm1',
      'title': '地標',
      'country': 'Japan',
      'created_at': DateTime(2024, 1, 1).millisecondsSinceEpoch,
      'latitude': 35.0,
      'longitude': 139.0,
      'rating': 5,
    });
    // 照片讓 ZIP 超過一段（256 KiB），覆蓋多段上傳；用亂數內容避免被壓縮得太小
    final rnd = Random(42);
    File(p.join(docsDir.path, 'photos', 'big.jpg'))
      ..createSync(recursive: true)
      ..writeAsBytesSync(List.generate(600 * 1024, (_) => rnd.nextInt(256)));

    // 上次備份時間未設定、有尚未備份的資料
    SharedPreferences.setMockInitialValues(
        {'backup_has_unbacked_changes': true});
    waits = [];
  });

  tearDown(() async {
    await helper.closeDatabase();
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  /// 使用假的 Drive 伺服器的正式上傳目標（每段 256 KiB、不實際等待）
  BackupRepositoryImpl repoFor(FakeDriveServer server) {
    late final BackupRepositoryImpl repo;
    repo = BackupRepositoryImpl(
      databaseHelper: helper,
      uploadTargetFactory: () => DriveUploadTarget(
        repo,
        authClient: () async => server.client,
        uploader: (c) => DriveResumableUploader(c,
            chunkSize: kDriveChunkUnit, delay: (d) async => waits.add(d)),
      ),
      temporaryDirectory: () async => tmpDir,
      documentsDirectory: () async => Directory(p.join(root.path, 'docs')),
      downloadsDirectory: () async => downloadsDir,
      appVersion: () async => '1.7.1+19',
    );
    return repo;
  }

  Future<void> expectStateUntouched(FakeDriveServer server) async {
    expect(server.backupListCalls, 0, reason: '不可執行 prune');
    expect(server.deletedIds.where((id) => id.startsWith('old')), isEmpty,
        reason: '不可刪除任何舊備份');
    expect(await prefs.getLastBackupAt(), isNull, reason: '不可更新備份時間');
    expect(await prefs.getHasUnbackedChanges(), isTrue,
        reason: '未備份旗標維持 true');
    expect(downloadsDir.listSync(), hasLength(1), reason: 'Downloads 副本保留');
    expect(tmpDir.listSync(), isEmpty, reason: '暫存 ZIP 已清理');
  }

  test('第 1、2 次失敗、第 3 次成功：備份成功，之後才清理舊備份並更新狀態', () async {
    final server = FakeDriveServer(existingBackups: 5)
      ..faults.addAll([
        const DriveFault.socket(DriveReq.start),
        const DriveFault.status(DriveReq.start, 502),
      ]);

    final entity =
        await createBackupAndRecord(repoFor(server), now: () => fixedNow);

    expect(waits, [const Duration(seconds: 2), const Duration(seconds: 5)]);
    expect(entity.id, isNotEmpty);
    expect(entity.name, matches(RegExp(r'^backup_\d{8}_\d{6}\.zip$')));
    expect(entity.localPath, isNotNull);
    // 上傳內容與 Downloads 副本一致，且確實分多段
    expect(server.createdFiles[entity.id],
        File(entity.localPath!).readAsBytesSync());
    expect(server.chunkStarts.length, greaterThan(1));
    // 成功後才 prune：5 份舊備份 + 1 份新備份 → 刪最舊 1 份
    expect(server.backupListCalls, 1);
    expect(server.deletedIds, hasLength(1));
    expect(server.deletedIds.single, startsWith('old'));
    expect(await prefs.getLastBackupAt(), fixedNow);
    expect(await prefs.getHasUnbackedChanges(), isFalse);
  });

  test('全部失敗：不 prune、不更新備份時間、未備份旗標維持 true、Downloads 副本保留', () async {
    final server = FakeDriveServer(existingBackups: 5);
    // 每次都在送出某一段時斷線（工作階段建立成功，但檔案永遠傳不完）
    server.faults.addAll(List.filled(8, const DriveFault.socket(DriveReq.chunk)));

    await expectLater(
      createBackupAndRecord(repoFor(server), now: () => fixedNow),
      throwsA(isA<BackupUploadFailedException>()),
    );

    expect(waits, const [
      Duration(seconds: 2),
      Duration(seconds: 5),
      Duration(seconds: 10),
    ]);
    expect(server.createdFiles, isEmpty, reason: 'Drive 上沒有半成品');
    await expectStateUntouched(server);
  });

  test('401：不重試，不 prune、不更新狀態', () async {
    final server = FakeDriveServer(existingBackups: 5)
      ..faults.add(const DriveFault.status(DriveReq.start, 401));

    await expectLater(
      createBackupAndRecord(repoFor(server)),
      throwsA(isA<drive.DetailedApiRequestError>()
          .having((e) => e.status, 'status', 401)),
    );

    expect(waits, isEmpty);
    await expectStateUntouched(server);
  });

  test('完成後大小不符：刪除該檔（不留半成品）、不 prune、不更新狀態', () async {
    final server = FakeDriveServer(existingBackups: 5, reportedSizeOverride: 1);

    await expectLater(
      createBackupAndRecord(repoFor(server)),
      throwsA(isA<BackupUploadFailedException>()),
    );

    expect(server.deletedIds, ['file-s1']);
    expect(server.createdFiles, isEmpty);
    await expectStateUntouched(server);
  });
}
