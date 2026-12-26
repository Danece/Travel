import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/action_menu.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/services/expense_summary.dart';
import '../../domain/services/trip_summary.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../widgets/expense_sheet.dart';
import '../widgets/trip_delete.dart';
import '../widgets/trip_status_style.dart';
import '../widgets/trip_widgets.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripListPage：旅程列表（/trips）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 兩個分頁：
//   旅程規劃（規劃中）：倒數＋準備度卡片，依出發日由近到遠
//   旅程紀錄（進行中、已完成）：進度＋花費卡片，依開始日期由新到舊；卡片底部有「記一筆」
// - 第一次載入時，若有進行中的旅程就直接開在「旅程紀錄」
// - 唯一的「新增旅程」入口：旅程規劃分頁右下 FAB（空白狀態只顯示說明）
// - 刪除走卡片 ⋮ 選單（確認後只刪旅程的計畫與花費，不動標記）
// - 標題列左側返回首頁；沒有上一頁時（例如刪除旅程後）返回鍵也回首頁，不會直接離開 App
// - 載入中 Shimmer、錯誤可重試

class TripListPage extends ConsumerStatefulWidget {
  const TripListPage({super.key, this.clock = DateTime.now});

  /// 判斷「今天」用（倒數天數）；測試時可替換
  final DateTime Function() clock;

  @override
  ConsumerState<TripListPage> createState() => _TripListPageState();
}

