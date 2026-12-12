import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/delete_confirm_dialog.dart';
import '../../domain/entities/trip_entity.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';

// ── 刪除旅程：入口（列表 ⋮、詳情頁 ⋮、編輯表單）共用 ─────────────────────────
//
// 只刪除旅程本身，地點與花費由資料庫外鍵連動刪除；不會碰任何標記。

/// 刪除的結果
enum TripDeleteOutcome {
  /// 使用者在確認 Dialog 取消
  cancelled,

  /// 刪除成功
  deleted,

  /// 旅程已不存在（StateError）
  notFound,

  /// 其他錯誤
  failed,
}

/// 刪除確認 Dialog（共用的 confirmDelete）；確認回傳 true
Future<bool> confirmTripDelete(
  BuildContext context,
  TripEntity trip,
  AppLocalizations l10n,
) =>
    confirmDelete(context, target: DeleteTarget.trip, name: trip.name);

/// 呼叫 TripNotifier.deleteTrip，並把例外轉成結果（不會拋出）
Future<(TripDeleteOutcome, Object?)> runTripDelete(
    WidgetRef ref, String tripId) async {
  try {
    await ref.read(tripNotifierProvider.notifier).deleteTrip(tripId);
    return (TripDeleteOutcome.deleted, null);
  } on StateError catch (e) {
    return (TripDeleteOutcome.notFound, e);
  } catch (e) {
    return (TripDeleteOutcome.failed, e);
  }
}

/// 從詳情頁或編輯表單刪除後的共同處理：
///   - 成功 → 回到旅程列表並顯示「已刪除旅程」
///   - 已不存在 → 回到旅程列表並顯示「這趟旅程已不存在」
///   - 其他錯誤 → 留在原頁並顯示錯誤
void finishTripDeleteAndLeave(
  BuildContext context,
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  (TripDeleteOutcome, Object?) result,
) {
  final (outcome, error) = result;
  final String message;
  switch (outcome) {
    case TripDeleteOutcome.cancelled:
      return;
    case TripDeleteOutcome.deleted:
      message = l10n.tripDeleted;
    case TripDeleteOutcome.notFound:
      message = l10n.tripNotFound;
    case TripDeleteOutcome.failed:
      messenger.showSnackBar(
          SnackBar(content: Text('${l10n.tripDeleteFailed}：$error')));
      return;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
  if (context.mounted) context.go('/trips');
}
