import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../domain/services/expense_summary.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import 'expense_sheet.dart';

/// 首頁快速入口的「記一筆 · 旅程名稱」捷徑。
///
/// 只有在有「進行中」旅程時顯示；多個進行中旅程時取起始日最接近今天的一個
/// （[pickExpenseShortcutTrip]）。旅程讀取中或失敗時不顯示，不影響首頁。
/// 點擊直接在首頁開啟記帳表單，存檔後留在首頁並顯示「已記錄 ¥1,200」。
class HomeExpenseShortcut extends ConsumerWidget {
  const HomeExpenseShortcut({super.key, this.clock = DateTime.now});

  /// 判斷「今天」用；測試時可替換
  final DateTime Function() clock;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trips = ref.watch(tripListProvider).valueOrNull;
    final trip = trips == null ? null : pickExpenseShortcutTrip(trips, clock());
    if (trip == null) return const SizedBox.shrink();

    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;

    Future<void> open() async {
      final messenger = ScaffoldMessenger.of(context);
      // 地點用於「關聯地點」選單與預設值；讀取失敗時以空清單繼續記帳
      final stops = await ref
          .read(tripStopsProvider(trip.id).future)
          .catchError((_) => const <Never>[]);
      if (!context.mounted) return;
      final result = await showExpenseSheet(context,
          trip: trip, stops: stops, clock: clock);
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
                    l10n.expenseShortcut(trip.name),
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