class _TripListPageState extends ConsumerState<TripListPage>
    with SingleTickerProviderStateMixin {
  /// 已確認刪除、但 provider 尚未重新載入完成的旅程。
  /// 先從畫面移除，刪除期間不會再被點到。
  final _removing = <String>{};

  /// 分頁控制器：第一次拿到資料時才建立，依是否有進行中旅程決定起始分頁
  TabController? _tabs;

  static const _planningTab = 0;
  static const _recordsTab = 1;

  @override
  void dispose() {
    _tabs?.dispose();
    super.dispose();
  }

  TabController _tabsFor(List<TripEntity> trips) =>
      _tabs ??= TabController(
        length: 2,
        vsync: this,
        initialIndex: trips.any((t) => t.status == TripStatus.ongoing)
            ? _recordsTab
            : _planningTab,
      );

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

  /// 旅程紀錄卡片的「記一筆」：開啟記帳表單（旅程固定為這張卡片），
  /// 存檔後留在清單並顯示「已記錄 …」；寫入的仍是原本的 trip_expenses
  Future<void> _addExpense(TripEntity trip) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    // 地點用於「關聯地點」選單與預設值；讀取失敗時以空清單繼續記帳
    final stops = await ref
        .read(tripStopsProvider(trip.id).future)
        .catchError((_) => const <TripStopEntity>[]);
    if (!mounted) return;
    final result = await showExpenseSheet(context, trip: trip, stops: stops);
    showExpenseResultSnackBar(messenger, l10n, result, trip.currency);
  }

  /// ⋮ 選單的「刪除」：先以共用對話框確認，再刪除（刪除行為與原本相同）
  Future<void> _confirmAndDelete(TripEntity trip) async {
    final l10n = AppLocalizations.of(context);
    if (await confirmTripDelete(context, trip, l10n) && mounted) {
      await _delete(trip);
    }
  }

  /// 回到首頁：從首頁進來時返回上一頁；堆疊已被取代（例如刪除或新增旅程後
  /// 以 go('/trips') 回到清單）時直接前往首頁
  void _goHome() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/');
    }
  }

  /// 標題列左側的返回首頁按鈕（載入中、錯誤、有資料時都顯示）
  Widget _homeButton(AppLocalizations l10n) => IconButton(
        key: const ValueKey('trip-list-home'),
        icon: const BackButtonIcon(),
        tooltip: l10n.tripBackHome,
        onPressed: _goHome,
      );

  @override
  Widget build(BuildContext context) {
    // 系統返回鍵：沒有上一頁可返回時改回首頁，而不是直接離開 App
    return PopScope(
      canPop: context.canPop(),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) context.go('/');
      },
      child: _buildPage(context),
    );
  }

  Widget _buildPage(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tripsAsync = ref.watch(tripListProvider);
    // 錯誤時顯示錯誤畫面；重新整理中沿用上一份資料
    final all = tripsAsync.hasError ? null : tripsAsync.valueOrNull;

    // 尚未拿到資料（載入中 / 錯誤）：不顯示分頁與新增按鈕
    if (all == null) {
      return Scaffold(
        appBar: AppBar(
            leading: _homeButton(l10n), title: Text(l10n.tripListTitle)),
        body: tripsAsync.hasError
            ? TripErrorView(
                error: tripsAsync.error!,
                l10n: l10n,
                onRetry: () => ref.invalidate(tripListProvider),
              )
            : const TripLoadingSkeleton(),
      );
    }

    // 重新載入完成、清單已不含的 id 不再需要追蹤
    if (!tripsAsync.isRefreshing) {
      _removing.removeWhere((id) => all.every((t) => t.id != id));
    }
    final trips = all.where((t) => !_removing.contains(t.id)).toList();
    // 旅程規劃：規劃中，依出發日由近到遠（日期未設定的排最後）
    final planning = trips
        .where((t) => t.status == TripStatus.planning)
        .toList()
      ..sort(_byDepartureAsc);
    // 旅程紀錄：進行中、已完成，沿用 provider 的開始日期由新到舊
    final records =
        trips.where((t) => t.status != TripStatus.planning).toList();
    final tabs = _tabsFor(trips);
    final today = widget.clock();

    return Scaffold(
      appBar: AppBar(
        leading: _homeButton(l10n),
        title: Text(l10n.tripListTitle),
        bottom: TabBar(
          controller: tabs,
          tabs: [
            Tab(
                key: const ValueKey('trip-tab-planning'),
                text: l10n.tripTabPlanning),
            Tab(
                key: const ValueKey('trip-tab-records'),
                text: l10n.tripTabRecords),
          ],
        ),
      ),
      // 唯一的「新增旅程」入口：只在旅程規劃分頁顯示
      floatingActionButton: AnimatedBuilder(
        animation: tabs,
        builder: (_, __) => tabs.index == _planningTab
            ? FloatingActionButton.extended(
                key: const ValueKey('trip-new-fab'),
                onPressed: _openNew,
                icon: const Icon(Icons.add),
                label: Text(l10n.tripNew),
              )
            : const SizedBox.shrink(),
      ),
      body: TabBarView(
        controller: tabs,
        children: [
          _list(
            key: 'planning',
            trips: planning,
            empty: _EmptyState(
              icon: Icons.luggage_outlined,
              title: l10n.tripEmptyTitle,
              description: l10n.tripEmptyDescription,
            ),
            card: (t) => _PlanningTripCard(
              trip: t,
              l10n: l10n,
              today: today,
              onTap: () => context.push('/trips/${t.id}'),
              onEdit: () => context.push('/trips/${t.id}/edit'),
              onShare: () => context.push('/trips/${t.id}/share'),
              onMenuDelete: () => _confirmAndDelete(t),
            ),
          ),
          _list(
            key: 'records',
            trips: records,
            empty: _EmptyState(
              icon: Icons.history_edu_outlined,
              title: l10n.tripRecordsEmptyTitle,
              description: l10n.tripRecordsEmptyDescription,
            ),
            card: (t) => _TripCard(
              trip: t,
              l10n: l10n,
              today: today,
              onTap: () => context.push('/trips/${t.id}'),
              onEdit: () => context.push('/trips/${t.id}/edit'),
              onShare: () => context.push('/trips/${t.id}/share'),
              onMenuDelete: () => _confirmAndDelete(t),
              // 旅程紀錄（進行中、已完成）都可「記一筆」
              onAddExpense: () => _addExpense(t),
            ),
          ),
        ],
      ),
    );
  }

  /// 單一分頁的清單；沒有旅程時顯示該分頁的空白狀態
  Widget _list({
    required String key,
    required List<TripEntity> trips,
    required Widget empty,
    required Widget Function(TripEntity) card,
  }) {
    if (trips.isEmpty) return empty;
    return RefreshIndicator(
      onRefresh: () => ref.refresh(tripListProvider.future),
      child: ListView.builder(
        // 切換分頁後保留捲動位置
        key: PageStorageKey('trip-list-$key'),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        itemCount: trips.length,
        itemBuilder: (_, i) => card(trips[i]),
      ),
    );
  }

  /// 出發日由近到遠；日期未設定的排最後
  static int _byDepartureAsc(TripEntity a, TripEntity b) {
    final ua = isUnsetDate(a.startDate), ub = isUnsetDate(b.startDate);
    if (ua != ub) return ua ? 1 : -1;
    return a.startDate.compareTo(b.startDate);
  }
}

