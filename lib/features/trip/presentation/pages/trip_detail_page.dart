import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../marker/domain/entities/marker_category.dart';
import '../../../marker/presentation/models/map_picker_result.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_expense_entity.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/services/expense_summary.dart';
import '../../domain/services/trip_summary.dart';
import '../providers/trip_arrival_coordinator.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../widgets/expense_sheet.dart';
import '../widgets/marker_pick_sheet.dart';
import '../widgets/trip_expense_list.dart';
import '../widgets/rematch_preview_dialog.dart';
import '../widgets/stop_status_chip.dart';
import '../widgets/trip_delete.dart';
import '../widgets/trip_widgets.dart';
import 'stop_edit_page.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripDetailPage：旅程詳情（/trips/:id）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 頂部：名稱、日期區間、國家、預算、狀態；右上角編輯
// - Day 1 … Day N 分頁（N 由起訖日期計算；若有地點超出也會顯示到該天）
// - 分頁內列出該天地點：長按拖曳排序（放開後呼叫 reorderStops），點擊進入編輯
// - 底部：「從地圖新增」「選已有標記」，都加入「目前選中的 Day」
// - 地點列顯示狀態標籤；點標籤開啟底部選單手動切換（已到達 / 略過 / 待前往）
// - 右上角選單「重新比對標記」：預覽配對結果，勾選確認後才寫入
// - 右上角選單「分享」：開啟旅程分享預覽頁
// - 常駐浮動按鈕「記一筆」；Day 分頁之後的「花費」分頁列出花費與預算進度；
//   地點列顯示該地點的花費小計

/// 右上角「更多」選單的項目
enum _TripMenuAction { edit, summary, share, rematch, delete }

class TripDetailPage extends ConsumerStatefulWidget {
  const TripDetailPage({
    super.key,
    required this.tripId,
    this.pickLocation = pickLocationOnMap,
  });

  final String tripId;

  /// 「從地圖新增」的選點方式；預設開啟 MapPickerPage，測試時可替換
  final Future<MapPickerResult?> Function(BuildContext context) pickLocation;

  @override
  ConsumerState<TripDetailPage> createState() => _TripDetailPageState();
}

class _TripDetailPageState extends ConsumerState<TripDetailPage> {
  /// 刪除進行中：避免重複點擊
  bool _deleting = false;

  String get tripId => widget.tripId;

  Future<void> _delete(TripEntity trip) async {
    if (_deleting) return;
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!await confirmTripDelete(context, trip, l10n) || !mounted) return;

