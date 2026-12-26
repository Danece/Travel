import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/utils/photo_path_resolver.dart';
import '../../domain/entities/restore_entities.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 安全還原流程
// ══════════════════════════════════════════════════════════════════════════════
//
// 第一階段 prepare（不動任何正式資料）：
//   1. 下載 ZIP（重試與大小校驗由下載來源負責）
//   2. 解壓到暫存資料夾 restore_tmp/：只接受 travel_mark.db、manifest.json、
//      photos/ 底下的檔案；含 ".."、絕對路徑或落在暫存資料夾外的項目 → 整份拒絕
//   3. 唯讀驗證暫存資料庫：存在、user_version 不比 App 新、integrity_check ok、
//      有 markers 表；讀出 markers / trips 筆數
//   → 回傳 PreparedRestore，由 UI 顯示確認對話框（第 4 步）
//
// 第二階段 apply（使用者確認後；全程持有 DatabaseHelper 維護鎖）：
//   5. 目前資料庫存在 → createSnapshot 建立保險副本（只留最近 3 份），失敗即中止
//   6. 原子替換：關閉 DB → 刪除 -journal/-wal/-shm → 複製成 .new 並校驗大小
//      → rename 取代 → 重新開啟（舊版備份自動遷移）→ 驗證 markers 筆數
//   7. 照片只補缺：同名不覆蓋、不刪除現有照片、目標必須在 photos/ 內
//   8. 第 6 步之後任何失敗 → 關閉 DB、清掉殘留、以保險副本換回並重新開啟
//   9. 統計解析後仍找不到檔案的照片數（只統計，不改資料）
//   10. 不論成功或失敗，清理 restore_tmp/、.new、暫存 ZIP

const _kDbEntryName = 'travel_mark.db';
const _kManifestEntryName = 'manifest.json';
const _kPhotosPrefix = 'photos/';

/// 還原用的下載來源（正式環境為 Google Drive；測試時可換成本機檔案）
abstract interface class BackupDownloadSource {
  /// 把 [fileId] 的備份下載到 [destPath]；需自行處理重試與完整性校驗
  Future<void> download(String fileId, String destPath);
}

/// 測試用的中斷點：在 apply 的各階段之後呼叫 [BackupRestorer.debugHook]
enum RestoreStage {
  afterSafetyCopy,
  afterClose,
  afterReplace,
  afterReopen,
  afterPhotos,
}

class BackupRestorer {
  BackupRestorer({
    required DatabaseHelper database,
    required Future<Directory> Function() temporaryDirectory,
    required Future<Directory> Function() documentsDirectory,
    required BackupDownloadSource downloadSource,
    DateTime Function()? clock,
  })  : _db = database,
        _temporaryDirectory = temporaryDirectory,
        _documentsDirectory = documentsDirectory,
        _downloadSource = downloadSource,
        _clock = clock ?? DateTime.now;

  /// 解壓用的暫存資料夾名稱（位於暫存目錄下）
  static const workDirName = 'restore_tmp';

  /// 保險副本資料夾名稱（位於 App 文件目錄下）
  static const safetyDirName = 'restore_safety';

  /// 保險副本最多保留幾份
  static const maxSafetyCopies = 3;

  static final _safetyFilePattern =
      RegExp(r'^travel_mark_\d{8}_\d{6}_\d{3}\.db$');

  final DatabaseHelper _db;
  final Future<Directory> Function() _temporaryDirectory;
  final Future<Directory> Function() _documentsDirectory;
  final BackupDownloadSource _downloadSource;
  final DateTime Function() _clock;

  /// 僅供測試使用：在 apply 的各階段之後呼叫，可拋出例外以模擬失敗
  @visibleForTesting
  Future<void> Function(RestoreStage stage)? debugHook;

  // ══════════════════════════════════════════════════════════════════════════
  // 第一階段：下載、解壓、驗證
  // ══════════════════════════════════════════════════════════════════════════

