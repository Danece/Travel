// 1.9.0 階段 B：備份進度回報與取消
//
// - BackupProgress：整體比例（打包 0–30%、上傳 30–90%、驗證 90–100%）、可否取消
// - createBackup：依序回報打包（照片張數）→ 上傳（位元組）→ 驗證
// - 打包中取消：不上傳、不複製到 Downloads、不留下暫存 ZIP
// - 上傳中取消：刪除 Downloads 副本、不清理舊備份
// - 上傳器：每段送出前檢查取消，取消不重試，Drive 上沒有建立檔案
// - 進度文字：照片 n / N、已上傳 MB

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:travel_mark/core/database/database_helper.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:flutter/material.dart' show Locale;
import 'package:travel_mark/features/backup/data/repositories/backup_repository_impl.dart';
import 'package:travel_mark/features/backup/data/upload/drive_resumable_uploader.dart';
import 'package:travel_mark/features/backup/domain/backup_progress.dart';
import 'package:travel_mark/features/backup/domain/entities/backup_file_entity.dart';
import 'package:travel_mark/features/backup/presentation/pages/backup_page.dart';

import 'support/fake_drive_server.dart';

/// 假的上傳目標：模擬分 4 段上傳並回報進度；可在第 [cancelAtChunk] 段前被取消
class _ProgressTarget implements BackupUploadTarget {
  _ProgressTarget({this.onBeforeChunk});

  /// 每段送出前呼叫（測試在這裡按下取消）
  final void Function(int chunk)? onBeforeChunk;
  bool uploaded = false;
  bool pruned = false;
  int uploadCalls = 0;

  @override
  Future<String> prepareFolder() async => 'folder-1';

