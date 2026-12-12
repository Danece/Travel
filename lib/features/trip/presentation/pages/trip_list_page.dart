import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/action_menu.dart';
import '../../domain/entities/trip_entity.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../widgets/trip_delete.dart';
import '../widgets/trip_widgets.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripListPage：旅程列表（/trips）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 卡片：名稱、日期區間、國家、狀態標籤、地點數量
// - 依開始日期由新到舊（tripListProvider 已排序）
// - FAB 新增；左滑刪除（確認後只刪旅程的計畫與花費，不動標記）
// - 載入中 Shimmer、錯誤可重試、空白狀態引導新增

class TripListPage extends ConsumerStatefulWidget {
  const TripListPage({super.key});

  @override
  ConsumerState<TripListPage> createState() => _TripListPageState();
}

class _TripListPageState extends ConsumerState<TripListPage> {
  /// 已確認刪除、但 provider 尚未重新載入完成的旅程。
  /// 先從畫面移除，刪除期間不會再被點到。
  final _removing = <String>{};

  void _openNew() => context.push('/trips/new');

  /// 已確認刪除後執行（⋮ 選單）。
  /// 卡片先從畫面移除，刪除期間不會再被點到，也就不會重複刪除。
  Future<void> _delete(TripEntity trip) async {
    if (_removing.contains(trip.id)) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _removing.add(trip.id));

    final (outcome, error) = await runTripDelete(ref, trip.id);
    if (!mounted) return;
    switch (outcome) {
      case TripDeleteOutcome.deleted:
        // 成功時不立刻移出 _removing：provider 重新載入期間仍會先顯示舊資料，
        // 太早移出會讓已 dismiss 的卡片短暫出現。等新清單不含此 id 時於 build 中清掉。
        messenger.showSnackBar(SnackBar(content: Text(l10n.tripDeleted)));
      case TripDeleteOutcome.notFound:
        // 已在別處被刪除：維持移除，重新整理清單
        messenger.showSnackBar(SnackBar(content: Text(l10n.tripNotFound)));
        ref.invalidate(tripListProvider);
      case TripDeleteOutcome.failed:
        // 其他錯誤：讓卡片重新出現並提示
        setState(() => _removing.remove(trip.id));
        messenger.showSnackBar(
            SnackBar(content: Text('${l10n.tripDeleteFailed}：$error')));
        ref.invalidate(tripListProvider);
      case TripDeleteOutcome.cancelled:
        break;
    }
  }

  /// ⋮ 選單的「刪除」：先以共用對話框確認，再刪除（刪除行為與原本相同）
  Future<void> _confirmAndDelete(TripEntity trip) async {
    final l10n = AppLocalizations.of(context);
    if (await confirmTripDelete(context, trip, l10n) && mounted) {
      await _delete(trip);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tripsAsync = ref.watch(tripListProvider);

    return Scaffold(
      appBar: AppBar(title: Text(l10n.tripPlanning)),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _openNew,
        icon: const Icon(Icons.add),
        label: Text(l10n.tripNew),
      ),
      body: tripsAsync.when(
        loading: () => const TripLoadingSkeleton(),
        error: (e, _) => TripErrorView(
          error: e,
          l10n: l10n,
          onRetry: () => ref.invalidate(tripListProvider),
        ),
        data: (all) {
          // 重新載入完成、清單已不含的 id 不再需要追蹤
          if (!tripsAsync.isRefreshing) {
            _removing.removeWhere((id) => all.every((t) => t.id != id));
          }
          final trips = all.where((t) => !_removing.contains(t.id)).toList();
          if (trips.isEmpty) {
            return _EmptyState(onAdd: _openNew, l10n: l10n);
          }
          return RefreshIndicator(
            onRefresh: () => ref.refresh(tripListProvider.future),
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
              itemCount: trips.length,
              itemBuilder: (_, i) => _TripCard(
                trip: trips[i],
                l10n: l10n,
                onTap: () => context.push('/trips/${trips[i].id}'),
                onEdit: () => context.push('/trips/${trips[i].id}/edit'),
                onShare: () => context.push('/trips/${trips[i].id}/share'),
                onMenuDelete: () => _confirmAndDelete(trips[i]),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ── 旅程卡片 ──────────────────────────────────────────────────────────────────

// 點卡片進詳情；其他操作只放尾端共用「⋮」選單（編輯、分享、刪除），不提供左滑刪除。

class _TripCard extends ConsumerWidget {
  const _TripCard({
    required this.trip,
    required this.l10n,
    required this.onTap,
    required this.onEdit,
    required this.onShare,
    required this.onMenuDelete,
  });

  final TripEntity trip;
  final AppLocalizations l10n;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onShare;

  /// ⋮ 選單「刪除」：會自行顯示共用的確認對話框
  final VoidCallback onMenuDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final stopCount = ref.watch(tripStopsProvider(trip.id)).whenOrNull(
          data: (stops) => stops.length,
        );

    return KeyedSubtree(
      key: ValueKey(trip.id),
      child: Card(
        margin: const EdgeInsets.symmetric(vertical: 4),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          // 左側狀態色條（藍 / 綠 / 灰）＋ 右側內容；狀態同時以文字標籤顯示
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TripStatusBar(status: trip.status),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                trip.name,
                                style: theme.textTheme.titleMedium
                                    ?.copyWith(fontWeight: FontWeight.w600),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            const SizedBox(width: 8),
                            TripStatusChip(status: trip.status, l10n: l10n),
                            // 共用 ⋮ 選單：編輯、分享、刪除（順序由元件固定）
                            SizedBox(
                              width: 32,
                              height: 32,
                              child: ActionMenuButton(
                                key: ValueKey('trip-card-menu-${trip.id}'),
                                dense: true,
                                onEdit: onEdit,
                                onShare: onShare,
                                onDelete: onMenuDelete,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        _InfoLine(
                          icon: Icons.date_range_outlined,
                          text: formatTripRange(
                              trip.startDate, trip.endDate, l10n),
                        ),
                        if (trip.country != null)
                          _InfoLine(
                            icon: Icons.flag_outlined,
                            text: tripCountryLabel(trip.country!, l10n),
                          ),
                        _InfoLine(
                          icon: Icons.place_outlined,
                          text: stopCount == null
                              ? '…'
                              : l10n.tripStopCount(stopCount),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _InfoLine extends StatelessWidget {
  const _InfoLine({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              text,
              style:
                  Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

// ── 空白狀態 ──────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd, required this.l10n});

  final VoidCallback onAdd;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.luggage_outlined, size: 80, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              l10n.tripEmptyTitle,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: Colors.grey[600]),
            ),
            const SizedBox(height: 6),
            Text(
              l10n.tripEmptyDescription,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Colors.grey[500]),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add),
              label: Text(l10n.tripNew),
              style: ElevatedButton.styleFrom(
                padding:
                    const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
