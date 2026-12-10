import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/preferences_service.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/services/expense_summary.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import 'expense_sheet.dart';
import 'trip_picker_sheet.dart';

/// 首頁快速入口的「記一筆」捷徑。
///
/// 依進行中旅程（狀態為 ongoing）的數量分支：
///   - 0 個：提示「目前沒有進行中的行程」，並提供「前往旅程清單」
///   - 1 個：直接開啟記帳表單
///   - 2 個以上：先彈出行程選擇面板（預設高亮 [defaultQuickExpenseTrip]），
///     選好後開啟記帳表單；表單頂端的行程標籤可再切換
/// 旅程讀取中或失敗時不顯示，不影響首頁。
/// 存檔後留在首頁並顯示「已記錄 ¥1,200」；寫入的仍是原本的 trip_expenses。
class HomeExpenseShortcut extends ConsumerWidget {
  const HomeExpenseShortcut({
    super.key,
    this.clock = DateTime.now,
    this.lastUsedTripId,
    this.onGoToTrips,
  });

  /// 判斷「今天」用；測試時可替換
  final DateTime Function() clock;

  /// 讀取最近記帳的旅程 id；預設為 PreferencesService（測試時可替換）
  final Future<String?> Function()? lastUsedTripId;

  /// 「前往旅程清單」；預設為路由 /trips（測試時可替換）
  final void Function(BuildContext context)? onGoToTrips;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(tripListProvider).valueOrNull;
    if (trips == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final ongoing = ongoingTripsForExpense(trips, clock());

    final label = switch (ongoing.length) {
      0 => l10n.expenseAdd,
      1 => l10n.expenseShortcut(ongoing.single.name),
      final n => l10n.expenseShortcutChoose(n),
    };

    Future<void> open() async {
      final messenger = ScaffoldMessenger.of(context);

      // 0 個：提示並提供前往旅程清單
      if (ongoing.isEmpty) {
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(
            content: Text(l10n.expenseNoOngoingTrip),
            action: SnackBarAction(
              label: l10n.expenseGoToTrips,
              onPressed: () => (onGoToTrips ??
                  (c) => GoRouter.of(c).push('/trips'))(context),
            ),
          ));
        return;
      }

      // 1 個：直接記帳；2 個以上：先選行程
      TripEntity trip;
      if (ongoing.length == 1) {
        trip = ongoing.single;
      } else {
        final lastId = await (lastUsedTripId ??
            PreferencesService.instance.getLastExpenseTripId)();
        if (!context.mounted) return;
        final suggested = defaultQuickExpenseTrip(ongoing, clock(), lastId);
        final picked = await showTripPickerSheet(context,
            trips: ongoing, highlightedId: suggested?.id, clock: clock);
        if (picked == null || !context.mounted) return;
        trip = picked;
      }

      // 地點用於「關聯地點」選單與預設值；讀取失敗時以空清單繼續記帳
      final stops = await ref
          .read(tripStopsProvider(trip.id).future)
          .catchError((_) => const <TripStopEntity>[]);
      if (!context.mounted) return;
      final result = await showExpenseSheet(context,
          trip: trip, stops: stops, tripChoices: ongoing, clock: clock);
      showExpenseResultSnackBar(messenger, l10n, result, trip.currency);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Card(
        key: const ValueKey('home-expense-shortcut'),
        elevation: 0,
        color: scheme.primaryContainer,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: open,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Icon(Icons.add_card, color: scheme.onPrimaryContainer),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: scheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600),
                  ),
                ),
                Icon(Icons.chevron_right, color: scheme.onPrimaryContainer),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