    setState(() => _deleting = true);
    final result = await runTripDelete(ref, trip.id);
    if (!mounted) return;
    if (result.$1 == TripDeleteOutcome.failed) {
      setState(() => _deleting = false); // 失敗留在本頁，可再試
    }
    finishTripDeleteAndLeave(context, messenger, l10n, result);
  }

  /// 重新比對標記：預覽 → 使用者勾選確認 → 寫入勾選的項目
  Future<void> _rematch() async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final coordinator = ref.read(tripArrivalCoordinatorProvider);
    void show(String text) => messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));

    try {
      final matches = await coordinator.previewRematch(tripId);
      if (!mounted) return;
      if (matches.isEmpty) return show(l10n.rematchNone);

      final selected = await showRematchPreviewDialog(context, matches);
      if (selected == null || selected.isEmpty) return;
      final applied = await coordinator.applyRematch(selected);
      show(l10n.rematchApplied(applied));
    } catch (e) {
      show('${l10n.rematchFailed}：$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final pickLocation = widget.pickLocation;
    final l10n = AppLocalizations.of(context);
    final tripAsync = ref.watch(tripDetailProvider(tripId));
    final stopsAsync = ref.watch(tripStopsProvider(tripId));
    // 花費只影響「花費」分頁與地點小計，載入失敗不擋住整頁
    final expensesAsync = ref.watch(tripExpensesProvider(tripId));

    void retry() {
      ref.invalidate(tripDetailProvider(tripId));
      ref.invalidate(tripStopsProvider(tripId));
    }

    // 兩個 provider 都完成才顯示內容；任一錯誤就顯示錯誤與重試
    final error = tripAsync.error ?? stopsAsync.error;
    final trip = tripAsync.valueOrNull;
    final stops = stopsAsync.valueOrNull;
    final loaded = tripAsync.hasValue && stopsAsync.hasValue;

    return Scaffold(
      appBar: AppBar(
        title: Text(trip?.name ?? l10n.tripPlanning),
        actions: [
          if (trip != null) ...[
            IconButton(
              tooltip: l10n.tripEdit,
              icon: const Icon(Icons.edit_outlined),
              onPressed:
                  _deleting ? null : () => context.push('/trips/$tripId/edit'),
            ),
            // 更多選單：編輯旅程、刪除旅程（刪除進行中停用）
            PopupMenuButton<_TripMenuAction>(
              tooltip: l10n.tripMoreActions,
              enabled: !_deleting,
              icon: _deleting
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.more_vert),
              onSelected: (action) => switch (action) {
                _TripMenuAction.edit => context.push('/trips/$tripId/edit'),
                _TripMenuAction.summary =>
                  context.push('/trips/$tripId/summary'),
                _TripMenuAction.share => context.push('/trips/$tripId/share'),
                _TripMenuAction.rematch => _rematch(),
                _TripMenuAction.delete => _delete(trip),
              },
              itemBuilder: (_) => [
                PopupMenuItem(
                  value: _TripMenuAction.edit,
                  child: ListTile(
                    leading: const Icon(Icons.edit_outlined),
                    title: Text(l10n.tripEdit),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: _TripMenuAction.summary,
                  child: ListTile(
                    leading: const Icon(Icons.insights_outlined),
                    title: Text(l10n.summaryMenu),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: _TripMenuAction.share,
                  child: ListTile(
                    leading: const Icon(Icons.ios_share),
                    title: Text(l10n.shareMenu),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: _TripMenuAction.rematch,
                  child: ListTile(
                    leading: const Icon(Icons.where_to_vote_outlined),
                    title: Text(l10n.rematchMenu),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
                PopupMenuItem(
                  value: _TripMenuAction.delete,
                  child: ListTile(
                    leading: const Icon(Icons.delete_outline, color: Colors.red),
                    title: Text(l10n.tripDelete,
                        style: const TextStyle(color: Colors.red)),
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
      body: error != null
          ? TripErrorView(error: error, l10n: l10n, onRetry: retry)
          : !loaded
              ? const TripLoadingSkeleton(itemCount: 2)
              : trip == null
                  ? TripNotFoundView(
                      l10n: l10n, onBack: () => context.go('/trips'))
                  : _TripDetailBody(
                      trip: trip,
                      stops: stops!,
                      expensesAsync: expensesAsync,
                      l10n: l10n,
                      pickLocation: pickLocation,
                    ),
    );
  }
}

class _TripDetailBody extends ConsumerStatefulWidget {
  const _TripDetailBody({
    required this.trip,
    required this.stops,
    required this.expensesAsync,
    required this.l10n,
    required this.pickLocation,
  });

  final TripEntity trip;
  final List<TripStopEntity> stops;
  final AsyncValue<List<TripExpenseEntity>> expensesAsync;
  final AppLocalizations l10n;
  final Future<MapPickerResult?> Function(BuildContext context) pickLocation;

  @override
  ConsumerState<_TripDetailBody> createState() => _TripDetailBodyState();
}

class _TripDetailBodyState extends ConsumerState<_TripDetailBody>
    with TickerProviderStateMixin {
  late TabController _tabs;

  /// Day 分頁數
  int get _dayCount => tripTabCount(widget.trip, widget.stops);

  /// 全部分頁數：Day 1 … Day N，最後一個是「花費」
  int get _tabCount => _dayCount + 1;

  bool get _onExpenseTab => _tabs.index == _dayCount;

  void _onTabChanged() => setState(() {}); // 切到 / 離開花費分頁時更新底部按鈕

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: _tabCount, vsync: this)
      ..addListener(_onTabChanged);
  }

  @override
  void didUpdateWidget(_TripDetailBody old) {
    super.didUpdateWidget(old);
    // 天數改變（編輯日期、地點移到超出範圍的天）時重建，盡量停留在原本的分頁；
    // 原本在花費分頁就留在花費分頁
    if (_tabs.length != _tabCount) {
      final wasExpense = _tabs.index == _tabs.length - 1;
      final keep =
          wasExpense ? _tabCount - 1 : _tabs.index.clamp(0, _dayCount - 1);
      _tabs
        ..removeListener(_onTabChanged)
        ..dispose();
      _tabs = TabController(length: _tabCount, vsync: this, initialIndex: keep)
        ..addListener(_onTabChanged);
    }
  }

  @override
  void dispose() {
    _tabs
      ..removeListener(_onTabChanged)
      ..dispose();
    super.dispose();
  }

  /// 目前選中的 Day（0 起算；在花費分頁時為最後一天）
  int get _currentDay => _tabs.index.clamp(0, _dayCount - 1);

  /// 記一筆 / 編輯花費：開啟底部表單，完成後留在本頁並顯示結果
  Future<void> _openExpense([TripExpenseEntity? expense]) async {
    final messenger = ScaffoldMessenger.of(context);
    final result = await showExpenseSheet(
      context,
      trip: widget.trip,
      stops: widget.stops,
      expense: expense,
    );
    showExpenseResultSnackBar(
        messenger, widget.l10n, result, widget.trip.currency);
  }

  void _openStop(TripStopEntity stop) => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => StopEditPage.edit(
            trip: widget.trip,
            stop: stop,
            pickLocation: widget.pickLocation,
          ),
        ),
      );

  /// 從地圖新增：先選點，再開啟新增地點頁（座標已填入）
  Future<void> _addFromMap() async {
    final day = _currentDay;
    final picked = await widget.pickLocation(context);
    if (picked == null || !mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => StopEditPage.create(
          trip: widget.trip,
          initialDayIndex: day,
          initialLatitude: picked.latLng.latitude,
          initialLongitude: picked.latLng.longitude,
          detectedCountry: picked.detectedCountry,
          // 在地圖上搜尋並選了地點：名稱預填該地點
          initialName: picked.placeName,
          pickLocation: widget.pickLocation,
        ),
      ),
    );
  }

  /// 選已有標記：加入目前選中的 Day，結束後顯示結果
  Future<void> _pickMarkers() async {
    final l10n = widget.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final result = await showMarkerPickSheet(
      context,
      tripId: widget.trip.id,
      dayIndex: _currentDay,
    );
    if (result == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
          SnackBar(content: Text(markerPickResultMessage(result, l10n))));
  }

  @override
  Widget build(BuildContext context) {
    final trip = widget.trip;
    final l10n = widget.l10n;
    final dayCount = _dayCount;
    final tabCount = _tabCount;
    final expenses = widget.expensesAsync.valueOrNull ?? const [];
    // 地點列顯示的花費小計
    final stopSubtotals = expenseSubtotalsByStop(expenses, trip.currency);

    return Column(
      children: [
        _TripHeader(trip: trip, l10n: l10n),
        // 已完成的旅程：頂部顯示摘要卡，點擊進入總結頁
        if (trip.status == TripStatus.done)
          _DoneSummaryCard(
            completion: computeCompletion(widget.stops),
            expenses: computeExpenseStats(expenses, trip),
            l10n: l10n,
            onTap: () => context.push('/trips/${trip.id}/summary'),
          ),
        TabBar(
          controller: _tabs,
          isScrollable: tabCount > 4,
          tabAlignment: tabCount > 4 ? TabAlignment.start : null,
          tabs: [
            for (var i = 0; i < dayCount; i++)
              Tab(
                height: 56,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(l10n.tripDayTab(i + 1)),
                    Text(
                      formatTripShortDate(tripDayDate(trip, i), l10n),
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  ],
                ),
              ),
            // 與 Day 分頁並列的「花費」分頁
            Tab(
              key: const ValueKey('tab-expenses'),
              height: 56,
              icon: const Icon(Icons.receipt_long_outlined, size: 20),
              text: l10n.expenseTab,
            ),
          ],
        ),
        const Divider(height: 1),
        Expanded(
          child: Stack(
            children: [
              TabBarView(
                controller: _tabs,
                children: [
                  for (var i = 0; i < dayCount; i++)
                    _DayStopList(
                      key: ValueKey('day-$i'),
                      tripId: trip.id,
                      dayIndex: i,
                      stops:
                          widget.stops.where((s) => s.dayIndex == i).toList(),
                      currency: trip.currency,
                      expenseSubtotals: stopSubtotals,
                      l10n: l10n,
                      onTapStop: _openStop,
                    ),
                  widget.expensesAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => TripErrorView(
                      error: e,
                      l10n: l10n,
                      onRetry: () =>
                          ref.invalidate(tripExpensesProvider(trip.id)),
                    ),
                    data: (list) => TripExpenseList(
                      trip: trip,
                      stops: widget.stops,
                      expenses: list,
                      l10n: l10n,
                      onTapExpense: _openExpense,
                    ),
                  ),
                ],
              ),
              // 常駐浮動按鈕「記一筆」（每個分頁都可用）
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(
                  key: const ValueKey('fab-add-expense'),
                  heroTag: 'trip-add-expense',
                  onPressed: () => _openExpense(),
                  icon: const Icon(Icons.add_card),
                  label: Text(l10n.expenseAdd),
                ),
              ),
            ],
          ),
        ),
        // 新增地點的按鈕只在 Day 分頁顯示
        if (!_onExpenseTab)
          _BottomActions(
            l10n: l10n,
            onAddFromMap: _addFromMap,
            onPickMarkers: _pickMarkers,
          ),
      ],
    );
  }
}

// ── 頂部旅程資訊 ──────────────────────────────────────────────────────────────

class _TripHeader extends StatelessWidget {
  const _TripHeader({required this.trip, required this.l10n});

  final TripEntity trip;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;

    Widget line(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(
            children: [
              Icon(icon, size: 16, color: muted),
              const SizedBox(width: 6),
              Expanded(
                child: Text(text,
                    style: theme.textTheme.bodyMedium?.copyWith(color: muted)),
              ),
            ],
          ),
        );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  trip.name,
                  style: theme.textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              TripStatusChip(status: trip.status, l10n: l10n),
            ],
          ),
          line(Icons.date_range_outlined,
              formatTripRange(trip.startDate, trip.endDate, l10n)),
          if (trip.country != null)
            line(Icons.flag_outlined, tripCountryLabel(trip.country!, l10n)),
          line(
            Icons.savings_outlined,
            trip.budget == null
                ? l10n.tripBudgetNotSet
                : formatTripMoney(trip.budget!, trip.currency),
          ),
        ],
      ),
    );
  }
}