  /// 下載並驗證備份，不動任何正式資料。
  /// 失敗時清理暫存並拋出（驗證不通過為 [RestoreRejectedException]）。
  Future<PreparedRestore> prepare(String fileId) async {
    final tempDir = await _temporaryDirectory();
    final workDir = p.join(tempDir.path, workDirName);
    final zipPath = p.join(tempDir.path, 'restore_download_${_stamp()}.zip');

    try {
      // 上次中斷留下的暫存一併清掉，確保只含這次的內容
      final dir = Directory(workDir);
      if (dir.existsSync()) await dir.delete(recursive: true);
      await dir.create(recursive: true);

      // 1. 下載
      await _downloadSource.download(fileId, zipPath);

      // 2. 安全解壓到 restore_tmp/
      final hasManifest = await _extract(zipPath, workDir);

      // 3. 驗證暫存資料庫
      final backup = await _validateBackupDatabase(p.join(workDir, _kDbEntryName));

      final current = await _db.tableCountsIfExists();

      return PreparedRestore(
        backupMarkerCount: backup.markers,
        backupTripCount: backup.trips,
        currentMarkerCount: current?.markers ?? 0,
        currentTripCount: current?.trips ?? 0,
        backupSchemaVersion: backup.version,
        hasManifest: hasManifest,
        workDirPath: workDir,
        zipPath: zipPath,
        settings: hasManifest
            ? await readManifestSettings(p.join(workDir, _kManifestEntryName))
            : const {},
      );
    } catch (_) {
      await _cleanup(workDir: workDir, zipPath: zipPath);
      rethrow;
    }
  }

  /// 讀取 manifest.json 的 settings；檔案損壞或沒有這個欄位時回傳空（不影響還原）
  @visibleForTesting
  static Future<Map<String, Object?>> readManifestSettings(String path) async {
    try {
      final json = jsonDecode(await File(path).readAsString());
      final settings = json is Map ? json['settings'] : null;
      if (settings is Map) {
        return {for (final e in settings.entries) '${e.key}': e.value};
      }
    } catch (_) {
      // manifest 只是附帶資訊，讀不懂就當作沒有設定
    }
    return const {};
  }

  /// 使用者取消：清理暫存，正式資料完全不動
  Future<void> cancel(PreparedRestore prepared) async {
    prepared.consumed = true;
    await _cleanup(workDir: prepared.workDirPath, zipPath: prepared.zipPath);
  }

  /// ZIP 項目名稱是否不安全：
  ///   - 任一路徑片段恰好等於 ".."（路徑穿越）
  ///   - 絕對路徑（/、\ 開頭，或 C: 這類磁碟代號）
  /// 反斜線視同分隔符。"a..jpg" 這類檔名中含連續句點的合法名稱不算不安全。
  /// 「解析後落在目標資料夾之外」由呼叫端以 p.isWithin 另外檢查。
  @visibleForTesting
  static bool isUnsafeEntryName(String name) {
    final n = name.replaceAll('\\', '/');
    if (n.startsWith('/') || RegExp(r'^[A-Za-z]:').hasMatch(n)) return true;
    return n.split('/').any((segment) => segment == '..');
  }

  /// 只接受 travel_mark.db、manifest.json、photos/ 底下的檔案
  static bool _isAcceptedEntry(String name) =>
      name == _kDbEntryName ||
      name == _kManifestEntryName ||
      (name.startsWith(_kPhotosPrefix) && name.length > _kPhotosPrefix.length);

  /// 解壓到 [workDir]，回傳是否含 manifest.json。
  /// 先檢查所有項目，有任何不安全路徑就整份拒絕，此時尚未寫入任何檔案。
  Future<bool> _extract(String zipPath, String workDir) async {
    final input = InputFileStream(zipPath);
    try {
      final archive = ZipDecoder().decodeBuffer(input);

      final accepted = <(ArchiveFile, String)>[];
      for (final entry in archive) {
        if (isUnsafeEntryName(entry.name)) {
          throw RestoreRejectedException(
              RestoreRejectReason.unsafePath, entry.name);
        }
        if (!entry.isFile || !_isAcceptedEntry(entry.name)) continue;

        final dest = p.normalize(p.join(workDir, entry.name));
        if (!p.isWithin(workDir, dest)) {
          throw RestoreRejectedException(
              RestoreRejectReason.unsafePath, entry.name);
        }
        accepted.add((entry, dest));
      }

      for (final (entry, dest) in accepted) {
        await Directory(p.dirname(dest)).create(recursive: true);
        await File(dest)
            .writeAsBytes(entry.content as List<int>, flush: true);
      }
      return accepted.any((e) => e.$1.name == _kManifestEntryName);
    } finally {
      await input.close();
    }
  }

