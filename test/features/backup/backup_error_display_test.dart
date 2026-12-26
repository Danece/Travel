// 備份頁：還原與刪除失敗時的錯誤顯示
//
// - backupErrorText：還原 / 刪除失敗的訊息為友善文案，不含原始例外文字與網址
// - BackupNotifier：還原準備、套用還原、刪除失敗時，清單維持 Drive 上的備份
//   （不變成錯誤狀態、不蓋掉清單），並回傳錯誤給頁面以 SnackBar 顯示

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:http/http.dart' as http;
import 'package:travel_mark/core/errors/failures.dart';
import 'package:travel_mark/core/l10n/app_localizations.dart';
import 'package:travel_mark/features/backup/domain/backup_progress.dart';
import 'package:travel_mark/features/backup/domain/entities/backup_file_entity.dart';
import 'package:travel_mark/features/backup/domain/entities/restore_entities.dart';
import 'package:travel_mark/features/backup/domain/repositories/backup_repository.dart';
import 'package:travel_mark/features/backup/presentation/providers/backup_provider.dart';
import 'package:travel_mark/features/backup/presentation/utils/backup_error_text.dart';

/// 假的備份資料來源：依設定拋出錯誤
class _FakeBackupRepository implements BackupRepository {
  List<BackupFileEntity> list = [];
  Object? prepareError;
  Object? applyError;
  Object? deleteError;

  /// 刪除失敗後重新載入清單時：拋出這個錯誤（模擬仍然斷線）
  Object? listErrorAfterDelete;

  /// 刪除失敗但 Drive 其實已刪除（回應遺失）
  bool deletedDespiteError = false;

  bool _deleteAttempted = false;

  @override
  Future<List<BackupFileEntity>> getBackupList() async {
    if (_deleteAttempted && listErrorAfterDelete != null) {
      throw listErrorAfterDelete!;
    }
    return List.of(list);
  }

  @override
  Future<PreparedRestore> prepareRestore(String fileId) async =>
      throw prepareError!;

  @override
  Future<RestoreResult> applyRestore(PreparedRestore prepared) async =>
      throw applyError!;

  @override
  Future<void> cancelRestore(PreparedRestore prepared) async {}

  @override
  Future<void> deleteBackup(String fileId) async {
    _deleteAttempted = true;
    if (deletedDespiteError) list.removeWhere((b) => b.id == fileId);
    if (deleteError != null) throw deleteError!;
    list.removeWhere((b) => b.id == fileId);
  }

  @override
  Future<BackupFileEntity> createBackup({
    BackupProgressCallback? onProgress,
    BackupCancelToken? cancelToken,
  }) =>
      throw UnimplementedError();
}

BackupFileEntity _backup(String id) => BackupFileEntity(
    id: id,
    name: 'backup_$id.zip',
    sizeBytes: 1024,
    createdTime: DateTime(2026, 12, 10));

final _prepared = PreparedRestore(
  backupMarkerCount: 3,
  backupTripCount: 1,
  currentMarkerCount: 3,
  currentTripCount: 1,
  backupSchemaVersion: 5,
  hasManifest: true,
  workDirPath: '/tmp/w',
  zipPath: '/tmp/w/b.zip',
);