  @override
  Future<BackupFileEntity> upload(
    String folderId,
    String zipPath,
    String fileName, {
    void Function(int sent, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    uploadCalls++;
    final total = File(zipPath).lengthSync();
    for (var i = 1; i <= 4; i++) {
      onBeforeChunk?.call(i);
      if (isCancelled?.call() ?? false) throw const BackupCancelledException();
      onProgress?.call(total * i ~/ 4, total);
    }
    uploaded = true;
    return BackupFileEntity(
      id: 'drive-1',
      name: fileName,
      sizeBytes: total,
      createdTime: DateTime(2026, 12, 26),
    );
  }

  @override
  Future<void> pruneOldBackups(String folderId) async => pruned = true;
}

void main() {
  group('BackupProgress', () {
    test('整體比例依步驟區間換算', () {
      expect(const BackupProgress(BackupStep.pack).overall, 0);
      expect(const BackupProgress(BackupStep.pack, done: 5, total: 10).overall,
          closeTo(0.15, 1e-9));
      expect(const BackupProgress(BackupStep.upload, done: 1, total: 2).overall,
          closeTo(0.60, 1e-9));
      expect(const BackupProgress(BackupStep.verify).overall, 0.9);
    });

    test('總量未知時步驟比例為 null；驗證步驟不可取消', () {
      expect(const BackupProgress(BackupStep.upload).stepFraction, isNull);
      expect(const BackupProgress(BackupStep.pack).cancellable, isTrue);
      expect(const BackupProgress(BackupStep.upload).cancellable, isTrue);
      expect(const BackupProgress(BackupStep.verify).cancellable, isFalse);
    });

    test('取消權杖', () {
      final t = BackupCancelToken();
      expect(t.isCancelled, isFalse);
      t.throwIfCancelled();
      t.cancel();
      expect(t.throwIfCancelled, throwsA(isA<BackupCancelledException>()));
    });

    test('進度文字：照片張數、已上傳 MB、驗證無補充', () {
      final l10n = AppLocalizations(const Locale('zh', 'TW'));
      expect(
          backupStepDetail(
              const BackupProgress(BackupStep.pack, done: 25, total: 40), l10n),
          '照片 25 / 40');
      expect(
          backupStepDetail(
              const BackupProgress(BackupStep.upload,
                  done: 3 * 1024 * 1024, total: 12 * 1024 * 1024),
              l10n),
          '3.0 / 12.0 MB');
      expect(backupStepDetail(const BackupProgress(BackupStep.verify), l10n),
          isNull);
      expect(backupStepDetail(const BackupProgress(BackupStep.upload), l10n),
          isNull);
    });
  });

  group('createBackup 進度與取消', () {
    late Directory root;
    late Directory tmpDir;
    late Directory docsDir;
    late Directory downloadsDir;
    late DatabaseHelper helper;

    setUpAll(sqfliteFfiInit);

    setUp(() async {
      root = Directory.systemTemp.createTempSync('travel_mark_progress_');
      tmpDir = Directory(p.join(root.path, 'tmp'))..createSync();
      docsDir = Directory(p.join(root.path, 'docs'))..createSync();
      downloadsDir = Directory(p.join(root.path, 'downloads'))..createSync();
      helper = DatabaseHelper.forPath(
        p.join(root.path, 'databases', 'travel_mark.db'),
        factory: databaseFactoryFfi,
      );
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
      for (var i = 0; i < 3; i++) {
        File(p.join(docsDir.path, 'photos', '$i.jpg'))
          ..createSync(recursive: true)
          ..writeAsStringSync('photo-$i');
      }
      // 不備份的檔案不算在張數裡
      File(p.join(docsDir.path, 'photos', 'x.db-journal'))
          .writeAsStringSync('x');
    });

    tearDown(() async {
      await helper.closeDatabase();
      if (root.existsSync()) root.deleteSync(recursive: true);
    });

    BackupRepositoryImpl repo(_ProgressTarget target) => BackupRepositoryImpl(
          databaseHelper: helper,
          uploadTargetFactory: () => target,
          temporaryDirectory: () async => tmpDir,
          documentsDirectory: () async => docsDir,
          downloadsDirectory: () async => downloadsDir,
          appVersion: () async => '1.9.0+22',
        );

    test('成功：打包（照片 0→3）→ 上傳（位元組遞增）→ 驗證，整體比例只增不減', () async {
      final events = <BackupProgress>[];
      final target = _ProgressTarget();
      await repo(target).createBackup(onProgress: events.add);

      final pack = events.where((e) => e.step == BackupStep.pack).toList();
      expect(pack.map((e) => e.done), [0, 1, 2, 3]);
      expect(pack.every((e) => e.total == 3), isTrue,
          reason: 'x.db-journal 不備份，不算張數');

      final upload = events.where((e) => e.step == BackupStep.upload).toList();
      expect(upload.length, greaterThanOrEqualTo(4));
      expect(upload.last.done, upload.last.total);

      expect(events.last.step, BackupStep.verify);
      final overall = events.map((e) => e.overall).toList();
      for (var i = 1; i < overall.length; i++) {
        expect(overall[i], greaterThanOrEqualTo(overall[i - 1] - 1e-9));
      }
      expect(target.pruned, isTrue);
    });

    test('打包中取消：拋出取消、不上傳、不留 Downloads 副本與暫存檔', () async {
      final token = BackupCancelToken();
      final target = _ProgressTarget();
      await expectLater(
        repo(target).createBackup(
          cancelToken: token,
          onProgress: (e) {
            if (e.step == BackupStep.pack && e.done == 1) token.cancel();
          },
        ),
        throwsA(isA<BackupCancelledException>()),
      );
      expect(target.uploadCalls, 0);
      expect(downloadsDir.listSync(), isEmpty);
      expect(tmpDir.listSync(), isEmpty, reason: '半成品 ZIP 與快照都已刪除');
    });

    test('上傳中取消：刪除 Downloads 副本、不清理舊備份、不留暫存 ZIP', () async {
      final token = BackupCancelToken();
      final target = _ProgressTarget(onBeforeChunk: (i) {
        if (i == 3) token.cancel();
      });
      await expectLater(
        repo(target).createBackup(cancelToken: token),
        throwsA(isA<BackupCancelledException>()),
      );
      expect(target.uploaded, isFalse);
      expect(target.pruned, isFalse);
      expect(downloadsDir.listSync(), isEmpty);
      expect(tmpDir.listSync(), isEmpty);
    });

    test('本機資料不受取消影響', () async {
      final token = BackupCancelToken()..cancel();
      await expectLater(
        repo(_ProgressTarget()).createBackup(cancelToken: token),
        throwsA(isA<BackupCancelledException>()),
      );
      final db = await helper.database;
      expect((await db.query('markers')).length, 1);
      expect(Directory(p.join(docsDir.path, 'photos')).listSync().length, 4);
    });
  });

  group('DriveResumableUploader 取消', () {
    late Directory dir;
    late String zipPath;
    late FakeDriveServer server;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('drive_cancel_');
      zipPath = p.join(dir.path, 'backup.zip');
      File(zipPath).writeAsBytesSync(Uint8List.fromList(
          List.generate(kDriveChunkUnit * 3, (i) => i % 251)));
      server = FakeDriveServer();
    });

    tearDown(() => dir.deleteSync(recursive: true));

    test('送出第 2 段後取消：拋出取消、不重試、Drive 沒有建立檔案', () async {
      final sent = <int>[];
      var cancelled = false;
      final uploader = DriveResumableUploader(
        server.client,
        chunkSize: kDriveChunkUnit,
        delay: (_) async {},
      );
      await expectLater(
        uploader.upload(
          filePath: zipPath,
          metadata: drive.File()..name = 'backup.zip',
          fields: 'id,name,size,createdTime',
          onProgress: (s, total) {
            sent.add(s);
            if (sent.length == 2) cancelled = true;
          },
          isCancelled: () => cancelled,
        ),
        throwsA(isA<BackupCancelledException>()),
      );
      expect(sent, [kDriveChunkUnit, kDriveChunkUnit * 2]);
      expect(server.sessionsCreated, 1, reason: '取消不重試');
      expect(server.createdFiles, isEmpty);
    });

    test('成功時進度回報到 100%', () async {
      final sent = <int>[];
      await DriveResumableUploader(
        server.client,
        chunkSize: kDriveChunkUnit,
        delay: (_) async {},
      ).upload(
        filePath: zipPath,
        metadata: drive.File()..name = 'backup.zip',
        fields: 'id,name,size,createdTime',
        onProgress: (s, _) => sent.add(s),
      );
      expect(sent.last, kDriveChunkUnit * 3);
    });
  });
}
