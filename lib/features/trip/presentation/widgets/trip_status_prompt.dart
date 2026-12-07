import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/preferences_service.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/services/trip_summary.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 啟動時的旅程狀態提示（由首頁的啟動對話框佇列呼叫）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 規劃中、今天在起訖日內：「「東京五日遊」今天開始，要切換為進行中嗎？」
//     切換 / 稍後 / 不再提醒此旅程
// - 進行中、結束日已過：「「東京五日遊」已結束，要查看總結並標記為已完成嗎？」
//     查看總結（同時改為已完成）/ 稍後 / 不再提醒此旅程
// 「稍後」不做任何事，之後的啟動會再提示；「不再提醒」以旅程 id 存在 PreferencesService。
// 狀態一律透過 TripNotifier.updateTrip 寫入（設定備份旗標）；手動改狀態不受影響，
// 已完成的旅程隨時可在編輯頁改回進行中，總結是即時計算的，不會被刪除。

enum _PromptAction { confirm, later, never }

/// 條件成立時顯示提示並回傳 true；沒有要提示的旅程時回傳 false。
/// [openSummary] 為「查看總結」的導覽方式（預設 context.push），測試時可替換。
Future<bool> maybeShowTripStatusPrompt(
  BuildContext context,
  WidgetRef ref, {
  DateTime Function() clock = DateTime.now,
  void Function(BuildContext context, String tripId)? openSummary,
}) async {
  final trips = await ref.read(tripRepositoryProvider).getAllTrips();
  final dismissed = await PreferencesService.instance.getTripPromptDismissedIds();
  final prompt = pickTripStatusPrompt(trips, clock(), dismissed);
  if (prompt == null || !context.mounted) return false;

  final l10n = AppLocalizations.of(context);
  final trip = prompt.trip;
  final isStart = prompt.kind == TripPromptKind.start;

  final action = await showDialog<_PromptAction>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(isStart ? Icons.flight_takeoff : Icons.flag_circle_outlined,
          size: 40),
      content: Text(isStart
          ? l10n.tripPromptStart(trip.name)
          : l10n.tripPromptFinish(trip.name)),
      actionsOverflowButtonSpacing: 4,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, _PromptAction.never),
          child: Text(l10n.tripPromptNever),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, _PromptAction.later),
          child: Text(l10n.tripPromptLater),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, _PromptAction.confirm),
          child: Text(isStart
              ? l10n.tripPromptSwitch
              : l10n.tripPromptViewSummary),
        ),
      ],
    ),
  );

  switch (action) {
    case _PromptAction.confirm:
      await ref.read(tripNotifierProvider.notifier).updateTrip(trip.copyWith(
          status: isStart ? TripStatus.ongoing : TripStatus.done));
      if (!isStart && context.mounted) {
        (openSummary ??
            (c, id) => c.push('/trips/$id/summary'))(context, trip.id);
      }
    case _PromptAction.never:
      await PreferencesService.instance.addTripPromptDismissed(trip.id);
    case _PromptAction.later || null:
      break; // 稍後：之後的啟動再提示
  }
  return true;
}
