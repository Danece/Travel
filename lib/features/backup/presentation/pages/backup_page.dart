import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/entities/restore_entities.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/google_auth_service.dart';
import '../../../../core/services/network_type_service.dart';
import '../../../../core/widgets/loading/app_loading.dart';
import '../../../../core/widgets/loading/progress_dialog.dart';
import '../../domain/backup_guards.dart';
import '../../domain/backup_progress.dart';
import '../../domain/entities/backup_file_entity.dart';
import '../providers/backup_provider.dart';
import '../utils/backup_error_text.dart';

class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  bool _isOperating = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final backupAsync = ref.watch(backupNotifierProvider);
    final lastBackupAsync = ref.watch(lastBackupAtProvider);
    final account = GoogleAuthService.instance.currentUser;
    final isSignedIn = account != null;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.backupPageTitle)),
      body: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        children: [
          // ── 1. Google 帳號卡 ─────────────────────────────────────────────
          _AccountCard(
            account: account,
            isLoading: backupAsync.isLoading && !isSignedIn,
            onSignIn: _handleSignIn,
            onSignOut: _handleSignOut,
            l10n: l10n,
          ),

          if (!isSignedIn) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(Icons.info_outline, size: 16, color: Colors.grey[500]),
                const SizedBox(width: 6),
                Text(
                  l10n.signInFirst,
                  style: TextStyle(color: Colors.grey[500], fontSize: 13),
                ),
              ],
            ),
          ],

          const SizedBox(height: 20),

          // ── 2. 上次備份狀態 ──────────────────────────────────────────────
          if (isSignedIn)
            _LastBackupStatusCard(lastBackupAsync: lastBackupAsync, l10n: l10n),

          if (isSignedIn) const SizedBox(height: 20),

          // ── 3. 立即備份按鈕 ──────────────────────────────────────────────
          if (isSignedIn)
            FilledButton.icon(
              onPressed: _isOperating || backupAsync.isLoading
                  ? null
                  : _handleBackup,
              // 進度改由對話框顯示；按鈕外型沿用主題的厚度主按鈕
              icon: const Icon(Icons.cloud_upload_outlined),
              label: Text(_isOperating ? l10n.backingUp : l10n.backupNow),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(52),
              ),
            ),

          if (isSignedIn) const SizedBox(height: 24),

          // ── 4. 備份歷史清單 ──────────────────────────────────────────────
          if (isSignedIn) ...[
            _SectionLabel(l10n.backupHistory),
            const SizedBox(height: 8),
            backupAsync.when(
              loading: () => const Center(
                child: Padding(
                  padding: EdgeInsets.all(32),
                  child: AppSpinner(),
                ),
              ),
              // 只有「載入清單」失敗會進到這裡；備份、還原、刪除失敗改用 SnackBar
              error: (e, _) => _ErrorBanner(
                  message: backupErrorText(e, l10n,
                      operation: BackupOperation.list),
                  l10n: l10n),
              data: (list) => list.isEmpty
                  ? _EmptyBackupState(l10n: l10n)
                  : _BackupList(
                      items: list,
                      disabled: _isOperating,
                      onDelete: _handleDelete,
                      onRestore: _handleRestore,
                    ),
            ),
          ],
        ],
      ),
    );
  }

  /// 失敗時以 SnackBar 顯示友善訊息（清單維持 Drive 上的備份，不被錯誤蓋掉）
  void _showError(Object error, BackupOperation operation) {
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(backupErrorText(error, l10n, operation: operation)),
        duration: const Duration(seconds: 8),
        // 帶按鈕的 SnackBar 在 Flutter 3.41 預設不自動消失，明確設定時間到就關閉
        persist: false,
        action: SnackBarAction(label: l10n.gotIt, onPressed: () {}),
      ),
    );
  }

  Future<void> _handleSignIn() async {
    final l10n = AppLocalizations.of(context);
    setState(() => _isOperating = true);
    final success =
        await ref.read(backupNotifierProvider.notifier).signIn();
    if (mounted) {
      setState(() => _isOperating = false);
      if (!success) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.signInCancelled)),
        );
      }
    }
  }

  Future<void> _handleSignOut() async {
    await ref.read(backupNotifierProvider.notifier).signOut();
    if (mounted) setState(() {});
  }

  Future<void> _handleBackup() async {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(backupNotifierProvider.notifier);

    // 本機沒有任何標記、但 Drive 上已有備份：先請使用者確認，避免空備份擠掉舊備份
    if (await notifier.needsEmptyBackupConfirmation()) {
      if (!mounted) return;
      final confirmed = await _showEmptyBackupDialog(l10n);
      if (confirmed != true || !mounted) return;
    }

    // 行動網路：提示一次，使用者確認後才備份；偵測失敗視為非行動網路
    final proceed = await confirmCellularBackup(
      isCellular: NetworkTypeService.instance.isCellular,
      ask: () => mounted
          ? showCellularBackupDialog(context, l10n)
          : Future.value(false),
    );
    if (!proceed || !mounted) return;

    setState(() => _isOperating = true);

    // 進度對話框：打包 → 上傳 → 驗證；打包與上傳期間可取消
    final cancelToken = BackupCancelToken();
    final progress = ValueNotifier(const OperationProgress(step: 0));
    final navigator = Navigator.of(context, rootNavigator: true);
    var dialogOpen = true;
    final dialogDone = showOperationProgressDialog(
      context,
      title: l10n.backupProgressTitle,
      subtitle: l10n.progressKeepAppOpen,
      steps: [l10n.backupStepPack, l10n.backupStepUpload, l10n.backupStepVerify],
      progress: progress,
      cancelLabel: l10n.cancelBackup,
      cancellingLabel: l10n.cancelling,
      onCancel: () {
        cancelToken.cancel();
        progress.value = progress.value.copyWith(cancelling: true);
      },
    ).whenComplete(() => dialogOpen = false);

    final (:entity, :error) = await notifier.createBackup(
      cancelToken: cancelToken,
      onProgress: (p) {
        progress.value = OperationProgress(
          step: p.step.index,
          detail: backupStepDetail(p, l10n),
          overall: p.overall,
          cancellable: p.cancellable,
          cancelling: cancelToken.isCancelled,
        );
      },
    );

    if (dialogOpen) navigator.pop();
    await dialogDone;
    progress.dispose();

    if (!mounted) return;
    setState(() => _isOperating = false);

    // 使用者取消：不是錯誤，提示資料未受影響
    if (error is BackupCancelledException) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(l10n.backupCancelled)),
      );
      return;
    }

    // 失敗：以 SnackBar 顯示友善文案（清單維持 Drive 上的備份，不把錯誤當成一筆紀錄）
    if (error != null) {
      _showError(error, BackupOperation.backup);
      return;
    }

    if (entity != null) {
      final msg = entity.localPath != null
          ? l10n.backupDoneWithPath(entity.name, entity.localPath!)
          : l10n.backupDone(entity.name);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          duration: const Duration(seconds: 6),
          // 帶按鈕的 SnackBar 在 Flutter 3.41 預設不自動消失，明確設定時間到就關閉
          persist: false,
          action: SnackBarAction(label: l10n.gotIt, onPressed: () {}),
        ),
      );
    }
  }

  Future<void> _handleDelete(BackupFileEntity item) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await _showDeleteDialog(item.name, l10n);
    if (confirmed != true || !mounted) return;

    setState(() => _isOperating = true);
    final error = await ref
        .read(backupNotifierProvider.notifier)
        .deleteBackup(item.id);

    if (!mounted) return;
    setState(() => _isOperating = false);

    if (error != null) _showError(error, BackupOperation.delete);
  }

  /// 還原：先下載並驗證（不動資料）→ 顯示筆數對照讓使用者確認 → 套用或取消
  Future<void> _handleRestore(BackupFileEntity item) async {
    final l10n = AppLocalizations.of(context);
    final notifier = ref.read(backupNotifierProvider.notifier);

    final restoreSteps = [
      l10n.restoreStepDownload,
      l10n.restoreStepConfirm,
      l10n.restoreStepApply,
    ];

    // 1–3. 下載、解壓、驗證（不動資料）；失敗時以 SnackBar 顯示，清單維持原樣。
    // 這一段可以取消：對話框立刻關閉，下載結束後清掉暫存，正式資料完全不動。
    setState(() => _isOperating = true);
    var cancelled = false;
    final navigator = Navigator.of(context, rootNavigator: true);
    final prepareProgress = ValueNotifier(const OperationProgress(step: 0));
    var prepareDialogOpen = true;
    final prepareDialog = showOperationProgressDialog(
      context,
      title: l10n.restoreProgressTitle,
      subtitle: l10n.progressKeepAppOpen,
      steps: restoreSteps,
      progress: prepareProgress,
      cancelLabel: l10n.cancelRestore,
      onCancel: () {
        cancelled = true;
        navigator.pop();
      },
    ).whenComplete(() => prepareDialogOpen = false);

    final (:prepared, error: prepareError) =
        await notifier.prepareRestore(item.id);
    if (prepareDialogOpen) navigator.pop();
    await prepareDialog;
    prepareProgress.dispose();

    if (!mounted || cancelled) {
      if (prepared != null) await notifier.cancelRestore(prepared);
      if (mounted) {
        setState(() => _isOperating = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(l10n.restoreCancelled)),
        );
      }
      return;
    }
    setState(() => _isOperating = false);
    if (prepareError != null) {
      _showError(prepareError, BackupOperation.restorePrepare);
      return;
    }
    if (prepared == null) return;

    // 4. 確認對話框；取消 → 清理暫存，資料不動
    final confirmed = await _showRestoreDialog(item.name, prepared, l10n);
    if (confirmed != true || !mounted) {
      await notifier.cancelRestore(prepared);
      return;
    }

    // 5–10. 套用還原：替換資料庫是不可分割的動作，這段不提供取消
    setState(() => _isOperating = true);
    final applyProgress = ValueNotifier(const OperationProgress(step: 2));
    final applyDialog = showOperationProgressDialog(
      context,
      title: l10n.restoreProgressTitle,
      subtitle: l10n.progressKeepAppOpen,
      steps: restoreSteps,
      progress: applyProgress,
    );
    final (:result, error: applyError) = await notifier.applyRestore(prepared);
    navigator.pop();
    await applyDialog;
    applyProgress.dispose();

    if (!mounted) return;
    setState(() => _isOperating = false);

    if (applyError != null) {
      _showError(applyError, BackupOperation.restoreApply);
      return;
    }
    if (result != null) {
      final message = [
        l10n.restoreSuccessCount(result.restoredMarkerCount),
        if (result.missingPhotoCount > 0)
          l10n.restoreMissingPhotos(result.missingPhotoCount),
      ].join('\n');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 6),
        ),
      );
    }
  }

  Future<bool?> _showEmptyBackupDialog(AppLocalizations l10n) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.warning_amber_outlined,
              size: 40, color: Colors.orange),
          title: Text(l10n.emptyBackupConfirmTitle),
          content: Text(l10n.emptyBackupConfirmContent),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l10n.emptyBackupConfirmBtn),
            ),
          ],
        ),
      );

  Future<bool?> _showDeleteDialog(
      String name, AppLocalizations l10n) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(l10n.deleteBackup),
          content: Text(l10n.deleteBackupConfirm(name)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(l10n.cancel),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                  backgroundColor:
                      Theme.of(context).colorScheme.error),
              child: Text(l10n.delete),
            ),
          ],
        ),
      );

  /// 還原前確認：備份與目前資料的筆數對照；備份標記較少時用警示色提醒
  Future<bool?> _showRestoreDialog(
      String name, PreparedRestore prepared, AppLocalizations l10n) =>
      showDialog<bool>(
        context: context,
        builder: (ctx) {
          final theme = Theme.of(ctx);
          final fewer = prepared.backupHasFewerMarkers;
          final countStyle = theme.textTheme.bodyMedium?.copyWith(
            color: fewer ? theme.colorScheme.error : null,
            fontWeight: fewer ? FontWeight.w600 : null,
          );
          return AlertDialog(
            icon: const Icon(Icons.warning_amber_outlined,
                size: 40, color: Colors.orange),
            title: Text(l10n.confirmRestore),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: theme.textTheme.bodySmall),
                const SizedBox(height: 12),
                Text(
                  l10n.restoreBackupContents(
                      prepared.backupMarkerCount, prepared.backupTripCount),
                  style: countStyle,
                ),
                Text(
                  l10n.restoreCurrentContents(
                      prepared.currentMarkerCount, prepared.currentTripCount),
                  style: countStyle,
                ),
                if (fewer) ...[
                  const SizedBox(height: 4),
                  Text(
                    l10n.restoreFewerMarkersWarning,
                    style: countStyle,
                  ),
                ],
                const SizedBox(height: 12),
                Text(l10n.restoreReplaceExplanation),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(l10n.cancel),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error),
                child: Text(l10n.confirmRestoreBtn),
              ),
            ],
          );
        },
      );
}

