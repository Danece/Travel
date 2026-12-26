// Google Drive 可續傳上傳（resumable upload protocol）
//
// 不使用 googleapis 內建的上傳（它的 multipart 一次送完整檔案；內建 resumable
// 只在單段 5xx 時重試、斷線後無法接續），改用同一個已授權的 http.Client
// 自行實作 Drive 續傳協定：
//
//   1. 建立工作階段：POST .../upload/drive/v3/files?uploadType=resumable
//      body 為檔案中繼資料（檔名、資料夾等，與原本 files.create 相同），
//      回應的 Location 即 session URI，保存起來供後續分段與查詢使用
//   2. 分段上傳：PUT session URI，Content-Range: bytes 起-迄/總長度
//      - 每段固定 [chunkSize]（256 KiB 的倍數，預設 2 MiB），最後一段不在此限
//      - 308 表示還需繼續，依回應的 Range（bytes=0-N）決定下一段起點
//      - 200 / 201 表示完成，回應 body 為檔案資訊
//   3. 中斷後接續：PUT session URI，Content-Range: bytes */總長度（空 body）
//      查詢 Drive 已收到多少，從該位置接續，不從頭重傳
//   4. 工作階段失效（404 / 410）：重新建立工作階段、從頭上傳（算一次重試）
//   5. 完成後確認 Drive 回傳的檔案大小與本機檔案一致；
//      不一致時刪除這份不完整的檔案並視為失敗（不留下會被列表當成正常備份的半成品）
//
// 重試規則（總共最多 4 次，間隔 2、5、10 秒）：
//   - 會重試：SocketException、TimeoutException（每個請求 60 秒逾時）、
//     http.ClientException、HttpException、TlsException、Drive 回應 5xx
//   - 不重試：401 / 403 等其他 4xx（原樣拋出 DetailedApiRequestError，
//     維持原本的授權錯誤處理）、大小不符
//   - 重試用完：拋出 BackupUploadFailedException（原始例外只寫 log）

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;

import '../../domain/backup_progress.dart';
import '../../domain/backup_upload_errors.dart';

/// Drive 規定：除了最後一段，每段大小必須是 256 KiB 的倍數
const kDriveChunkUnit = 256 * 1024;

/// 預設每段 2 MiB
const kDriveDefaultChunkSize = 8 * kDriveChunkUnit;

/// 每個請求的逾時
const kDriveRequestTimeout = Duration(seconds: 60);

/// 失敗後等待的間隔；長度 + 1 就是總嘗試次數（4 次）
const kDriveRetryDelays = [
  Duration(seconds: 2),
  Duration(seconds: 5),
  Duration(seconds: 10),
];

/// Drive 檔案上傳與刪除的端點
final _uploadEndpoint =
    Uri.parse('https://www.googleapis.com/upload/drive/v3/files');
const _filesEndpoint = 'https://www.googleapis.com/drive/v3/files';

class DriveResumableUploader {
  DriveResumableUploader(
    this._client, {
    this.chunkSize = kDriveDefaultChunkSize,
    this.requestTimeout = kDriveRequestTimeout,
    this.retryDelays = kDriveRetryDelays,
    Future<void> Function(Duration)? delay,
  }) : _delay = delay ?? Future<void>.delayed {
    if (chunkSize <= 0 || chunkSize % kDriveChunkUnit != 0) {
      throw ArgumentError.value(
          chunkSize, 'chunkSize', '必須是 256 KiB（$kDriveChunkUnit）的倍數');
    }
  }

  /// 已加上 OAuth 標頭的 http.Client（與 DriveApi 共用）
  final http.Client _client;

  /// 每段大小（最後一段除外）
  final int chunkSize;

  /// 每個請求的逾時
  final Duration requestTimeout;

  /// 每次失敗後等待的間隔
  final List<Duration> retryDelays;

  /// 等待函式（測試時換成不等待）
  final Future<void> Function(Duration) _delay;

  /// 總嘗試次數
  int get maxAttempts => retryDelays.length + 1;