// ── 旅程規劃卡片（規劃中）─────────────────────────────────────────────────────
//
// 不用左側色條：頂端是「還有 N 天出發」倒數，中段名稱、日期、國家、地點數，
// 底部「已安排 X/Y 天」與進度條，一眼看出規劃完成多少。

class _PlanningTripCard extends ConsumerWidget {
  const _PlanningTripCard({
    required this.trip,
    required this.l10n,
    required this.today,
    required this.onTap,
    required this.onEdit,
    required this.onShare,
    required this.onMenuDelete,
  });

  final TripEntity trip;
  final AppLocalizations l10n;
  final DateTime today;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onShare;
  final VoidCallback onMenuDelete;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final stops = ref.watch(tripStopsProvider(trip.id)).valueOrNull;
    final days = daysUntilDeparture(trip, today);
    // 已過出發日卻仍在規劃中：倒數改用警示色提醒
    final countdownColor =
        days != null && days < 0 ? scheme.error : scheme.primary;
    final readiness = stops == null ? null : tripReadiness(trip, stops);

    return KeyedSubtree(
      key: ValueKey(trip.id),
      child: Card(
        key: ValueKey('trip-plan-card-${trip.id}'),
        margin: const EdgeInsets.symmetric(vertical: 6),
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 倒數 ──
                Row(
                  children: [
                    Icon(Icons.flight_takeoff, size: 20, color: countdownColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        l10n.tripCountdown(days),
                        key: ValueKey('trip-countdown-${trip.id}'),
                        style: theme.textTheme.titleSmall?.copyWith(
                            color: countdownColor,
                            fontWeight: FontWeight.w700),
                      ),
                    ),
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
                const SizedBox(height: 8),
                // ── 名稱與基本資訊 ──
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        trip.name,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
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
                        text: stops == null
                            ? '…'
                            : l10n.tripStopCount(stops.length),
                      ),
                      const SizedBox(height: 10),
                      // ── 準備度：已安排地點的天數 / 總天數 ──
                      Row(
                        children: [
                          Text(
                            readiness == null
                                ? '…'
                                : l10n.tripReadinessLabel(
                                    readiness.plannedDays,
                                    readiness.totalDays),
                            key: ValueKey('trip-readiness-${trip.id}'),
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                minHeight: 6,
                                value: readiness == null
                                    ? 0
                                    : readiness.plannedDays /
                                        readiness.totalDays,
                                backgroundColor:
                                    scheme.surfaceContainerHighest,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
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

// ── 旅程紀錄卡片（進行中、已完成）────────────────────────────────────────────
//
// 不用左側色條：
//   頂端：狀態圖示＋「進行中 · 第 N 天／共 M 天」或「已完成 · 達成率 X%」
//   中段：名稱、日期、國家
//   底部：「已到達 X/Y 個地點」進度條、「總花費」，以及「記一筆」
// 狀態顏色沿用 tripStatusColors（與狀態標籤同一組定義）。
// 點卡片進詳情；其他操作只放尾端共用「⋮」選單（編輯、分享、刪除）。

class _TripCard extends ConsumerWidget {
  const _TripCard({
    required this.trip,
    required this.l10n,
    required this.today,
    required this.onTap,
    required this.onEdit,
    required this.onShare,
    required this.onMenuDelete,
    this.onAddExpense,
  });

  final TripEntity trip;
  final AppLocalizations l10n;
  final DateTime today;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onShare;

  /// ⋮ 選單「刪除」：會自行顯示共用的確認對話框
  final VoidCallback onMenuDelete;

  /// 「記一筆」；null 表示不顯示
  final VoidCallback? onAddExpense;

  /// 頂端標題：狀態 · 天數進度（進行中）或達成率（已完成）
  String _headline(CompletionStats? completion) {
    final status = l10n.tripStatusLabel(trip.status);
    if (trip.status == TripStatus.ongoing) {
      if (isUnsetDate(trip.startDate) || isUnsetDate(trip.endDate)) {
        return status;
      }
      final p = tripDayProgress(trip, today);
      return '$status · ${l10n.tripDayProgress(p.day, p.totalDays)}';
    }
    final percent = completion?.percent;
    return percent == null
        ? status
        : '$status · ${l10n.summaryCompletion} $percent%';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = tripStatusColors(trip.status, theme.brightness).bar;
    final stops = ref.watch(tripStopsProvider(trip.id)).valueOrNull;
    final expenses = ref.watch(tripExpensesProvider(trip.id)).valueOrNull;
    final completion = stops == null ? null : computeCompletion(stops);
    final spent =
        expenses == null ? null : computeExpenseStats(expenses, trip).total;

    return KeyedSubtree(
      key: ValueKey(trip.id),
      child: Card(
        key: ValueKey('trip-record-card-${trip.id}'),
        margin: const EdgeInsets.symmetric(vertical: 6),
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // ── 狀態與進度 ──
                Row(
                  children: [
                    Icon(
                      trip.status == TripStatus.ongoing
                          ? Icons.directions_walk
                          : Icons.check_circle_outline,
                      size: 20,
                      color: accent,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _headline(completion),
                        key: ValueKey('trip-record-headline-${trip.id}'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                            color: accent, fontWeight: FontWeight.w700),
                      ),
                    ),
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
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // ── 名稱與基本資訊 ──
                      Text(
                        trip.name,
                        style: theme.textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w600),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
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
                      const SizedBox(height: 10),
                      // ── 到達進度 ──
                      Row(
                        children: [
                          Text(
                            completion == null
                                ? '…'
                                : completion.hasStops
                                    ? l10n.tripArrivedCount(
                                        completion.arrived, completion.total)
                                    : l10n.summaryNoStops,
                            key: ValueKey('trip-record-arrived-${trip.id}'),
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(4),
                              child: LinearProgressIndicator(
                                minHeight: 6,
                                value: completion == null ||
                                        !completion.hasStops
                                    ? 0
                                    : completion.arrived / completion.total,
                                color: accent,
                                backgroundColor:
                                    scheme.surfaceContainerHighest,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      // ── 總花費 ──
                      Row(
                        children: [
                          Icon(Icons.payments_outlined,
                              size: 16, color: scheme.onSurfaceVariant),
                          const SizedBox(width: 6),
                          Text(
                            spent == null
                                ? '…'
                                : '${l10n.expenseTotal} ${formatTripMoney(spent, trip.currency)}',
                            key: ValueKey('trip-record-spent-${trip.id}'),
                            style: theme.textTheme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ],
                      ),
                      // ── 記一筆 ──
                      if (onAddExpense != null) ...[
                        const SizedBox(height: 8),
                        const Divider(height: 1),
                        const SizedBox(height: 6),
                        Center(
                          child: FilledButton.tonalIcon(
                            key: ValueKey('trip-card-expense-${trip.id}'),
                            onPressed: onAddExpense,
                            icon: const Icon(Icons.add_card, size: 18),
                            label: Text(l10n.expenseAdd),
                          ),
                        ),
                      ],
                    ],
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

// ── 空白狀態（每個分頁各自的說明；不放按鈕，新增旅程只用右下 FAB）──────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 80, color: Colors.grey[400]),
            const SizedBox(height: 16),
            Text(
              title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: Colors.grey[600]),
            ),
            const SizedBox(height: 6),
            Text(
              description,
              textAlign: TextAlign.center,
              style: Theme.of(context)
                  .textTheme
                  .bodySmall
                  ?.copyWith(color: Colors.grey[500]),
            ),
          ],
        ),
      ),
    );
  }
}