  /// 唯讀驗證備份資料庫，回傳 user_version 與 markers / trips 筆數
  Future<({int version, int markers, int trips})> _validateBackupDatabase(
      String path) async {
    if (!File(path).existsSync()) {
      throw const RestoreRejectedException(RestoreRejectReason.databaseMissing);
    }

    Database? backup;
    try {
      backup = await _db.factory.openDatabase(
        path,
        options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
      );

      // 以資料庫本身的版本為準（舊備份沒有 manifest）
      final version = await backup.getVersion();
      if (version > DatabaseHelper.currentSchemaVersion) {
        throw RestoreRejectedException(
            RestoreRejectReason.newerVersion, 'user_version=$version');
      }

      final integrity = (await backup.rawQuery('PRAGMA integrity_check'))
          .map((r) => '${r.values.first}')
          .toList();
      if (integrity.length != 1 || integrity.single != 'ok') {
        throw RestoreRejectedException(
            RestoreRejectReason.integrityFailed, integrity.join('; '));
      }

      final tables = (await backup.rawQuery(
              "SELECT name FROM sqlite_master WHERE type = 'table'"))
          .map((r) => r['name'] as String)
          .toSet();
      if (!tables.contains('markers')) {
        throw const RestoreRejectedException(
            RestoreRejectReason.notTravelMarkBackup);
      }

      Future<int> count(String table) async => tables.contains(table)
          ? (await backup!.rawQuery('SELECT COUNT(*) AS c FROM $table'))
              .first['c']! as int
          : 0;

      return (
        version: version,
        markers: await count('markers'),
        trips: await count('trips'),
      );
    } on RestoreRejectedException {
      rethrow;
    } catch (e) {
      // 無法以 SQLite 開啟或讀取（例如檔案不是資料庫）→ 視為損毀
      throw RestoreRejectedException(RestoreRejectReason.integrityFailed, '$e');
    } finally {
      await backup?.close();
    }
  }

  // ══════════════════════════════════════════════════════════════════════════
  // 第二階段：保險副本、原子替換、照片補缺、失敗回復
  // ══════════════════════════════════════════════════════════════════════════

  /// 使用者確認後執行還原。成功或失敗都會清理暫存。
  Future<RestoreResult> apply(PreparedRestore prepared) async {
    if (prepared.consumed) {
      throw StateError('此還原已執行或已取消，請重新下載備份');
    }
    prepared.consumed = true;

    final dbPath = await _db.getDatabasePath();
    final newPath = '$dbPath.new';
    try {
      // 全程持有維護鎖：其他地方在替換期間無法開啟資料庫
      return await _db.runExclusive(
          () => _applyExclusive(prepared, dbPath, newPath));
    } finally {
      await _cleanup(
        workDir: prepared.workDirPath,
        zipPath: prepared.zipPath,
        newPath: newPath,
      );
    }
  }