  /// 上傳 [filePath]，中繼資料 [metadata] 原樣送出（檔名、資料夾等）。
  /// [fields] 必須包含 id 與 size，完成後用來驗證檔案大小。
  ///
  /// [onProgress]：每段送出後回報（已被 Drive 接收的位元組, 總長度）。
  /// [isCancelled]：每段送出前檢查，回傳 true 時拋出 [BackupCancelledException]；
  /// 續傳工作階段未完成時 Drive 不會建立檔案，所以中途取消不會留下半成品。
  Future<drive.File> upload({
    required String filePath,
    required drive.File metadata,
    required String fields,
    String contentType = 'application/zip',
    void Function(int sent, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final file = File(filePath);
    final total = await file.length();
    if (total == 0) {
      throw const BackupUploadFailedException('本機備份檔為空檔');
    }

    final raf = await file.open();
    try {
      final job = _UploadJob(
        uploader: this,
        raf: raf,
        total: total,
        metadataJson: jsonEncode(metadata.toJson()),
        fields: fields,
        contentType: contentType,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      final uploaded = await _runWithRetry(job);
      return await _verify(uploaded, total);
    } finally {
      await raf.close();
    }
  }

  /// 依重試規則執行上傳；成功回傳 Drive 的檔案資訊
  Future<drive.File> _runWithRetry(_UploadJob job) async {
    Object? lastError;
    for (var attempt = 1;; attempt++) {
      try {
        return await job.run();
      } on _SessionExpired catch (e) {
        // 工作階段失效：下一次重新建立、從頭上傳（這次也算一次重試）
        job.resetSession();
        lastError = e.cause;
      } catch (e) {
        if (!isRetryableUploadError(e)) rethrow; // 401 / 403 等：不重試
        // 網路類錯誤：保留工作階段，下一次先查詢已收到的位元組再接續
        lastError = e;
      }

      if (attempt >= maxAttempts) {
        debugPrint('[DriveUpload] 第 $attempt/$maxAttempts 次失敗，放棄：$lastError');
        throw BackupUploadFailedException('重試 $maxAttempts 次後仍失敗',
            cause: lastError);
      }
      final wait = retryDelays[attempt - 1];
      debugPrint('[DriveUpload] 第 $attempt/$maxAttempts 次失敗，'
          '${wait.inSeconds} 秒後重試：$lastError');
      await _delay(wait);
      // 等待重試期間使用者可能已取消
      job.throwIfCancelled();
    }
  }

  /// 確認 Drive 回傳的 id 與大小；大小不符時刪除該檔並視為失敗
  Future<drive.File> _verify(drive.File uploaded, int total) async {
    final id = uploaded.id;
    if (id == null || id.isEmpty) {
      throw const BackupUploadFailedException('Drive 未回傳檔案 id');
    }
    final remoteSize = int.tryParse(uploaded.size ?? '');
    if (remoteSize != total) {
      debugPrint('[DriveUpload] 檔案大小不符：Drive $remoteSize，本機 $total，刪除該檔');
      await _deleteQuietly(id);
      throw BackupUploadFailedException(
          '檔案大小不符（Drive $remoteSize / 本機 $total）');
    }
    return uploaded;
  }

  /// 盡力刪除 Drive 上不完整的檔案；失敗只寫 log
  Future<void> _deleteQuietly(String id) async {
    try {
      final res = await send('DELETE', Uri.parse('$_filesEndpoint/$id'));
      if (res.statusCode != 204 && res.statusCode != 200) {
        debugPrint('[DriveUpload] 刪除不完整檔案失敗：HTTP ${res.statusCode}');
      }
    } catch (e) {
      debugPrint('[DriveUpload] 刪除不完整檔案失敗：$e');
    }
  }

  /// 送出單一請求（含讀取回應 body），整段受 [requestTimeout] 限制
  @visibleForTesting
  Future<http.Response> send(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    List<int>? body,
  }) {
    Future<http.Response> go() async {
      final req = http.Request(method, uri)..headers.addAll(headers);
      if (body != null) req.bodyBytes = body;
      final streamed = await _client.send(req);
      return http.Response.fromStream(streamed);
    }

    return go().timeout(requestTimeout);
  }
}

/// 是否為可重試的網路類錯誤（含 Drive 5xx）
bool isRetryableUploadError(Object e) =>
    e is SocketException ||
    e is TimeoutException ||
    e is http.ClientException ||
    e is HttpException ||
    e is TlsException ||
    (e is drive.DetailedApiRequestError && (e.status ?? 0) >= 500);

// ── 單一檔案的上傳工作：保存 session URI，跨重試沿用 ──────────────────────────

class _UploadJob {
  _UploadJob({
    required this.uploader,
    required this.raf,
    required this.total,
    required this.metadataJson,
    required this.fields,
    required this.contentType,
    this.onProgress,
    this.isCancelled,
  });

  final void Function(int sent, int total)? onProgress;
  final bool Function()? isCancelled;

  /// 使用者已取消：拋出 [BackupCancelledException]（不可重試，直接往外傳）
  void throwIfCancelled() {
    if (isCancelled?.call() ?? false) throw const BackupCancelledException();
  }

  final DriveResumableUploader uploader;
  final RandomAccessFile raf;
  final int total;
  final String metadataJson;
  final String fields;
  final String contentType;

  /// 目前的工作階段（null 表示尚未建立或已失效）
  Uri? _session;

  /// 工作階段失效：下一次從頭建立
  void resetSession() => _session = null;

  /// 執行一次嘗試：
  ///   - 沒有工作階段 → 建立後從 0 開始
  ///   - 已有工作階段（上一次中斷）→ 先查詢已收到的位元組，從該位置接續
  Future<drive.File> run() async {
    int offset;
    if (_session == null) {
      _session = await _startSession();
      offset = 0;
    } else {
      final status = await _queryStatus();
      if (status.done != null) return status.done!;
      offset = status.offset;
    }

    while (true) {
      if (offset >= total) {
        // Drive 表示已收到全部但尚未完成：再查一次狀態
        final status = await _queryStatus();
        if (status.done != null) return status.done!;
        throw const BackupUploadFailedException('Drive 回報的已接收位元組異常');
      }
      // 每段送出前檢查取消；已送出的段落不會被中斷
      throwIfCancelled();
      final end = math.min(offset + uploader.chunkSize, total);
      final bytes = await _read(offset, end - offset);
      final res = await uploader.send('PUT', _session!,
          headers: {
            'content-type': contentType,
            'content-range': 'bytes $offset-${end - 1}/$total',
          },
          body: bytes);
      final status = _interpret(res);
      if (status.done != null) {
        onProgress?.call(total, total);
        return status.done!;
      }
      offset = status.offset;
      onProgress?.call(offset, total);
    }
  }

  /// 建立工作階段，回傳 session URI（Location）
  Future<Uri> _startSession() async {
    final uri = _uploadEndpoint
        .replace(queryParameters: {'uploadType': 'resumable', 'fields': fields});
    final res = await uploader.send('POST', uri,
        headers: {
          'content-type': 'application/json; charset=UTF-8',
          'x-upload-content-type': contentType,
          'x-upload-content-length': '$total',
        },
        body: utf8.encode(metadataJson));
    if (res.statusCode != 200) throw _apiError(res);
    final location = res.headers['location'];
    if (location == null || location.isEmpty) {
      throw drive.DetailedApiRequestError(
          res.statusCode, 'Resumable upload: 缺少 Location');
    }
    return Uri.parse(location);
  }

  /// 查詢 Drive 已收到的位元組（Content-Range: bytes */總長度）
  Future<_ChunkStatus> _queryStatus() async {
    final res = await uploader.send('PUT', _session!,
        headers: {'content-range': 'bytes */$total'}, body: const []);
    return _interpret(res);
  }

  /// 解讀分段 / 查詢的回應
  _ChunkStatus _interpret(http.Response res) {
    switch (res.statusCode) {
      case 200 || 201:
        final json = jsonDecode(res.body) as Map<String, dynamic>;
        return _ChunkStatus.done(drive.File.fromJson(json));
      case 308:
        return _ChunkStatus.next(_nextOffset(res.headers['range']));
      case 404 || 410:
        throw _SessionExpired(_apiError(res));
      default:
        throw _apiError(res);
    }
  }

  /// Range: bytes=0-N → 下一段從 N+1 開始；沒有 Range 表示尚未收到任何位元組
  static int _nextOffset(String? range) {
    if (range == null) return 0;
    final m = RegExp(r'bytes=0-(\d+)').firstMatch(range);
    return m == null ? 0 : int.parse(m.group(1)!) + 1;
  }

  /// 讀取本機檔案 [offset] 起 [length] 個位元組（只讀這一段，不載入整個檔案）
  Future<Uint8List> _read(int offset, int length) async {
    await raf.setPosition(offset);
    return raf.read(length);
  }

  /// 依 HTTP 狀態碼建立與 googleapis 相同的錯誤型別（401 / 403 維持原本的處理）
  static drive.DetailedApiRequestError _apiError(http.Response res) {
    String? message;
    try {
      final json = jsonDecode(res.body);
      if (json is Map && json['error'] is Map) {
        message = (json['error'] as Map)['message'] as String?;
      }
    } catch (_) {}
    return drive.DetailedApiRequestError(
        res.statusCode, message ?? 'HTTP ${res.statusCode}');
  }
}

/// 分段 / 查詢的結果：完成（[done]）或下一段起點（[offset]）
class _ChunkStatus {
  const _ChunkStatus.done(drive.File this.done) : offset = 0;
  const _ChunkStatus.next(this.offset) : done = null;

  final drive.File? done;
  final int offset;
}

/// 工作階段失效（404 / 410）
class _SessionExpired implements Exception {
  const _SessionExpired(this.cause);
  final Object cause;

  @override
  String toString() => 'Resumable session expired: $cause';
}