// ── 行動網路提示 ──────────────────────────────────────────────────────────────

/// 行動網路備份提示：「仍要備份」回傳 true，「取消」回傳 false，點外面關閉回傳 null
Future<bool?> showCellularBackupDialog(
        BuildContext context, AppLocalizations l10n) =>
    showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.signal_cellular_alt, size: 40),
        title: Text(l10n.cellularBackupTitle),
        content: Text(l10n.cellularBackupContent),
        actions: [
          TextButton(
            key: const ValueKey('cellular-backup-cancel'),
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const ValueKey('cellular-backup-confirm'),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.emptyBackupConfirmBtn),
          ),
        ],
      ),
    );

// ── Google 帳號卡 ──────────────────────────────────────────────────────────────

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.isLoading,
    required this.onSignIn,
    required this.onSignOut,
    required this.l10n,
  });

  final dynamic account;
  final bool isLoading;
  final VoidCallback onSignIn;
  final VoidCallback onSignOut;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    // 卡片外型由主題的 ThickShape 統一提供
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: account == null
            ? _buildSignInContent(context)
            : _buildAccountContent(context),
      ),
    );
  }

  Widget _buildSignInContent(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(Icons.cloud_outlined,
                color: Theme.of(context).colorScheme.primary),
            const SizedBox(width: 8),
            Text(
              l10n.googleDriveBackup,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          l10n.signInToUseBackupDesc,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.outline,
              ),
        ),
        const SizedBox(height: 16),
        SizedBox(
          width: double.infinity,
          child: OutlinedButton.icon(
            onPressed: isLoading ? null : onSignIn,
            icon: isLoading
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: AppSpinner(strokeWidth: 2))
                : const Icon(Icons.login),
            label: Text(l10n.signInGoogle),
          ),
        ),
      ],
    );
  }

  Widget _buildAccountContent(BuildContext context) {
    final photoUrl = account?.photoUrl as String?;
    final email = account?.email as String? ?? '';
    final displayName = account?.displayName as String? ?? email;

    return Row(
      children: [
        CircleAvatar(
          radius: 24,
          backgroundImage:
              photoUrl != null ? NetworkImage(photoUrl) : null,
          child: photoUrl == null
              ? Text(
                  displayName.isNotEmpty
                      ? displayName[0].toUpperCase()
                      : '?',
                  style: const TextStyle(fontSize: 20),
                )
              : null,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                displayName,
                style: Theme.of(context)
                    .textTheme
                    .titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                email,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: onSignOut,
          child: Text(l10n.signOut),
        ),
      ],
    );
  }
}

