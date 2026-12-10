import 'package:flutter/material.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/services/expense_summary.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';

// ── 行程選擇底部面板 ──────────────────────────────────────────────────────────
//
// 首頁「記一筆」有 2 個以上進行中行程時先彈出，記帳表單頂端的行程標籤也用它切換。
// 每列顯示：行程名稱、日期區間、目前進度（第幾天／共幾天）。
// [highlightedId] 的那一列以選取樣式與「建議」標籤標示，方便一鍵選取。
// 回傳使用者選的行程；點外面關閉時回傳 null。

Future<TripEntity?> showTripPickerSheet(
  BuildContext context, {
  required List<TripEntity> trips,
  required String? highlightedId,
  DateTime Function() clock = DateTime.now,
}) {
  return showModalBottomSheet<TripEntity>(
    context: context,
    useSafeArea: true,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => TripPickerSheet(
        trips: trips, highlightedId: highlightedId, today: clock()),
  );
}

class TripPickerSheet extends StatelessWidget {
  const TripPickerSheet({
    super.key,
    required this.trips,
    required this.highlightedId,
    required this.today,
  });

  final List<TripEntity> trips;
  final String? highlightedId;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
            child: Text(l10n.expensePickTripTitle,
                style: theme.textTheme.titleLarge),
          ),
          for (final trip in trips)
            Builder(builder: (context) {
              final highlighted = trip.id == highlightedId;
              final progress = tripDayProgress(trip, today);
              return Card(
                key: ValueKey('trip-pick-${trip.id}'),
                elevation: 0,
                margin: const EdgeInsets.symmetric(vertical: 4),
                color: highlighted
                    ? scheme.secondaryContainer
                    : scheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: highlighted
                      ? BorderSide(color: scheme.secondary, width: 1.5)
                      : BorderSide.none,
                ),
                child: ListTile(
                  selected: highlighted,
                  onTap: () => Navigator.of(context).pop(trip),
                  leading: Icon(highlighted
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(trip.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      if (highlighted) ...[
                        const SizedBox(width: 6),
                        // 不只靠顏色：另外以文字標示建議的行程
                        Text(l10n.expensePickTripSuggested,
                            key: ValueKey('trip-pick-suggested-${trip.id}'),
                            style: theme.textTheme.labelSmall
                                ?.copyWith(color: scheme.secondary)),
                      ],
                    ],
                  ),
                  subtitle: Text(
                    '${formatTripRange(trip.startDate, trip.endDate, l10n)}\n'
                    '${l10n.tripDayProgress(progress.day, progress.totalDays)}',
                  ),
                  isThreeLine: true,
                ),
              );
            }),
        ],
      ),
    );
  }
}
