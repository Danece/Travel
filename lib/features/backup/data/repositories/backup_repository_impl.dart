import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http show Client;
import 'package:http/http.dart' show ClientException;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/preferences_service.dart';
import '../../../map/domain/map_marker_style.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/services/google_auth_service.dart';
import '../../domain/backup_progress.dart';
import '../../domain/backup_retention.dart';
import '../../domain/entities/backup_file_entity.dart';
import '../../domain/entities/restore_entities.dart';
import '../restore/backup_restorer.dart';
import '../upload/drive_resumable_uploader.dart';

export '../restore/backup_restorer.dart' show BackupDownloadSource;
import '../../domain/repositories/backup_repository.dart';

const _driveFolderName = 'TravelMark';
const _folderMime = 'application/vnd.google-apps.folder';
const _fileFields = 'id,name,size,createdTime';
const _maxBackups = 5;
const _kDbEntryName = 'travel_mark.db';
const _kManifestEntryName = 'manifest.json';
const _maxDownloadRetries = 3;

/// ZIP 中不可出現的資料夾（任一層路徑符合即排除）
const _kExcludedDirNames = {'restore_safety', 'restore_tmp'};

/// ZIP 中不可出現的檔名結尾
const _kExcludedFileSuffixes = ['.bak', '-journal', '-wal', '-shm'];

// ── 建立備份時的上傳目標 ──────────────────────────────────────────────────────
//
// 把「建立備份」用到的 Drive 操作抽成介面，正式環境走 Google Drive，
// 測試時可以換成假的實作來確認「驗證失敗時不會上傳」。
// 還原 / 清單 / 刪除仍直接使用 Drive，不經過這個介面。

abstract interface class BackupUploadTarget {
  /// 確認登入並取得（或建立）備份資料夾，回傳資料夾 id
  Future<String> prepareFolder();

  /// 上傳 ZIP，回傳 Drive 上的檔案資訊。
  /// [onProgress] 回報已上傳位元組；[isCancelled] 為 true 時應拋出
  /// [BackupCancelledException]，且不得在 Drive 留下不完整的檔案。
  Future<BackupFileEntity> upload(
    String folderId,
    String zipPath,
    String fileName, {
    void Function(int sent, int total)? onProgress,
    bool Function()? isCancelled,
  });

  /// 只保留最近幾份備份，刪除其餘舊檔
  Future<void> pruneOldBackups(String folderId);
}

class BackupRepositoryImpl implements BackupRepository {
  /// 所有參數都可省略，省略時為正式環境（Google Drive、平台預設目錄）。
  /// 測試時可注入暫存資料夾、假的上傳目標與下載來源。
  BackupRepositoryImpl({
    DatabaseHelper? databaseHelper,
    BackupUploadTarget Function()? uploadTargetFactory,
    BackupDownloadSource Function()? downloadSourceFactory,
    Future<Directory> Function()? temporaryDirectory,
    Future<Directory> Function()? documentsDirectory,
    Future<Directory> Function()? downloadsDirectory,
    Future<String> Function()? appVersion,
    Future<Map<String, Object?>> Function()? backupSettings,
  })  : _db = databaseHelper ?? DatabaseHelper.instance,
        _uploadTargetFactory = uploadTargetFactory,
        _downloadSourceFactory = downloadSourceFactory,
        _temporaryDirectory = temporaryDirectory ?? getTemporaryDirectory,
        _documentsDirectory =
            documentsDirectory ?? getApplicationDocumentsDirectory,
        _downloadsDirectory = downloadsDirectory ?? _defaultDownloadsDirectory,
        _appVersion = appVersion ?? _defaultAppVersion,
        _backupSettings = backupSettings ?? _defaultBackupSettings;

  final DatabaseHelper _db;
  final BackupUploadTarget Function()? _uploadTargetFactory;
  final BackupDownloadSource Function()? _downloadSourceFactory;
  final Future<Directory> Function() _temporaryDirectory;
  final Future<Directory> Function() _documentsDirectory;
  final Future<Directory> Function() _downloadsDirectory;
  final Future<String> Function() _appVersion;

  /// 要一起備份的 App 設定（寫入 manifest.json 的 settings）
  final Future<Map<String, Object?>> Function() _backupSettings;

  /// 正式環境：目前只有地圖標記樣式；缺值或讀不到設定時寫入 standard
  /// （設定讀取失敗不可讓整份備份失敗）
  static Future<Map<String, Object?>> _defaultBackupSettings() async {
    String? style;
    try {
      style = await PreferencesService.instance.getMapMarkerStyle();
    } catch (_) {
      style = null;
    }
    return {
      kBackupSettingMapMarkerStyle: MapMarkerStyle.fromStorage(style).storageKey,
    };
  }

