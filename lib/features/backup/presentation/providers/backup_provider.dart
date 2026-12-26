import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/google_auth_service.dart';
import '../../../../core/services/preferences_service.dart';
import '../../../map/domain/map_marker_style.dart';
import '../../../map/presentation/providers/map_marker_style_provider.dart';
import '../../../marker/presentation/providers/marker_provider.dart';
import '../../../trip/presentation/providers/trip_provider.dart';
import '../../data/repositories/backup_repository_impl.dart';
import '../../domain/backup_guards.dart';
import '../../domain/backup_progress.dart';
import '../../domain/entities/backup_file_entity.dart';
import '../../domain/entities/restore_entities.dart';
import '../../domain/repositories/backup_repository.dart';
import '../../domain/usecases/create_backup.dart';
import '../../domain/usecases/delete_backup.dart';
import '../../domain/usecases/get_backup_list.dart';
import '../../domain/usecases/restore_backup.dart';

part 'backup_provider.g.dart';

/// 建立備份的結果：成功時 [entity] 有值，失敗時 [error] 有值
typedef BackupOutcome = ({BackupFileEntity? entity, Object? error});

/// 執行備份；只有成功時才記錄「上次備份時間」並清除「尚未備份」旗標。
/// 失敗時（例如上傳重試用完）兩者都不動，未備份旗標維持原值，例外原樣拋出。
Future<BackupFileEntity> createBackupAndRecord(
  BackupRepository repository, {
  PreferencesService? preferences,
  DateTime Function()? now,
  BackupProgressCallback? onProgress,
  BackupCancelToken? cancelToken,
}) async {
  final entity = await CreateBackup(repository)
      .call(onProgress: onProgress, cancelToken: cancelToken);
  final prefs = preferences ?? PreferencesService.instance;
  await prefs.setLastBackupAt((now ?? DateTime.now)());
  await prefs.setHasUnbackedChanges(false);
  return entity;
}

/// 還原第一階段的結果：成功時 [prepared] 有值，失敗時 [error] 有值
typedef PrepareRestoreOutcome = ({PreparedRestore? prepared, Object? error});

/// 還原第二階段的結果：成功時 [result] 有值，失敗時 [error] 有值
typedef ApplyRestoreOutcome = ({RestoreResult? result, Object? error});

/// 備份資料來源（正式環境為 BackupRepositoryImpl；測試可覆寫）
final backupRepositoryProvider =
    Provider<BackupRepository>((ref) => BackupRepositoryImpl());

/// 靜默登入並回傳是否已登入（正式環境為 Google 帳號；測試可覆寫）
final backupSilentSignInProvider = Provider<Future<bool> Function()>(
  (ref) => () async {
    await GoogleAuthService.instance.signInSilently();
    return GoogleAuthService.instance.isSignedIn;
  },
);

// ── BackupNotifier ────────────────────────────────────────────────────────────
//
// state 型別：AsyncValue<List<BackupFileEntity>>（只放 Drive 上的備份清單）
//   - AsyncData([])         ：未登入或尚無備份
//   - AsyncData([...])      ：備份清單已載入
//   - AsyncLoading()        ：清單載入中 or 操作進行中
//   - AsyncError(e, st)     ：清單載入失敗
// 備份、還原、刪除失敗時不把錯誤放進 state（不蓋掉清單），
// 改為回傳錯誤，由頁面以 SnackBar 顯示友善文案；原始例外只寫 log。

@riverpod
class BackupNotifier extends _$BackupNotifier {
  BackupRepository get _repo => ref.read(backupRepositoryProvider);

  // ── 初始化：靜默登入 + 載入清單 ────────────────────────────────────────────

  @override
  Future<List<BackupFileEntity>> build() async {
    // 嘗試恢復上次登入（不跳出互動介面）
    final signedIn = await ref.read(backupSilentSignInProvider)();
    if (!signedIn) return const [];

    return GetBackupList(_repo).call();
  }

  // ── Google 帳號管理 ─────────────────────────────────────────────────────────

  /// 互動式 Google 登入，成功後重新載入備份清單
  Future<bool> signIn() async {
    final account = await GoogleAuthService.instance.signIn();
    if (account == null) return false;
    ref.invalidateSelf();
    return true;
  }

  /// 登出 Google，清空備份清單
  Future<void> signOut() async {
    await GoogleAuthService.instance.signOut();
    state = const AsyncData([]);
  }

  // ── 建立備份 ────────────────────────────────────────────────────────────────

  /// 備份前是否需要「目前沒有任何標記」的確認對話框。
  ///
  /// 資料庫檔案不存在時回傳 false，不在這裡開啟資料庫（避免建立空 DB），
  /// 交由 [createBackup] 回報「找不到資料庫，無法備份」。
  /// 「Drive 上已有備份」以目前頁面上已載入的備份清單為準。
  Future<bool> needsEmptyBackupConfirmation() async {
    final markerCount = await DatabaseHelper.instance.markerCountIfExists();
    if (markerCount == null) return false;
    final existing = state.valueOrNull ?? const <BackupFileEntity>[];
    return shouldConfirmEmptyBackup(
      markerCount: markerCount,
      existingBackupCount: existing.length,
    );
  }