  Future<RestoreResult> _applyExclusive(
      PreparedRestore prepared, String dbPath, String newPath) async {
    final docsDir = (await _documentsDirectory()).path;
    final photosDir = p.join(docsDir, 'photos');
    final stagedDb = p.join(prepared.workDirPath, _kDbEntryName);

    // 暫存資料庫必須還在（例如 App 重啟後就不在了），在動到任何東西前檢查
    if (!File(stagedDb).existsSync()) {
      throw StateError('還原暫存檔已不存在，請重新下載備份');
    }

    // 5. 保險副本：失敗直接拋出，此時尚未變更任何正式資料
    String? safetyPath;
    if (await _db.databaseFileExists()) {
      safetyPath = await _createSafetyCopy(docsDir);
    }
    await _hook(RestoreStage.afterSafetyCopy);

    // 還原前就已存在的 .pre_v4.bak / .pre_v5.bak 不可在回復時刪掉；
    // 還原過程中（重新開啟舊版備份時）才產生的，回復時要一併移除
    final newBakSuffixes = [
      for (final suffix in const [kPreV4BackupSuffix, kPreV5BackupSuffix])
        if (!File('$dbPath$suffix').existsSync()) suffix,
    ];
    final addedPhotos = <String>[];

    try {
      // 6a. 關閉資料庫
      await _db.closeDatabase();

      // 6b. 刪除正式位置旁的 -journal / -wal / -shm，避免殘留日誌套用到新檔
      await _deleteSidecars(dbPath);
      await _hook(RestoreStage.afterClose);

      // 6c. 複製成同資料夾的 .new、校驗大小，再 rename 取代（不直接覆寫正式檔）
      await _copyVerified(stagedDb, newPath);
      await File(newPath).rename(dbPath);
      await _hook(RestoreStage.afterReplace);

      // 6d. 重新開啟（舊版備份會觸發 onUpgrade，並沿用 v4 遷移前保護）
      final db = await _db.database;
      await _hook(RestoreStage.afterReopen);

      // 6e. 驗證可讀且筆數一致
      final restoredCount = (await db
              .rawQuery('SELECT COUNT(*) AS c FROM markers'))
          .first['c']! as int;
      if (restoredCount != prepared.backupMarkerCount) {
        throw StateError(
          '還原後標記筆數不符：預期 ${prepared.backupMarkerCount}，'
          '實際 $restoredCount',
        );
      }

      // 7. 照片只補缺
      await _copyMissingPhotos(prepared.workDirPath, photosDir, addedPhotos);
      await _hook(RestoreStage.afterPhotos);

      // 9. 統計仍找不到的照片（只讀）
      final missingPhotos = await _countMissingPhotos(db);

      return RestoreResult(
        restoredMarkerCount: restoredCount,
        missingPhotoCount: missingPhotos,
        safetyCopyPath: safetyPath,
        // 舊版備份重新開啟時若觸發 v5 國家遷移並改動資料，還原後的資料已與備份不同
        upgradeChangedData: _db.lastCountryMigration?.hasChanges ?? false,
      );
    } catch (error) {
      // 8. 失敗回復
      final rollbackError = await _rollback(
        dbPath: dbPath,
        newPath: newPath,
        safetyPath: safetyPath,
        addedPhotos: addedPhotos,
        removeBakSuffixes: newBakSuffixes,
      );
      throw RestoreFailedException(
        cause: error,
        rolledBack: safetyPath != null && rollbackError == null,
        rollbackError: rollbackError,
      );
    }
  }

  /// 以 createSnapshot 建立 restore_safety/travel_mark_{時間戳}.db，只保留最近 3 份
  Future<String> _createSafetyCopy(String docsDir) async {
    final dir = Directory(p.join(docsDir, safetyDirName));
    await dir.create(recursive: true);
    final path = p.join(dir.path, 'travel_mark_${_stamp()}.db');

    await _db.createSnapshot(path);

    // 依檔名（時間戳）由新到舊，刪除第 4 份以後的舊副本
    final copies = dir
        .listSync()
        .whereType<File>()
        .where((f) => _safetyFilePattern.hasMatch(p.basename(f.path)))
        .toList()
      ..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
    for (final old in copies.skip(maxSafetyCopies)) {
      await DatabaseHelper.deleteSnapshot(old.path);
    }
    return path;
  }

  /// 第 6 步之後失敗時回復；回傳回復過程本身的錯誤（成功為 null）
  Future<Object?> _rollback({
    required String dbPath,
    required String newPath,
    required String? safetyPath,
    required List<String> addedPhotos,
    required List<String> removeBakSuffixes,
  }) async {
    try {
      await _db.closeDatabase();
      await _deleteSidecars(dbPath);
      await _deleteIfExists(newPath);

      // 移除這次還原新增的照片（還原前就有的照片從未被動過）
      for (final photo in addedPhotos.reversed) {
        await _deleteIfExists(photo);
      }

      // 還原過程中才產生的遷移前備份（.pre_v4.bak / .pre_v5.bak）
      for (final bak in removeBakSuffixes) {
        for (final side in const ['', '-journal', '-wal']) {
          await _deleteIfExists('$dbPath$side$bak');
        }
      }

      if (safetyPath != null) {
        // 用保險副本換回（同樣經 .new + rename），再重新開啟
        await _copyVerified(safetyPath, newPath);
        await File(newPath).rename(dbPath);
        await _db.database;
      } else {
        // 全新安裝：沒有可換回的資料，刪除未完成的資料庫
        await _deleteIfExists(dbPath);
      }
      return null;
    } catch (e) {
      return e;
    }
  }