// ── 已完成旅程的摘要卡 ────────────────────────────────────────────────────────

class _DoneSummaryCard extends StatelessWidget {
  const _DoneSummaryCard({
    required this.completion,
    required this.expenses,
    required this.l10n,
    required this.onTap,
  });

  final CompletionStats completion;
  final ExpenseStats expenses;
  final AppLocalizations l10n;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final percent = completion.percent;
    final completionText = !completion.hasStops
        ? l10n.summaryNoStops
        : percent == null
            ? l10n.summaryAllSkipped
            : '${l10n.summaryCompletion} $percent%';
    return Card(
      key: const ValueKey('trip-done-summary'),
      elevation: 0,
      color: scheme.secondaryContainer,
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: ListTile(
        onTap: onTap,
        leading: Icon(Icons.insights_outlined,
            color: scheme.onSecondaryContainer),
        title: Text(completionText),
        subtitle: Text(
            '${l10n.expenseTotal} ${formatTripMoney(expenses.total, expenses.currency)}'),
        trailing: Text(l10n.summaryMenu,
            style: TextStyle(
                color: scheme.onSecondaryContainer,
                fontWeight: FontWeight.w600)),
      ),
    );
  }
}

// ── 單日地點列表（長按拖曳排序）─────────────────────────────────────────────