  /// 壓縮並上傳至 Drive。
  ///
  /// - 成功：回傳 (entity, null)，重新載入 Drive 清單
  /// - 失敗：回傳 (null, error)，由 UI 以 SnackBar 顯示友善文案；
  ///   清單維持失敗前的 Drive 備份（不把錯誤當成一筆紀錄、也不蓋掉清單），
  ///   原始例外只寫 log
  ///
  /// [onProgress] / [cancelToken] 交給進度對話框；取消時回傳的 error 為
  /// [BackupCancelledException]（不記錄備份時間、未備份旗標維持原值）。
  Future<BackupOutcome> createBackup({
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) async {
    final previous = state.valueOrNull ?? const <BackupFileEntity>[];
    state = const AsyncLoading();

    try {
      final entity = await createBackupAndRecord(_repo,
          onProgress: onProgress, cancelToken: cancelToken);
      ref.invalidate(lastBackupAtProvider);
      await _refreshList(); // 成功時清單有新項目
      return (entity: entity, error: null);
    } catch (e, st) {
      debugPrint('[Backup] 備份失敗：$e\n$st');
      state = AsyncData(previous);
      return (entity: null, error: e);
    }
  }

  // ── 還原備份 ────────────────────────────────────────────────────────────────

  /// 還原第一階段：下載並驗證 [fileId] 的備份，不動任何正式資料。
  /// 成功回傳 [PreparedRestore] 供確認對話框使用。
  /// 不論成功或失敗，清單都維持原樣；失敗時回傳錯誤（原始例外只寫 log）。
  Future<PrepareRestoreOutcome> prepareRestore(String fileId) async {
    final previous = _currentList;
    state = const AsyncLoading();

    try {
      final prepared = await PrepareRestore(_repo).call(fileId);
      state = AsyncData(previous); // 驗證通過：清單維持原樣，等使用者確認
      return (prepared: prepared, error: null);
    } catch (e, st) {
      debugPrint('[Backup] 還原準備失敗：$e\n$st');
      state = AsyncData(previous);
      return (prepared: null, error: e);
    }
  }

  /// 還原第二階段：使用者確認後套用。成功回傳結果並重新載入清單；
  /// 失敗時清單維持原樣並回傳錯誤（原始例外只寫 log）。
  Future<ApplyRestoreOutcome> applyRestore(PreparedRestore prepared) async {
    final previous = _currentList;
    state = const AsyncLoading();

    try {
      final result = await ApplyRestore(_repo).call(prepared);
      // 通知地標與旅程相關 Provider 重新從新 DB 讀取資料
      ref.invalidate(markerNotifierProvider);
      invalidateAllTripProviders(ref);
      // 一般情況還原後的資料與 Drive 上的備份一致 → 清除「尚未備份」旗標；
      // 若還原的是舊版備份且升級時（v5 國家名稱整合）改動了資料，維持 true
      await PreferencesService.instance
          .setHasUnbackedChanges(result.hasUnbackedChangesAfterRestore);
      // 還原備份中的 App 設定：舊版備份沒有 settings → 地圖標記樣式回到 standard
      await ref
          .read(mapMarkerStyleProvider.notifier)
          .set(restoredMapMarkerStyle(prepared.settings));
      await _refreshList();
      return (result: result, error: null);
    } catch (e, st) {
      debugPrint('[Backup] 還原失敗：$e\n$st');
      if (e is RestoreFailedException) {
        // 已經動過資料庫（不論是否回復成功）：讓畫面重新讀取目前的資料
        ref.invalidate(markerNotifierProvider);
        invalidateAllTripProviders(ref);
      }
      state = AsyncData(previous);
      return (result: null, error: e);
    }
  }

  /// 使用者在確認對話框取消：清理暫存，資料不動
  Future<void> cancelRestore(PreparedRestore prepared) =>
      CancelRestore(_repo).call(prepared);

  // ── 刪除備份 ────────────────────────────────────────────────────────────────

  /// 刪除 Drive 上指定 [fileId] 的備份；成功回傳 null，失敗回傳錯誤。
  ///
  /// 失敗時仍嘗試重新載入清單（Drive 可能其實已刪除、只是回應遺失）；
  /// 重新載入也失敗時清單維持原樣，不把錯誤放進清單。原始例外只寫 log。
  Future<Object?> deleteBackup(String fileId) async {
    final previous = _currentList;
    state = const AsyncLoading();

    try {
      await DeleteBackup(_repo).call(fileId);
    } catch (e, st) {
      debugPrint('[Backup] 刪除失敗：$e\n$st');
      try {
        state = AsyncData(await GetBackupList(_repo).call());
      } catch (e2) {
        debugPrint('[Backup] 刪除失敗後重新載入清單也失敗：$e2');
        state = AsyncData(previous);
      }
      return e;
    }

    await _refreshList();
    return null;
  }

  // ── 私有輔助 ────────────────────────────────────────────────────────────────

  /// 目前畫面上的 Drive 備份清單（載入中或錯誤時為空清單）
  List<BackupFileEntity> get _currentList =>
      state.valueOrNull ?? const <BackupFileEntity>[];

  Future<void> _refreshList() async {
    try {
      final list = await GetBackupList(_repo).call();
      state = AsyncData(list);
    } catch (e, st) {
      state = AsyncError(e, st);
    }
  }
}

// ── lastBackupAtProvider ────────────────────────────────────────────────────
//
// 讀取本機記錄的「上次成功備份時間」；從未備份過時回傳 null。

@riverpod
Future<DateTime?> lastBackupAt(Ref ref) =>
    PreferencesService.instance.getLastBackupAt();