  /// 照片只補缺：目標已有同名檔案（或資料夾）就跳過；目標必須位於 photos/ 內
  Future<void> _copyMissingPhotos(
      String workDir, String photosDir, List<String> added) async {
    final source = Directory(p.join(workDir, 'photos'));
    if (!source.existsSync()) return;

    final files = source.listSync(recursive: true).whereType<File>().toList()
      ..sort((a, b) => a.path.compareTo(b.path));

    for (final file in files) {
      final relative = p.relative(file.path, from: source.path);
      final target = p.normalize(p.join(photosDir, relative));
      if (!p.isWithin(photosDir, target)) {
        throw RestoreRejectedException(
            RestoreRejectReason.unsafePath, relative);
      }
      if (FileSystemEntity.typeSync(target) !=
          FileSystemEntityType.notFound) {
        continue; // 不覆蓋現有照片
      }
      await Directory(p.dirname(target)).create(recursive: true);
      added.add(target); // 先記錄，複製到一半失敗也能在回復時刪掉
      await file.copy(target);
    }
  }

  /// 標記引用的照片中，經 PhotoPathResolver 解析後仍不存在的張數
  Future<int> _countMissingPhotos(Database db) async {
    final rows = await db.query('markers', columns: ['photo_paths']);
    var missing = 0;
    for (final row in rows) {
      final raw = row['photo_paths'];
      if (raw is! String) continue;
      try {
        for (final path in (jsonDecode(raw) as List).whereType<String>()) {
          if (!PhotoPathResolver.exists(path)) missing++;
        }
      } on FormatException {
        // 格式異常的資料不在統計範圍內
      }
    }
    return missing;
  }

  // ── 檔案工具 ──────────────────────────────────────────────────────────────

  /// 串流複製 [src] → [dest]，並校驗大小一致
  static Future<void> _copyVerified(String src, String dest) async {
    await _deleteIfExists(dest);
    await File(dest).parent.create(recursive: true);
    final sink = File(dest).openWrite();
    try {
      await sink.addStream(File(src).openRead());
      await sink.flush();
    } finally {
      await sink.close();
    }
    final expected = await File(src).length();
    final actual = await File(dest).length();
    if (expected != actual) {
      await _deleteIfExists(dest);
      throw FileSystemException('複製後大小不符：預期 $expected，實際 $actual', dest);
    }
  }

  static Future<void> _deleteSidecars(String dbPath) async {
    for (final suffix in const ['-journal', '-wal', '-shm']) {
      await _deleteIfExists('$dbPath$suffix');
    }
  }

  static Future<void> _deleteIfExists(String path) async {
    final file = File(path);
    if (await file.exists()) await file.delete();
  }

  /// 清理暫存；採盡力而為，不讓清理錯誤蓋掉原本的結果或錯誤
  static Future<void> _cleanup({
    required String workDir,
    required String zipPath,
    String? newPath,
  }) async {
    Future<void> quietly(Future<void> Function() action) async {
      try {
        await action();
      } catch (_) {}
    }

    await quietly(() async {
      final dir = Directory(workDir);
      if (dir.existsSync()) await dir.delete(recursive: true);
    });
    await quietly(() => _deleteIfExists(zipPath));
    if (newPath != null) await quietly(() => _deleteIfExists(newPath));
  }

  Future<void> _hook(RestoreStage stage) async => debugHook?.call(stage);

  /// 例：20261129_191500_123
  String _stamp() {
    final t = _clock();
    String two(int v) => v.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}_'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}_'
        '${t.millisecond.toString().padLeft(3, '0')}';
  }
}
