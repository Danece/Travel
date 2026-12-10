// DriveResumableUploader：Drive 續傳協定與重試規則（假的 Drive 伺服器，不連網）
//
// - 分段上傳：每段 256 KiB 的倍數、Content-Range 正確、中繼資料原樣送出
// - 第 1、2 次失敗、第 3 次成功 → 最終成功（間隔 2、5 秒）
// - 中斷後先查詢已收到的位元組，從該位置接續（不從頭）
// - 工作階段失效（404 / 410）→ 重新建立、從頭上傳（算一次重試）
// - 全部失敗（共 4 次，間隔 2、5、10 秒）→ BackupUploadFailedException
// - 401 / 403 不重試，原樣拋出 DetailedApiRequestError
// - 完成後大小不符 → 刪除該檔並視為失敗，不重試

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:travel_mark/features/backup/data/upload/drive_resumable_uploader.dart';
import 'package:travel_mark/features/backup/domain/backup_upload_errors.dart';

import 'support/fake_drive_server.dart';

/// 測試用每段大小：256 KiB（Drive 的最小單位）
const chunk = kDriveChunkUnit;

void main() {
  late Directory dir;
  late String zipPath;
  late Uint8List content;
  late FakeDriveServer server;
  late List<Duration> waits;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('drive_upload_');
    // 2.5 段：最後一段不是 256 KiB 的倍數
    content = Uint8List.fromList(
        List.generate(chunk * 2 + chunk ~/ 2, (i) => (i * 31 + 7) % 251));
    zipPath = p.join(dir.path, 'backup_20261210_120000.zip');
    File(zipPath).writeAsBytesSync(content);
    server = FakeDriveServer();
    waits = [];
  });

  tearDown(() => dir.deleteSync(recursive: true));

  DriveResumableUploader uploader({Duration? timeout}) => DriveResumableUploader(
        server.client,
        chunkSize: chunk,
        requestTimeout: timeout ?? kDriveRequestTimeout,
        delay: (d) async => waits.add(d),
      );

  final metadata = drive.File()
    ..name = 'backup_20261210_120000.zip'
    ..parents = ['folder-1'];

  Future<drive.File> upload({Duration? timeout}) =>
      uploader(timeout: timeout).upload(
          filePath: zipPath,
          metadata: metadata,
          fields: 'id,name,size,createdTime',
          contentType: 'application/octet-stream');

  const secs = [Duration(seconds: 2), Duration(seconds: 5), Duration(seconds: 10)];

  test('預設設定：每段 2 MiB、逾時 60 秒、間隔 2/5/10 秒（共 4 次）；每段須為 256 KiB 倍數', () {
    final u = DriveResumableUploader(server.client);
    expect(u.chunkSize, 2 * 1024 * 1024);
    expect(u.chunkSize % (256 * 1024), 0);
    expect(u.requestTimeout, const Duration(seconds: 60));
    expect(u.retryDelays, secs);
    expect(u.maxAttempts, 4);
    expect(() => DriveResumableUploader(server.client, chunkSize: 300 * 1024),
        throwsArgumentError);
  });

  test('成功：建立工作階段後分段上傳，中繼資料與內容都正確，不重試', () async {
    final f = await upload();

    expect(f.id, 'file-s1');
    expect(f.size, '${content.length}');
    expect(server.sessionsCreated, 1);
    expect(server.startQuery.single,
        {'uploadType': 'resumable', 'fields': 'id,name,size,createdTime'});
    // 中繼資料原樣送出（檔名、資料夾）
    expect(server.startMetadata.single,
        {'name': 'backup_20261210_120000.zip', 'parents': ['folder-1']});
    // 每段 256 KiB，最後一段 128 KiB
    expect(server.chunkStarts, [0, chunk, chunk * 2]);
    expect(server.createdFiles['file-s1'], content);
    expect(waits, isEmpty);
  });

  test('第 1、2 次失敗、第 3 次成功：最終成功，間隔 2、5 秒', () async {
    server.faults.addAll([
      const DriveFault.socket(DriveReq.start), // 第 1 次：建立工作階段時斷線
      const DriveFault.hang(DriveReq.chunk), // 第 2 次：第一段逾時
    ]);

    final f = await upload(timeout: const Duration(milliseconds: 100));

    expect(f.id, isNotNull);
    expect(server.createdFiles.values.single, content);
    expect(waits, secs.take(2));
  });

  test('5xx 也會重試，並從已收到的位置接續', () async {
    server.faults.add(const DriveFault.status(DriveReq.chunk, 503));

    await upload();

    expect(waits, [secs[0]]);
    expect(server.createdFiles.values.single, content);
  });

  test('中斷後先查詢已收到的位元組，從該位置接續，而不是從頭', () async {
    // 第二段 Drive 已收下但回應遺失 → 查詢得到 bytes=0-(2*chunk-1) → 從第三段接續
    // （第一段正常；送出第二段前才注入錯誤）
    var chunksSeen = 0;
    final u = DriveResumableUploader(
      _HookClient(server.client, onChunk: () {
        chunksSeen++;
        if (chunksSeen == 2) {
          server.faults.add(const DriveFault.dropAfterAccept(DriveReq.chunk));
        }
      }),
      chunkSize: chunk,
      delay: (d) async => waits.add(d),
    );

    await u.upload(
        filePath: zipPath,
        metadata: metadata,
        fields: 'id,name,size,createdTime');

    expect(server.sessionsCreated, 1, reason: '沿用同一個工作階段');
    // 第二段（chunk 起）只送一次，之後直接從第三段（2*chunk）接續
    expect(server.chunkStarts, [0, chunk, chunk * 2]);
    expect(server.log, [
      DriveReq.start,
      DriveReq.chunk,
      DriveReq.chunk, // 收下後斷線
      DriveReq.query, // 查詢已收到的位元組
      DriveReq.chunk,
    ]);
    expect(server.createdFiles.values.single, content);
    expect(waits, [secs[0]]);
  });

  test('Drive 沒收到該段時，查詢結果讓上傳從該段重送', () async {
    var chunksSeen = 0;
    final u = DriveResumableUploader(
      _HookClient(server.client, onChunk: () {
        if (++chunksSeen == 2) {
          server.faults.add(const DriveFault.socket(DriveReq.chunk));
        }
      }),
      chunkSize: chunk,
      delay: (d) async => waits.add(d),
    );

    await u.upload(
        filePath: zipPath,
        metadata: metadata,
        fields: 'id,name,size,createdTime');

    expect(server.chunkStarts, [0, chunk, chunk, chunk * 2]);
    expect(server.sessionsCreated, 1);
    expect(server.createdFiles.values.single, content);
  });

  for (final status in [404, 410]) {
    test('工作階段失效（$status）：重新建立工作階段、從頭上傳，算一次重試', () async {
      var chunksSeen = 0;
      final u = DriveResumableUploader(
        _HookClient(server.client, onChunk: () {
          if (++chunksSeen == 2) {
            server.faults.add(DriveFault.status(DriveReq.chunk, status));
          }
        }),
        chunkSize: chunk,
        delay: (d) async => waits.add(d),
      );

      final f = await u.upload(
          filePath: zipPath,
          metadata: metadata,
          fields: 'id,name,size,createdTime');

      expect(server.sessionsCreated, 2);
      expect(server.chunkStarts, [0, chunk, 0, chunk, chunk * 2]);
      expect(f.id, 'file-s2');
      expect(server.createdFiles.keys, ['file-s2']);
      expect(server.createdFiles['file-s2'], content);
      expect(waits, [secs[0]]);
    });
  }

  test('全部失敗：共 4 次、間隔 2、5、10 秒，拋出 BackupUploadFailedException', () async {
    server.faults.addAll(List.filled(4, const DriveFault.socket(DriveReq.start)));

    await expectLater(
      upload(),
      throwsA(isA<BackupUploadFailedException>()
          .having((e) => e.cause, 'cause', isA<SocketException>())),
    );

    expect(server.log, List.filled(4, DriveReq.start));
    expect(waits, secs);
    expect(server.createdFiles, isEmpty);
  });

  test('第 4 次才成功時仍視為成功', () async {
    server.faults.addAll(List.filled(3, const DriveFault.socket(DriveReq.start)));

    await upload();

    expect(waits, secs);
    expect(server.createdFiles.values.single, content);
  });

  for (final (kind, status) in [
    (DriveReq.start, 401),
    (DriveReq.start, 403),
    (DriveReq.chunk, 401),
    (DriveReq.chunk, 403),
  ]) {
    test('$status（${kind.name}）不重試，原樣拋出 DetailedApiRequestError', () async {
      server.faults.add(DriveFault.status(kind, status));

      await expectLater(
        upload(),
        throwsA(isA<drive.DetailedApiRequestError>()
            .having((e) => e.status, 'status', status)),
      );

      expect(waits, isEmpty, reason: '不可重試');
      // 只建立過一次工作階段請求，沒有再送任何請求
      expect(server.log.where((k) => k == DriveReq.start), hasLength(1));
      expect(server.log.last, kind);
      expect(server.createdFiles, isEmpty);
    });
  }

  test('完成後 Drive 回報的大小與本機不一致：刪除該檔、視為失敗、不重試', () async {
    server = FakeDriveServer(reportedSizeOverride: 123);

    await expectLater(upload(), throwsA(isA<BackupUploadFailedException>()));

    expect(server.deletedIds, ['file-s1'], reason: '不留下半成品');
    expect(server.createdFiles, isEmpty);
    expect(waits, isEmpty);
  });
}

/// 在每次送出分段（非查詢）前呼叫 [onChunk]，用來在指定段數注入錯誤
class _HookClient extends http.BaseClient {
  _HookClient(this._inner, {required this.onChunk});

  final http.Client _inner;
  final void Function() onChunk;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    final range = request.headers['content-range'];
    if (request.method == 'PUT' && range != null && !range.startsWith('bytes */')) {
      onChunk();
    }
    return _inner.send(request);
  }
}
