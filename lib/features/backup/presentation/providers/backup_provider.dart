import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/services/google_auth_service.dart';
import '../../../../core/services/preferences_service.dart';
import '../../../marker/presentation/providers/marker_provider.dart';
import '../../../trip/presentation/providers/trip_provider.dart';
import '../../data/repositories/backup_repository_impl.dart';
import '../../domain/backup_guards.dart';
import '../../domain/entities/backup_file_entity.dart';
import '../../domain/entities/restore_entities.dart';
import '../../domain/usecases/create_backup.dart';
import '../../domain/usecases/delete_backup.dart';
import '../../domain/usecases/get_backup_list.dart';
import '../../domain/usecases/restore_backup.dart';

part 'backup_provider.g.dart';

// ── BackupNotifier ────────────────────────────────────────────────────────────
//
// state 型別：AsyncValue<List<BackupFileEntity>>
//   - AsyncData([])         ：未登入或尚無備份
//   - AsyncData([...])      ：備份清單已載入
//   - AsyncLoading()        ：清單載入中 or 操作進行中
//   - AsyncError(e, st)     ：操作失敗

@riverpod
class BackupNotifier extends _$BackupNotifier {
  BackupRepositoryImpl get _repo => BackupRepositoryImpl();

  // ── 初始化：靜默登入 + 載入清單 ────────────────────────────────────────────

  @override
  Future<List<BackupFileEntity>> build() async {
    // 嘗試恢復上次登入（不跳出互動介面）
    await GoogleAuthService.instance.signInSilently();

    if (!GoogleAuthService.instance.isSignedIn) return const [];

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

  /// 壓縮並上傳至 Drive，成功時回傳 BackupFileEntity（含本機路徑）供 UI 顯示
  Future<BackupFileEntity?> createBackup() async {
    state = const AsyncLoading();

    final result = await AsyncValue.guard<BackupFileEntity>(
      () => CreateBackup(_repo).call(),
    );

    // 不論成功或失敗，重新載入清單（成功時清單有新項目）
    await _refreshList();

    if (result case AsyncError(:final error, :final stackTrace)) {
      state = AsyncError(error, stackTrace);
      return null;
    }

    // 備份成功：記錄備份時間並清除「尚未備份」旗標
    await PreferencesService.instance.setLastBackupAt(DateTime.now());
    await PreferencesService.instance.setHasUnbackedChanges(false);
    ref.invalidate(lastBackupAtProvider);

    return result.valueOrNull;
  }

  // ── 還原備份 ────────────────────────────────────────────────────────────────

  /// 還原第一階段：下載並驗證 [fileId] 的備份，不動任何正式資料。
  /// 成功回傳 [PreparedRestore] 供確認對話框使用；失敗時把錯誤放進 state 並回傳 null。
  Future<PreparedRestore?> prepareRestore(String fileId) async {
    final previous = state;
    state = const AsyncLoading();

    final result = await AsyncValue.guard<PreparedRestore>(
      () => PrepareRestore(_repo).call(fileId),
    );

    if (result case AsyncError(:final error, :final stackTrace)) {
      state = AsyncError(error, stackTrace);
      return null;
    }
    state = previous; // 驗證通過：清單維持原樣，等使用者確認
    return result.valueOrNull;
  }

  /// 還原第二階段：使用者確認後套用。成功回傳結果；失敗時錯誤放進 state 並回傳 null。
  Future<RestoreResult?> applyRestore(PreparedRestore prepared) async {
    state = const AsyncLoading();

    final result = await AsyncValue.guard<RestoreResult>(
      () => ApplyRestore(_repo).call(prepared),
    );

    if (result is AsyncData<RestoreResult>) {
      // 通知地標與旅程相關 Provider 重新從新 DB 讀取資料
      ref.invalidate(markerNotifierProvider);
      invalidateAllTripProviders(ref);
      // 一般情況還原後的資料與 Drive 上的備份一致 → 清除「尚未備份」旗標；
      // 若還原的是舊版備份且升級時（v5 國家名稱整合）改動了資料，維持 true
      await PreferencesService.instance
          .setHasUnbackedChanges(result.value.hasUnbackedChangesAfterRestore);
      await _refreshList();
      return result.value;
    }

    if (result case AsyncError(:final error, :final stackTrace)) {
      state = AsyncError(error, stackTrace);
    }
    return null;
  }

  /// 使用者在確認對話框取消：清理暫存，資料不動
  Future<void> cancelRestore(PreparedRestore prepared) =>
      CancelRestore(_repo).call(prepared);

  // ── 刪除備份 ────────────────────────────────────────────────────────────────

  /// 刪除 Drive 上指定 [fileId] 的備份
  Future<bool> deleteBackup(String fileId) async {
    state = const AsyncLoading();

    final result = await AsyncValue.guard<void>(
      () => DeleteBackup(_repo).call(fileId),
    );

    await _refreshList();

    if (result case AsyncError(:final error, :final stackTrace)) {
      state = AsyncError(error, stackTrace);
      return false;
    }

    return true;
  }

  // ── 私有輔助 ────────────────────────────────────────────────────────────────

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