class _DayStopList extends ConsumerStatefulWidget {
  const _DayStopList({
    super.key,
    required this.tripId,
    required this.dayIndex,
    required this.stops,
    required this.currency,
    required this.expenseSubtotals,
    required this.l10n,
    required this.onTapStop,
  });

  final String tripId;
  final int dayIndex;
  final List<TripStopEntity> stops;
  final String currency;

  /// 地點 id → 花費小計（只含有花費的地點）
  final Map<String, double> expenseSubtotals;
  final AppLocalizations l10n;
  final ValueChanged<TripStopEntity> onTapStop;

  @override
  ConsumerState<_DayStopList> createState() => _DayStopListState();
}

class _DayStopListState extends ConsumerState<_DayStopList> {
  /// 畫面上的順序：拖曳放開後先在本地更新，避免等待重新載入時畫面跳回原位
  late List<TripStopEntity> _items = List.of(widget.stops);

  @override
  void didUpdateWidget(_DayStopList old) {
    super.didUpdateWidget(old);
    if (!identical(old.stops, widget.stops)) _items = List.of(widget.stops);
  }

  Future<void> _onReorder(int oldIndex, int newIndex) async {
    final before = List.of(_items);
    setState(() {
      // ReorderableListView 往下拖時 newIndex 會多算被移走的那一格
      if (newIndex > oldIndex) newIndex -= 1;
      _items.insert(newIndex, _items.removeAt(oldIndex));
    });
    try {
      await ref.read(tripNotifierProvider.notifier).reorderStops(
          widget.tripId, widget.dayIndex, [for (final s in _items) s.id]);
    } catch (e) {
      if (!mounted) return;
      setState(() => _items = before); // 失敗：恢復原本順序
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${widget.l10n.tripReorderFailed}：$e')));
    }
  }