  /// 原本的 Downloads 規則：取不到 Downloads 時退回 App 文件資料夾
  static Future<Directory> _defaultDownloadsDirectory() async =>
      (await getDownloadsDirectory()) ??
      await getApplicationDocumentsDirectory();

  /// 例：'1.5.1+16'
  static Future<String> _defaultAppVersion() async {
    final info = await PackageInfo.fromPlatform();
    return '${info.version}+${info.buildNumber}';
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 建立備份
  // ══════════════════════════════════════════════════════════════════════════

  /// 流程：
  ///   1. 建立一致性快照並驗證（失敗即中止：不產生 ZIP、不上傳）
  ///   2. 使用 ZipFileEncoder 逐檔壓縮快照、manifest.json、照片至暫存 ZIP
  ///      （不把所有照片載入記憶體）；結束後刪除暫存快照
  ///   3. 複製暫存 ZIP 到本機 Downloads
  ///   4. 從暫存 ZIP 分段續傳至 Drive（不把整個 ZIP 載入記憶體；
  ///      網路類錯誤自動重試，見 DriveResumableUploader）
  ///   5. 上傳成功後才刪除超過 _maxBackups 的舊備份
  ///   6. 清理暫存 ZIP
  ///
  /// [onProgress] 依「打包 → 上傳 → 驗證」回報進度。
  /// [cancelToken] 在打包、上傳期間可取消：拋出 [BackupCancelledException]，
  /// 並刪除暫存 ZIP 與 Downloads 副本；Drive 上不會有新檔案、舊備份不動。
  /// 進入驗證（第 5 步）後新備份已完整上傳，不再檢查取消。
  @override
  Future<BackupFileEntity> createBackup({
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    // 0. 資料庫不存在就中止：不建立空資料庫、不連 Drive、不上傳、不清理舊備份
    if (!await _db.databaseFileExists()) {
      throw const DatabaseMissingException();
    }

    // 先確認登入與資料夾（與原本順序相同：未登入時在做任何本機工作前就失敗）
    final target = _uploadTargetFactory?.call() ?? DriveUploadTarget(this);
    final folderId = await target.prepareFolder();

    final now = DateTime.now();
    final stamp =
        '${now.year}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}'
        '_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    final fileName = 'backup_$stamp.zip';

    // 1–2. 快照 + 逐檔壓縮到暫存 ZIP；快照驗證失敗會直接拋出，不會產生 ZIP
    cancelToken?.throwIfCancelled();
    final tempZipPath = await _buildZipFile(fileName,
        onProgress: onProgress, cancelToken: cancelToken);

    String? localPath;
    try {
      // 3. 複製到本機 Downloads
      cancelToken?.throwIfCancelled();
      localPath = await _copyToDownloads(tempZipPath, fileName);

      // 4. 從暫存 ZIP 分段續傳至 Drive；失敗時直接拋出，
      //    不執行第 5 步（不清理舊備份），Downloads 副本保留
      cancelToken?.throwIfCancelled();
      onProgress?.call(const BackupProgress(BackupStep.upload));
      final entity = await target.upload(
        folderId,
        tempZipPath,
        fileName,
        onProgress: onProgress == null
            ? null
            : (sent, total) => onProgress(
                BackupProgress(BackupStep.upload, done: sent, total: total)),
        isCancelled: () => cancelToken?.isCancelled ?? false,
      );

      // 5. 保留最近 _maxBackups 份，刪除其餘舊檔（新備份已完整，不再取消）
      onProgress?.call(const BackupProgress(BackupStep.verify));
      await target.pruneOldBackups(folderId);

      return entity.copyWith(localPath: localPath);
    } on BackupCancelledException {
      // 使用者取消：本機 Downloads 副本也一併刪除，不留下半成品
      if (localPath != null) {
        final copy = File(localPath);
        if (copy.existsSync()) await copy.delete();
      }
      rethrow;
    } finally {
      // 6. 清理暫存 ZIP（成功或失敗皆執行）
      final tmp = File(tempZipPath);
      if (tmp.existsSync()) await tmp.delete();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 還原備份
  // ══════════════════════════════════════════════════════════════════════════

  // 詳細流程見 BackupRestorer。這裡只負責組好相依項目：
  // 資料庫、暫存目錄、文件目錄（photos/、restore_safety/）、下載來源。

  BackupRestorer _restorer() => BackupRestorer(
        database: _db,
        temporaryDirectory: _temporaryDirectory,
        documentsDirectory: _documentsDirectory,
        downloadSource:
            _downloadSourceFactory?.call() ?? _DriveDownloadSource(this),
      );

  /// 下載、解壓、驗證；不動正式資料。回傳的結果交給 UI 顯示確認對話框
  @override
  Future<PreparedRestore> prepareRestore(String fileId) =>
      _restorer().prepare(fileId);

  /// 使用者確認後執行還原（含保險副本與失敗回復）
  @override
  Future<RestoreResult> applyRestore(PreparedRestore prepared) =>
      _restorer().apply(prepared);

  /// 使用者取消：清理暫存，資料不動
  @override
  Future<void> cancelRestore(PreparedRestore prepared) =>
      _restorer().cancel(prepared);

  /// 下載 Drive 檔案至本機路徑，失敗時最多重試 [_maxDownloadRetries] 次。
  /// 每先向 Metadata API 取得精確檔案大小，下載後逐次驗證是否完整。
  Future<void> _downloadWithRetry(
    drive.DriveApi api,
    String fileId,
    String destPath,
  ) async {
    // 預先取得 Drive 上的檔案大小（比 Content-Length 更可靠）
    final meta = await api.files.get(fileId, $fields: 'size') as drive.File;
    final expectedBytes = int.tryParse(meta.size ?? '');

    Object? lastError;

    for (var attempt = 0; attempt < _maxDownloadRetries; attempt++) {
      if (attempt > 0) {
        await Future.delayed(Duration(seconds: 2 * attempt));
      }

      try {
        final response = await api.files.get(
          fileId,
          downloadOptions: drive.DownloadOptions.fullMedia,
        ) as drive.Media;

        final sink = File(destPath).openWrite();
        try {
          await response.stream.pipe(sink);
        } catch (e) {
          await sink.close();
          rethrow;
        }

        // 用 metadata size 驗證（response.length 可能為 null）
        final knownSize = expectedBytes ?? response.length;
        if (knownSize != null) {
          final actualSize = await File(destPath).length();
          if (actualSize != knownSize) {
            throw ClientException(
              'Incomplete download: got $actualSize of $knownSize bytes',
            );
          }
        }

        return; // 下載成功
      } on ClientException catch (e) {
        lastError = e;
      } on SocketException catch (e) {
        lastError = e;
      }
    }

    throw lastError!;
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 取得備份清單
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Future<List<BackupFileEntity>> getBackupList() async {
    final api = await _getDriveApi();
    final folderId = await _getOrCreateFolder(api);

    final result = await api.files.list(
      q: "'$folderId' in parents and trashed = false",
      orderBy: 'createdTime desc',
      spaces: 'drive',
      $fields: 'files($_fileFields)',
    );

    return (result.files ?? []).map(_toEntity).toList();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 刪除備份
  // ══════════════════════════════════════════════════════════════════════════

  @override
  Future<void> deleteBackup(String fileId) async {
    final api = await _getDriveApi();
    await api.files.delete(fileId);
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 私有輔助方法
  // ══════════════════════════════════════════════════════════════════════════

  /// 已加上 OAuth 標頭的 http.Client；未登入時拋出與原本相同的錯誤
  static Future<http.Client> _getAuthClient() async {
    final client = await GoogleAuthService.instance.getAuthenticatedClient();
    if (client == null) throw const LocalFailure('請先登入 Google 帳號後再進行備份');
    return client;
  }

  Future<drive.DriveApi> _getDriveApi() async =>
      drive.DriveApi(await _getAuthClient());

  Future<String> _getOrCreateFolder(drive.DriveApi api) async {
    final q =
        'name = \'$_driveFolderName\' '
        'and mimeType = \'$_folderMime\' '
        'and trashed = false';

    final result = await api.files.list(
      q: q,
      spaces: 'drive',
      $fields: 'files(id)',
    );

    if (result.files?.isNotEmpty == true) return result.files!.first.id!;

    final folder = drive.File()
      ..name = _driveFolderName
      ..mimeType = _folderMime;
    final created = await api.files.create(folder, $fields: 'id');
    return created.id!;
  }

  /// 建立快照後，以 ZipFileEncoder 逐檔壓縮到暫存目錄，記憶體只需容納單一檔案。
  ///
  /// ZIP 內容只有：
  ///   travel_mark.db  ← 驗證過的快照（檔名與舊格式相同，舊版 App 也能還原）
  ///   manifest.json   ← schema / App 版本、建立時間、journal 模式、各表筆數
  ///   photos/...      ← 照片（排除 *.bak、*-journal、*-wal、*-shm、
  ///                      restore_safety/、restore_tmp/）
  ///
  /// 快照驗證失敗時直接拋出，此時尚未建立 ZIP。
  /// 暫存快照不論成功或失敗都會刪除；ZIP 寫到一半失敗時也會刪除殘檔。
  Future<String> _buildZipFile(
    String fileName, {
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    final tempDir = await _temporaryDirectory();
    final zipPath = p.join(tempDir.path, fileName);
    final snapshotPath = p.join(
      tempDir.path,
      '${p.basenameWithoutExtension(fileName)}_snapshot.db',
    );

    try {
      // 一致性快照（含 integrity_check 與筆數驗證）
      final snapshot = await _db.createSnapshot(snapshotPath);
      final manifestBytes = utf8.encode(
        const JsonEncoder.withIndent('  ')
            .convert(await _buildManifest(snapshot)),
      );

      final encoder = ZipFileEncoder()..create(zipPath);
      var completed = false;
      try {
        await encoder.addFile(File(snapshot.path), _kDbEntryName);
        encoder.addArchiveFile(
          ArchiveFile(_kManifestEntryName, manifestBytes.length, manifestBytes),
        );
        await _addPhotos(encoder,
            onProgress: onProgress, cancelToken: cancelToken);
        completed = true;
      } finally {
        await encoder.close();
        if (!completed) {
          final partial = File(zipPath);
          if (partial.existsSync()) await partial.delete();
        }
      }
      return zipPath;
    } finally {
      // 暫存快照用完即刪（成功或失敗皆執行）
      await DatabaseHelper.deleteSnapshot(snapshotPath);
    }
  }

  /// manifest.json 內容；舊表不存在時筆數為 0（由快照計數保證）
  Future<Map<String, Object?>> _buildManifest(DatabaseSnapshot snapshot) async =>
      {
        'schemaVersion': snapshot.schemaVersion,
        'appVersion': await _appVersion(),
        'createdAt': DateTime.now().toUtc().toIso8601String(),
        'journalMode': snapshot.journalMode,
        'counts': snapshot.counts.toJson(),
        // 1.9.0：App 設定（地圖標記樣式）；舊版備份沒有這個欄位
        'settings': await _backupSettings(),
      };

  /// 逐檔加入 photos/ 底下的檔案；ZIP 內一律使用 '/' 分隔，
  /// 讓還原流程的 'photos/' 前綴判斷在任何平台建立的備份都成立
  ///
  /// 每加入一張回報「打包」進度（done/total = 照片張數），並在每張之前檢查取消。
  Future<void> _addPhotos(
    ZipFileEncoder encoder, {
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    final docsDir = await _documentsDirectory();
    final photosDir = Directory(p.join(docsDir.path, 'photos'));
    if (!photosDir.existsSync()) {
      onProgress?.call(const BackupProgress(BackupStep.pack, done: 1, total: 1));
      return;
    }

    final files = photosDir.listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    // 先排除不備份的檔案，張數才會與實際加入的一致
    final entries = [
      for (final file in files)
        (
          file: file,
          name: p.split(p.relative(file.path, from: docsDir.path)).join('/'),
        ),
    ].where((e) => !_isExcludedFromBackup(e.name)).toList();

    final total = entries.length;
    onProgress?.call(BackupProgress(BackupStep.pack, done: 0, total: total));
    for (var i = 0; i < total; i++) {
      cancelToken?.throwIfCancelled();
      await encoder.addFile(entries[i].file, entries[i].name);
      onProgress
          ?.call(BackupProgress(BackupStep.pack, done: i + 1, total: total));
    }
  }

  /// 是否為不應進入備份的檔案（暫存、安全備份、SQLite 輔助檔）
  static bool _isExcludedFromBackup(String entryName) {
    final segments = entryName.split('/');
    if (segments.any(_kExcludedDirNames.contains)) return true;
    final name = segments.last;
    return _kExcludedFileSuffixes.any(name.endsWith);
  }

  /// 複製暫存 ZIP 到本機 Downloads，回傳目標路徑
  Future<String> _copyToDownloads(String srcPath, String fileName) async {
    final dir = await _downloadsDirectory();
    if (!dir.existsSync()) await dir.create(recursive: true);
    final destPath = p.join(dir.path, fileName);
    await File(srcPath).copy(destPath);
    return destPath;
  }

  /// 從本機 ZIP 檔分段續傳至 Drive（每次只讀一段，不需將整個檔案載入記憶體）。
  /// 中繼資料（檔名、資料夾）與回傳欄位都與原本的 files.create 相同；
  /// 內容類型沿用原本 Media 的預設值 application/octet-stream。
  Future<BackupFileEntity> _uploadFromFile(
    DriveResumableUploader uploader,
    String folderId,
    String zipPath,
    String fileName, {
    void Function(int sent, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final metadata = drive.File()
      ..name = fileName
      ..parents = [folderId];

    final created = await uploader.upload(
      filePath: zipPath,
      metadata: metadata,
      fields: _fileFields,
      contentType: 'application/octet-stream',
      onProgress: onProgress,
      isCancelled: isCancelled,
    );

    return _toEntity(created);
  }

  /// 只保留最近 [_maxBackups] 份；要刪哪些由純函式 [selectBackupsToPrune] 決定。
  /// Drive 呼叫與原本相同（同一個查詢條件與排序、逐一刪除），
  /// 只多取 createdTime 讓純函式自行依時間排序。
  Future<void> _pruneOldBackups(drive.DriveApi api, String folderId) async {
    final result = await api.files.list(
      q: "'$folderId' in parents and trashed = false",
      orderBy: 'createdTime desc',
      spaces: 'drive',
      $fields: 'files(id,createdTime)',
    );

    final records = [
      for (final f in result.files ?? const <drive.File>[])
        if (f.id != null) (id: f.id!, createdTime: f.createdTime),
    ];

    for (final id in selectBackupsToPrune(records, keep: _maxBackups)) {
      await api.files.delete(id);
    }
  }

  BackupFileEntity _toEntity(drive.File file) => BackupFileEntity(
        id: file.id ?? '',
        name: file.name ?? '',
        sizeBytes: int.tryParse(file.size ?? ''),
        createdTime: file.createdTime ?? DateTime.now(),
      );
}

// ── 正式環境的上傳目標：Google Drive ──────────────────────────────────────────
//
// 資料夾查詢與舊備份清理沿用 BackupRepositoryImpl 原本的 Drive 輔助方法，行為不變；
// 上傳改用 DriveResumableUploader（可續傳 + 重試）。
// 同一次備份只取得一次已授權的 http.Client，DriveApi 與上傳共用。
// 測試可注入 [authClient]（假的 Drive 伺服器）與 [uploader]（例如不等待的重試）。

class DriveUploadTarget implements BackupUploadTarget {
  DriveUploadTarget(
    this._repo, {
    Future<http.Client> Function()? authClient,
    DriveResumableUploader Function(http.Client client)? uploader,
  })  : _authClient = authClient ?? BackupRepositoryImpl._getAuthClient,
        _uploaderFactory = uploader ?? DriveResumableUploader.new;

  final BackupRepositoryImpl _repo;
  final Future<http.Client> Function() _authClient;
  final DriveResumableUploader Function(http.Client) _uploaderFactory;
  http.Client? _client;
  drive.DriveApi? _api;

  Future<http.Client> get _httpClient async => _client ??= await _authClient();

  Future<drive.DriveApi> get _driveApi async =>
      _api ??= drive.DriveApi(await _httpClient);

  @override
  Future<String> prepareFolder() async =>
      _repo._getOrCreateFolder(await _driveApi);

  @override
  Future<BackupFileEntity> upload(
    String folderId,
    String zipPath,
    String fileName, {
    void Function(int sent, int total)? onProgress,
    bool Function()? isCancelled,
  }) async =>
      _repo._uploadFromFile(
        _uploaderFactory(await _httpClient),
        folderId,
        zipPath,
        fileName,
        onProgress: onProgress,
        isCancelled: isCancelled,
      );

  @override
  Future<void> pruneOldBackups(String folderId) async =>
      _repo._pruneOldBackups(await _driveApi, folderId);
}

// ── 正式環境的還原下載來源：Google Drive ──────────────────────────────────────
//
// 沿用原本的 _downloadWithRetry（最多重試 3 次、以 metadata 大小校驗完整性）。

class _DriveDownloadSource implements BackupDownloadSource {
  _DriveDownloadSource(this._repo);

  final BackupRepositoryImpl _repo;

  @override
  Future<void> download(String fileId, String destPath) async =>
      _repo._downloadWithRetry(await _repo._getDriveApi(), fileId, destPath);
}
