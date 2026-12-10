// 測試用：模擬 Google Drive 的續傳上傳與檔案 API（搭配 http 的 MockClient）
//
// 支援：
//   - POST /upload/drive/v3/files?uploadType=resumable → 建立工作階段（回傳 Location）
//   - PUT  <session>，Content-Range: bytes a-b/total     → 接收一段；308 或 200
//   - PUT  <session>，Content-Range: bytes */total       → 查詢已收到的位元組
//   - GET  /drive/v3/files                                → 資料夾查詢 / 舊備份清單
//   - DELETE /drive/v3/files/<id>                         → 刪除
// 可用 [faults] 依序對指定種類的請求注入錯誤（斷線、逾時、收下後斷線、HTTP 狀態碼）。

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// 請求種類
enum DriveReq { start, chunk, query, list, delete }

/// 注入的錯誤
class DriveFault {
  /// 在處理前直接拋出 SocketException（Drive 沒收到這段）
  const DriveFault.socket(this.on)
      : status = null,
        dropAfterAccept = false,
        hang = false;

  /// 回應指定的 HTTP 狀態碼（例如 500、401、403、404、410）
  const DriveFault.status(this.on, int this.status)
      : dropAfterAccept = false,
        hang = false;

  /// Drive 已收下這段，但回應在途中遺失（拋出 ClientException）
  const DriveFault.dropAfterAccept(this.on)
      : status = null,
        dropAfterAccept = true,
        hang = false;

  /// 一直不回應（讓上傳端逾時）
  const DriveFault.hang(this.on)
      : status = null,
        dropAfterAccept = false,
        hang = true;

  final DriveReq on;
  final int? status;
  final bool dropAfterAccept;
  final bool hang;
}

class FakeDriveServer {
  FakeDriveServer({this.reportedSizeOverride, this.existingBackups = 0});

  /// 完成時回報的檔案大小（模擬 Drive 回傳的大小與本機不一致）
  final int? reportedSizeOverride;

  /// Drive 上已存在的備份數（供 prune 判斷）
  final int existingBackups;

  /// 依序套用的錯誤；每個只用一次，遇到第一個符合種類的請求時套用
  final faults = <DriveFault>[];

  /// 所有請求種類（依序）
  final log = <DriveReq>[];

  /// 每段上傳的起始位置（依序，含失敗的那一段）
  final chunkStarts = <int>[];

  /// 建立過的工作階段數
  int sessionsCreated = 0;

  /// 建立工作階段時送出的中繼資料與查詢參數
  final startMetadata = <Map<String, dynamic>>[];
  final startQuery = <Map<String, String>>[];

  /// 已完成（建立）的檔案：id → 內容
  final createdFiles = <String, Uint8List>{};

  /// 被刪除的檔案 id
  final deletedIds = <String>[];

  /// 列出備份清單（prune 用）的次數
  int backupListCalls = 0;

  final _sessions = <String, BytesBuilder>{};
  final _sessionTotal = <String, int>{};
  final _sessionFile = <String, Map<String, dynamic>>{};

  late final http.Client client = MockClient(_handle);

  Future<http.Response> _handle(http.Request r) async {
    final kind = _kindOf(r);
    log.add(kind);
    if (kind == DriveReq.chunk) {
      chunkStarts.add(int.parse(
          RegExp(r'bytes (\d+)-').firstMatch(r.headers['content-range']!)!
              .group(1)!));
    }

    final fault = _takeFault(kind);
    if (fault != null) {
      if (fault.hang) {
        await Future<void>.delayed(const Duration(seconds: 2));
        throw const SocketException('hang');
      }
      if (fault.status != null) {
        return http.Response(
            jsonEncode({
              'error': {'code': fault.status, 'message': 'fake error'}
            }),
            fault.status!);
      }
      if (!fault.dropAfterAccept) {
        throw const SocketException('Connection reset by peer');
      }
    }

    final res = _process(kind, r);
    if (fault?.dropAfterAccept == true) {
      throw http.ClientException('Connection closed while receiving data');
    }
    return res;
  }

  DriveReq _kindOf(http.Request r) {
    if (r.method == 'POST') return DriveReq.start;
    if (r.method == 'DELETE') return DriveReq.delete;
    if (r.method == 'GET') return DriveReq.list;
    final range = r.headers['content-range']!;
    return range.startsWith('bytes */') ? DriveReq.query : DriveReq.chunk;
  }

  DriveFault? _takeFault(DriveReq kind) {
    final i = faults.indexWhere((f) => f.on == kind);
    return i < 0 ? null : faults.removeAt(i);
  }

  http.Response _process(DriveReq kind, http.Request r) {
    switch (kind) {
      case DriveReq.start:
        sessionsCreated++;
        final id = 's$sessionsCreated';
        startMetadata.add(jsonDecode(r.body) as Map<String, dynamic>);
        startQuery.add(r.url.queryParameters);
        _sessions[id] = BytesBuilder();
        _sessionTotal[id] =
            int.parse(r.headers['x-upload-content-length']!);
        return http.Response('', 200,
            headers: {'location': 'https://upload.fake/session/$id'});

      case DriveReq.chunk:
        final id = r.url.pathSegments.last;
        final buf = _sessions[id]!;
        final m = RegExp(r'bytes (\d+)-(\d+)/(\d+)')
            .firstMatch(r.headers['content-range']!)!;
        final start = int.parse(m.group(1)!);
        if (start != buf.length) {
          return http.Response('offset mismatch', 400);
        }
        buf.add(r.bodyBytes);
        return _statusOf(id);

      case DriveReq.query:
        return _statusOf(r.url.pathSegments.last);

      case DriveReq.list:
        final q = r.url.queryParameters['q'] ?? '';
        if (q.contains('mimeType')) {
          return _json({
            'files': [
              {'id': 'folder-1'}
            ]
          });
        }
        backupListCalls++;
        return _json({
          'files': [
            for (final e in createdFiles.keys)
              {'id': e, 'createdTime': '2026-12-10T00:00:00.000Z'},
            for (var i = 0; i < existingBackups; i++)
              {'id': 'old$i', 'createdTime': '2026-11-0${i + 1}T00:00:00.000Z'},
          ]
        });

      case DriveReq.delete:
        deletedIds.add(r.url.pathSegments.last);
        createdFiles.remove(r.url.pathSegments.last);
        return http.Response('', 204);
    }
  }

  /// 依收到的位元組回應：未完成 308（Range: bytes=0-N），完成 200（檔案資訊）
  http.Response _statusOf(String id) {
    final received = _sessions[id]!.length;
    final total = _sessionTotal[id]!;
    if (received < total) {
      return http.Response('', 308,
          headers: received == 0 ? {} : {'range': 'bytes=0-${received - 1}'});
    }
    final file = _sessionFile.putIfAbsent(id, () {
      final fileId = 'file-$id';
      createdFiles[fileId] = _sessions[id]!.toBytes();
      return {
        'id': fileId,
        'name': startMetadata[int.parse(id.substring(1)) - 1]['name'],
        'size': '${reportedSizeOverride ?? total}',
        'createdTime': '2026-12-10T12:00:00.000Z',
      };
    });
    return _json(file);
  }

  static http.Response _json(Object body) => http.Response(
      jsonEncode(body), 200,
      headers: {'content-type': 'application/json; charset=utf-8'});
}