// ── 上次備份狀態卡 ────────────────────────────────────────────────────────────

class _LastBackupStatusCard extends StatelessWidget {
  const _LastBackupStatusCard({
    required this.lastBackupAsync,
    required this.l10n,
  });

  final AsyncValue<DateTime?> lastBackupAsync;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final statusText = lastBackupAsync.when(
      loading: () => '…',
      error: (_, __) => l10n.lastBackupNever,
      data: (time) {
        if (time == null) return l10n.lastBackupNever;
        final days = DateTime.now().difference(time).inDays;
        return l10n.lastBackupDaysAgo(days);
      },
    );

    // 卡片外型由主題的 ThickShape 統一提供
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.history_outlined,
                color: Theme.of(context).colorScheme.primary, size: 20),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                statusText,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ── 備份歷史清單 ───────────────────────────────────────────────────────────────

class _BackupList extends StatelessWidget {
  const _BackupList({
    required this.items,
    required this.disabled,
    required this.onDelete,
    required this.onRestore,
  });

  final List<BackupFileEntity> items;
  final bool disabled;
  final ValueChanged<BackupFileEntity> onDelete;
  final ValueChanged<BackupFileEntity> onRestore;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: items
          .map((item) => _BackupItem(
                item: item,
                disabled: disabled,
                onDelete: () => onDelete(item),
                onRestore: () => onRestore(item),
              ))
          .toList(),
    );
  }
}

