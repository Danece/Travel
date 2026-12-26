import 'package:flutter/material.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/services/arrival_matcher.dart';
import '../providers/trip_arrival_coordinator.dart';
import '../trip_l10n.dart';

/// 自動判定到達後的提示：「已將『地點』設為已到達（約 N 公尺）」＋「撤銷」，顯示 8 秒。
///
/// 使用呼叫端事先取得的 [messenger]（新增標記頁儲存後會立即關閉，
/// 提示要顯示在上一頁）。撤銷只還原仍是這次自動判定的結果。
void showArrivalSnackBar(
  ScaffoldMessengerState messenger,
  AppLocalizations l10n,
  ArrivalMatch match,
  TripArrivalCoordinator coordinator,
) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        // 順帶把規劃中的旅程改為進行中時一併提示（撤銷也會復原旅程狀態）
        content: Text(l10n.arrivalAutoMarked(
                match.stop.name, match.distanceMeters.round()) +
            (match.tripStarted ? l10n.arrivalTripStarted(match.trip.name) : '')),
        // 帶按鈕的 SnackBar 在 Flutter 3.41 預設不自動消失，明確設定時間到就關閉
        persist: false,
        action: SnackBarAction(
          label: l10n.arrivalUndo,
          onPressed: () async {
            final reverted = await coordinator.undo(match);
            messenger.showSnackBar(SnackBar(
              content: Text(
                  reverted ? l10n.arrivalUndone : l10n.arrivalUndoSkipped),
            ));
          },
        ),
      ),
    );
}