  /// 點狀態標籤：開啟底部選單手動切換狀態
  Future<void> _changeStatus(TripStopEntity stop) async {
    final l10n = widget.l10n;
    final messenger = ScaffoldMessenger.of(context);
    final status = await showStopStatusSheet(context, stop, l10n);
    if (status == null || !mounted) return;
    // 沒有實際變更（同狀態；已是手動到達又選已到達）時不寫入
    final unchanged = status == stop.status &&
        (status != StopStatus.arrived ||
            stop.arrivalSource == ArrivalSource.manual);
    if (unchanged) return;
    try {
      await ref.read(tripNotifierProvider.notifier).setStopStatus(stop.id, status);
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('${l10n.stopStatusChangeFailed}：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = widget.l10n;
    if (_items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_note_outlined, size: 56, color: Colors.grey[400]),
            const SizedBox(height: 10),
            Text(l10n.tripDayEmpty,
                style: Theme.of(context)
                    .textTheme
                    .bodyMedium
                    ?.copyWith(color: Colors.grey[600])),
          ],
        ),
      );
    }

    // 預設行為：行動裝置長按拖曳、桌面顯示拖曳把手
    return ReorderableListView.builder(
      // 底部留空間給浮動按鈕「記一筆」
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
      itemCount: _items.length,
      onReorder: _onReorder,
      itemBuilder: (context, i) => _StopTile(
        key: ValueKey(_items[i].id),
        stop: _items[i],
        currency: widget.currency,
        expenseSubtotal: widget.expenseSubtotals[_items[i].id],
        l10n: l10n,
        onTap: () => widget.onTapStop(_items[i]),
        onTapStatus: () => _changeStatus(_items[i]),
      ),
    );
  }
}

// ── 地點列 ────────────────────────────────────────────────────────────────────
//
// 顯示：時間（若有）、狀態標籤（可點擊切換）、名稱、種類圖示、預算；
// 來自標記時加註「來自標記」；略過加刪除線。
// 已到達者另顯示到達時間與「自動 / 手動」；綁定標記已被刪除時維持已到達並加註「標記已刪除」。

class _StopTile extends StatelessWidget {
  const _StopTile({
    super.key,
    required this.stop,
    required this.currency,
    required this.expenseSubtotal,
    required this.l10n,
    required this.onTap,
    required this.onTapStatus,
  });

  final TripStopEntity stop;
  final String currency;

  /// 此地點的花費小計；沒有花費時為 null（不顯示）
  final double? expenseSubtotal;
  final AppLocalizations l10n;
  final VoidCallback onTap;
  final VoidCallback onTapStatus;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final emoji = stop.category == null
        ? '📍'
        : MarkerCategory.fromString(stop.category!).emoji;
    final skipped = stop.status == StopStatus.skipped;

    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: theme.colorScheme.surfaceContainerHighest,
          child: Text(emoji, style: const TextStyle(fontSize: 20)),
        ),
        title: Text(
          stop.name,
          style: skipped
              ? const TextStyle(decoration: TextDecoration.lineThrough)
              : null,
        ),
        subtitle: Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (stop.plannedTime != null) Text(stop.plannedTime!),
            StopStatusChip(stop: stop, l10n: l10n, onTap: onTapStatus),
            if (stop.status == StopStatus.arrived)
              StopArrivalInfo(stop: stop, l10n: l10n),
            if (stop.sourceMarkerId != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  l10n.tripFromMarker,
                  style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer),
                ),
              ),
            // 有花費時顯示此地點的花費小計
            if (expenseSubtotal != null)
              Row(
                key: ValueKey('stop-expense-${stop.id}'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.receipt_long_outlined,
                      size: 13, color: theme.colorScheme.tertiary),
                  const SizedBox(width: 2),
                  Text(
                    l10n.expenseStopSubtotal(
                        formatTripMoney(expenseSubtotal!, currency)),
                    style: theme.textTheme.labelSmall
                        ?.copyWith(color: theme.colorScheme.tertiary),
                  ),
                ],
              ),
          ],
        ),
        trailing: stop.budget == null
            ? null
            : Text(formatTripMoney(stop.budget!, currency),
                style: theme.textTheme.bodySmall),
      ),
    );
  }
}

// ── 底部操作 ──────────────────────────────────────────────────────────────────

class _BottomActions extends StatelessWidget {
  const _BottomActions({
    required this.l10n,
    required this.onAddFromMap,
    required this.onPickMarkers,
  });

  final AppLocalizations l10n;
  final VoidCallback onAddFromMap;
  final VoidCallback onPickMarkers;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onAddFromMap,
                icon: const Icon(Icons.add_location_alt_outlined),
                label: Text(l10n.tripAddFromMap),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: FilledButton.icon(
                onPressed: onPickMarkers,
                icon: const Icon(Icons.bookmarks_outlined),
                label: Text(l10n.tripPickMarkers),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