void main() {
  final zh = AppLocalizations(const Locale('zh', 'TW'));

  group('backupErrorText：還原與刪除失敗不顯示例外文字與網址', () {
    const url = 'https://www.googleapis.com/drive/v3/files/abc?alt=media';
    final rawErrors = <Object>[
      http.ClientException('Connection closed', Uri.parse(url)),
      const SocketException('Failed host lookup: www.googleapis.com'),
      drive.DetailedApiRequestError(401, 'Invalid Credentials $url'),
      drive.DetailedApiRequestError(404, 'File not found: abc'),
      StateError('boom $url'),
      const FormatException('bad zip'),
      RestoreFailedException(cause: StateError('disk full'), rolledBack: true),
      RestoreFailedException(cause: StateError('disk full'), rolledBack: false),
      RestoreFailedException(
          cause: StateError('disk full'),
          rolledBack: false,
          rollbackError: StateError('copy failed')),
    ];
    // 不可出現在訊息中的片段
    final leaks = RegExp(r'http|googleapis|Exception|Error|boom|disk full|'
        r'copy failed|bad zip|Invalid Credentials|File not found|abc');

    for (final op in [
      BackupOperation.restorePrepare,
      BackupOperation.restoreApply,
      BackupOperation.delete,
    ]) {
      test(op.name, () {
        for (final e in rawErrors) {
          final text = backupErrorText(e, zh, operation: op);
          expect(leaks.hasMatch(text), isFalse, reason: '$e → $text');
          expect(text, isNotEmpty);
        }
      });
    }

    test('依錯誤類型與操作給對應的文案', () {
      String t(Object e, BackupOperation op) =>
          backupErrorText(e, zh, operation: op);

      expect(t(const SocketException('x'), BackupOperation.delete),
          '無法連線到 Google Drive，請確認網路後重試。');
      expect(t(StateError('x'), BackupOperation.delete), '刪除失敗，請重試');
      expect(t(StateError('x'), BackupOperation.restorePrepare),
          '無法讀取這份備份，請稍後再試。目前的資料沒有變更。');
      expect(t(StateError('x'), BackupOperation.restoreApply), '還原失敗，請稍後再試。');
      expect(
          t(RestoreFailedException(cause: StateError('x'), rolledBack: true),
              BackupOperation.restoreApply),
          '還原失敗，已回復到還原前的資料。');
      expect(
          t(
              RestoreFailedException(
                  cause: StateError('x'),
                  rolledBack: true,
                  rollbackError: StateError('y')),
              BackupOperation.restoreApply),
          '還原未完成，請再試一次。如果資料顯示異常，請重新還原這份備份。');
      expect(
          t(const RestoreRejectedException(RestoreRejectReason.newerVersion),
              BackupOperation.restorePrepare),
          '此備份來自較新版本，請先更新 App');
      expect(
          t(const LocalFailure('請先登入 Google 帳號後再進行備份'),
              BackupOperation.delete),
          '請先登入 Google 帳號後再進行備份');
    });
  });

  group('BackupNotifier：失敗時清單維持 Drive 上的備份', () {
    late _FakeBackupRepository repo;
    late ProviderContainer container;

    setUp(() async {
      repo = _FakeBackupRepository()..list = [_backup('1'), _backup('2')];
      container = ProviderContainer(overrides: [
        backupRepositoryProvider.overrideWithValue(repo),
        backupSilentSignInProvider.overrideWithValue(() async => true),
      ]);
      // 保持訂閱，避免 autoDispose
      container.listen(backupNotifierProvider, (_, __) {});
      await container.read(backupNotifierProvider.future);
    });

    tearDown(() => container.dispose());

    BackupNotifier notifier() => container.read(backupNotifierProvider.notifier);

    List<String>? ids() => container
        .read(backupNotifierProvider)
        .valueOrNull
        ?.map((b) => b.id)
        .toList();

    void expectListIntact([List<String> expected = const ['1', '2']]) {
      final state = container.read(backupNotifierProvider);
      expect(state.hasError, isFalse, reason: '錯誤不可放進清單狀態');
      expect(state.isLoading, isFalse);
      expect(ids(), expected);
    }

    test('還原準備失敗：回傳錯誤，清單不變', () async {
      repo.prepareError = const SocketException('offline');

      final (:prepared, :error) = await notifier().prepareRestore('1');

      expect(prepared, isNull);
      expect(error, isA<SocketException>());
      expectListIntact();
    });

    test('套用還原失敗（已回復）：回傳錯誤，清單不變', () async {
      repo.applyError =
          RestoreFailedException(cause: StateError('x'), rolledBack: true);

      final (:result, :error) = await notifier().applyRestore(_prepared);

      expect(result, isNull);
      expect(error, isA<RestoreFailedException>());
      expectListIntact();
    });

    test('刪除失敗：回傳錯誤，重新載入後清單不變', () async {
      repo.deleteError = drive.DetailedApiRequestError(500, 'backend');

      final error = await notifier().deleteBackup('1');

      expect(error, isA<drive.DetailedApiRequestError>());
      expectListIntact();
    });

    test('刪除失敗且重新載入也失敗（斷線）：清單維持刪除前的內容', () async {
      repo
        ..deleteError = const SocketException('offline')
        ..listErrorAfterDelete = const SocketException('offline');

      final error = await notifier().deleteBackup('1');

      expect(error, isA<SocketException>());
      expectListIntact();
    });

    test('刪除回應遺失但 Drive 已刪除：重新載入後清單反映實際狀態', () async {
      repo
        ..deleteError = http.ClientException('Connection closed')
        ..deletedDespiteError = true;

      final error = await notifier().deleteBackup('1');

      expect(error, isNotNull);
      expectListIntact(['2']);
    });

    test('刪除成功：回傳 null，清單更新', () async {
      expect(await notifier().deleteBackup('1'), isNull);
      expectListIntact(['2']);
    });
  });
}