class _BackupItem extends StatelessWidget {
  const _BackupItem({
    required this.item,
    required this.disabled,
    required this.onDelete,
    required this.onRestore,
  });

  final BackupFileEntity item;
  final bool disabled;
  final VoidCallback onDelete;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    // 卡片外型由主題的 ThickShape 統一提供
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: disabled ? null : onRestore,
        onLongPress: disabled ? null : onDelete,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Theme.of(context)
                      .colorScheme
                      .primaryContainer
                      .withValues(alpha: 0.5),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  Icons.folder_zip_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  size: 22,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      style: Theme.of(context)
                          .textTheme
                          .bodyMedium
                          ?.copyWith(fontWeight: FontWeight.w600),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _formatMeta(item),
                      style: Theme.of(context)
                          .textTheme
                          .bodySmall
                          ?.copyWith(
                            color: Theme.of(context).colorScheme.outline,
                          ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.restore_outlined,
                size: 18,
                color: Theme.of(context).colorScheme.outline,
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatMeta(BackupFileEntity item) {
    final d = item.createdTime;
    final date =
        '${d.year}-${d.month.toString().padLeft(2, '0')}-'
        '${d.day.toString().padLeft(2, '0')}  '
        '${d.hour.toString().padLeft(2, '0')}:'
        '${d.minute.toString().padLeft(2, '0')}';

    if (item.sizeBytes == null) return date;
    final size = _formatSize(item.sizeBytes!);
    return '$date  ·  $size';
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

// ── 空清單狀態 ─────────────────────────────────────────────────────────────────

class _EmptyBackupState extends StatelessWidget {
  const _EmptyBackupState({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 32),
      child: Column(
        children: [
          Icon(
            Icons.cloud_off_outlined,
            size: 56,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          const SizedBox(height: 12),
          Text(
            l10n.noBackupRecords,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.createFirstBackup,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
          ),
        ],
      ),
    );
  }
}

// ── 錯誤橫幅 ────────────────────────────────────────────────────────────────────

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message, required this.l10n});

  final String message;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Theme.of(context)
            .colorScheme
            .errorContainer
            .withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline,
              color: Theme.of(context).colorScheme.error, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '${l10n.errorPrefix}$message',
              style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

// ── 區塊標題 ────────────────────────────────────────────────────────────────────

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primary,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.bold,
                color: Theme.of(context).colorScheme.primary,
              ),
        ),
      ],
    );
  }
}

/// 備份進度對話框中「進行中步驟」的補充文字：
/// 打包顯示照片張數、上傳顯示已上傳大小（MB），驗證不顯示
@visibleForTesting
String? backupStepDetail(BackupProgress p, AppLocalizations l10n) {
  if (p.total <= 0) return null;
  String mb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);
  return switch (p.step) {
    BackupStep.pack => l10n.backupStepPhotos(p.done, p.total),
    BackupStep.upload => '${mb(p.done)} / ${mb(p.total)} MB',
    BackupStep.verify => null,
  };
}
