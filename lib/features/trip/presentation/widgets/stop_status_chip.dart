import 'package:flutter/material.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';

// ── 地點狀態標籤與切換選單 ────────────────────────────────────────────────────

/// 自動到達、但綁定的標記已被刪除（讀取時 markerId 被視為 null）
bool isArrivalMarkerDeleted(TripStopEntity stop) =>
    stop.status == StopStatus.arrived &&
    stop.arrivalSource == ArrivalSource.auto &&
    stop.markerId == null;

/// 狀態標籤：待前往 / 已到達 / 略過（[onTap] 為 null 時只顯示）
class StopStatusChip extends StatelessWidget {
  const StopStatusChip({
    super.key,
    required this.stop,
    required this.l10n,
    this.onTap,
  });

  final TripStopEntity stop;
  final AppLocalizations l10n;

  /// 點擊時呼叫；null 時只顯示（不可點、不顯示下拉箭頭）。
  /// 目前各頁都只顯示，變更狀態統一在地點的「⋮」選單
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (bg, fg, icon) = switch (stop.status) {
      StopStatus.pending => (
          scheme.surfaceContainerHighest,
          scheme.onSurfaceVariant,
          Icons.radio_button_unchecked
        ),
      StopStatus.arrived => (
          Colors.green.shade100,
          Colors.green.shade900,
          Icons.check_circle
        ),
      StopStatus.skipped => (
          scheme.errorContainer,
          scheme.onErrorContainer,
          Icons.block
        ),
    };
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        key: ValueKey('stop-status-${stop.id}'),
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13, color: fg),
              const SizedBox(width: 3),
              Text(l10n.stopStatusLabel(stop.status),
                  style: TextStyle(
                      fontSize: 12, color: fg, fontWeight: FontWeight.w600)),
              if (onTap != null)
                Icon(Icons.arrow_drop_down, size: 16, color: fg),
            ],
          ),
        ),
      ),
    );
  }
}

/// 已到達地點的補充說明：「3/15 14:05・自動 / 手動」（只有日期時為「3/15」），
/// 標記已刪除時另加小字
class StopArrivalInfo extends StatelessWidget {
  const StopArrivalInfo({super.key, required this.stop, required this.l10n});

  final TripStopEntity stop;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    if (stop.status != StopStatus.arrived) return const SizedBox.shrink();
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant);
    final source = switch (stop.arrivalSource) {
      ArrivalSource.auto => l10n.arrivalSourceAuto,
      ArrivalSource.manual || null => l10n.arrivalSourceManual,
    };
    final parts = [
      if (stop.arrivedAt != null) formatArrivalTime(stop.arrivedAt!),
      source,
    ];
    return Text.rich(
      TextSpan(children: [
        TextSpan(text: parts.join('・')),
        if (isArrivalMarkerDeleted(stop))
          TextSpan(
            text: '・${l10n.stopMarkerDeleted}',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ]),
      style: style,
    );
  }
}

/// 底部選單：已到達（手動）/ 略過 / 待前往；回傳選擇的狀態，取消時為 null
Future<StopStatus?> showStopStatusSheet(
  BuildContext context,
  TripStopEntity stop,
  AppLocalizations l10n,
) {
  Widget option(StopStatus status, IconData icon, String label) => ListTile(
        key: ValueKey('stop-status-option-${status.name}'),
        leading: Icon(icon),
        title: Text(label),
        trailing: stop.status == status ? const Icon(Icons.check) : null,
        onTap: () => Navigator.pop(context, status),
      );

  return showModalBottomSheet<StopStatus>(
    context: context,
    showDragHandle: true,
    builder: (_) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text('${l10n.stopStatusChange}：${stop.name}',
                  style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          option(StopStatus.arrived, Icons.check_circle_outline,
              l10n.stopStatusArrivedManual),
          option(StopStatus.skipped, Icons.block,
              l10n.stopStatusLabel(StopStatus.skipped)),
          option(StopStatus.pending, Icons.radio_button_unchecked,
              l10n.stopStatusLabel(StopStatus.pending)),
          const SizedBox(height: 8),
        ],
      ),
    ),
  );
}
