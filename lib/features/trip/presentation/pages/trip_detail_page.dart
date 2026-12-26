import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/category_icon.dart';
import '../../../../core/widgets/action_menu.dart';
import '../../../../core/widgets/delete_confirm_dialog.dart';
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
import '../../../../core/widgets/loading/app_loading.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripDetailPage：旅程詳情（/trips/:id）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 頂部：名稱、日期區間、國家、預算、狀態
// - AppBar 只有一個共用「⋮」：編輯、分享、旅後總結、重新比對標記、（分隔線）刪除
// - Day 1 … Day N 分頁（N 由起訖日期計算；若有地點超出也會顯示到該天）
// - 分頁內列出該天地點：點擊進入編輯；長按列的主體拖曳排序（放開後呼叫 reorderStops）；
//   尾端共用「⋮」：編輯、變更狀態、刪除（與拖曳區域分開，互不觸發）
// - 狀態標籤只顯示；變更狀態只放在地點的「⋮」
// - 每頁唯一的新增入口：浮動按鈕「新增」→ 選單：記一筆、從地圖新增地點、從標記挑選
//   （新增地點加入「目前選中的 Day」）
// - Day 分頁之後的「花費」分頁列出花費與預算進度；花費列尾端「⋮」：編輯、刪除；
//   地點列顯示該地點的花費小計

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
        title: Text(trip?.name ?? l10n.tripListTitle),
        // AppBar 只放一個共用「⋮」：編輯、分享、旅後總結、重新比對標記、（分隔線）刪除
        // （順序由 ActionMenuButton 固定；刪除進行中顯示轉圈並停用）
        actions: [
          if (trip != null)
            ActionMenuButton(
              key: const ValueKey('trip-detail-menu'),
              busy: _deleting,
              onEdit: () => context.push('/trips/$tripId/edit'),
              editLabel: l10n.tripEdit,
              onShare: () => context.push('/trips/$tripId/share'),
              shareLabel: l10n.shareMenu,
              extras: [
                ActionMenuExtra(
                  id: 'summary',
                  label: l10n.summaryMenu,
                  icon: Icons.insights_outlined,
                  onSelected: () => context.push('/trips/$tripId/summary'),
                ),
                ActionMenuExtra(
                  id: 'rematch',
                  label: l10n.rematchMenu,
                  icon: Icons.where_to_vote_outlined,
                  onSelected: _rematch,
                ),
              ],
              onDelete: () => _delete(trip),
              deleteLabel: l10n.tripDelete,
            ),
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

  // 切換分頁時重建（「新增」的地點會加入目前選中的 Day）
  void _onTabChanged() => setState(() {});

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
          // Day 分頁：5 天以內等寬排列，超過 5 天改為可左右捲動
          isScrollable: dayCount > 5,
          tabAlignment: dayCount > 5 ? TabAlignment.start : null,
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
                        const Center(child: AppSpinner()),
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
                      onDeleteExpense: _deleteExpense,
                    ),
                  ),
                ],
              ),
              // 本頁唯一的新增入口：浮動按鈕「新增」（每個分頁都可用）
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.extended(
                  key: const ValueKey('fab-add'),
                  heroTag: 'trip-add',
                  onPressed: _showAddMenu,
                  icon: const Icon(Icons.add),
                  label: Text(l10n.tripAddMenu),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// 「新增」選單，順序固定：記一筆、從地圖新增地點、從標記挑選
  Future<void> _showAddMenu() async {
    final l10n = widget.l10n;
    final choice = await showModalBottomSheet<_AddChoice>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (c, icon, label) in [
              (_AddChoice.expense, Icons.add_card, l10n.expenseAdd),
              (
                _AddChoice.stopFromMap,
                Icons.add_location_alt_outlined,
                l10n.tripAddStopFromMap
              ),
              (
                _AddChoice.stopFromMarkers,
                Icons.bookmarks_outlined,
                l10n.tripAddStopFromMarkers
              ),
            ])
              ListTile(
                key: ValueKey('add-menu-${c.name}'),
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.pop(ctx, c),
              ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case _AddChoice.expense:
        await _openExpense();
      case _AddChoice.stopFromMap:
        await _addFromMap();
      case _AddChoice.stopFromMarkers:
        await _pickMarkers();
      case null:
        break;
    }
  }

  /// 花費列「⋮」→ 刪除：共用對話框確認後，呼叫與記帳表單相同的刪除
  Future<void> _deleteExpense(TripExpenseEntity expense) async {
    final l10n = widget.l10n;
    final messenger = ScaffoldMessenger.of(context);
    if (!await confirmDelete(context, target: DeleteTarget.expense)) return;
    if (!mounted) return;
    ExpenseSheetOutcome outcome;
    try {
      await ref.read(tripNotifierProvider.notifier).deleteExpense(
          tripId: widget.trip.id, expenseId: expense.id);
      outcome = ExpenseSheetOutcome.deleted;
    } on StateError {
      outcome = ExpenseSheetOutcome.missing; // 已在別處被刪除
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('${l10n.expenseSaveFailed}：$e')));
      return;
    }
    showExpenseResultSnackBar(messenger, l10n, ExpenseSheetResult(outcome),
        widget.trip.currency);
  }
}

/// 「新增」選單的項目
enum _AddChoice { expense, stopFromMap, stopFromMarkers }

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

  /// 地點「⋮」→ 刪除：共用對話框確認後，呼叫與編輯頁相同的刪除
  /// （關聯花費的 stop_id 由資料庫設為 NULL、設定備份旗標等行為不變）
  Future<void> _deleteStop(TripStopEntity stop) async {
    final messenger = ScaffoldMessenger.of(context);
    if (!await confirmDelete(context,
        target: DeleteTarget.stop, name: stop.name)) {
      return;
    }
    if (!mounted) return;
    try {
      await ref
          .read(tripNotifierProvider.notifier)
          .deleteStop(tripId: widget.tripId, stopId: stop.id);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  /// 地點「⋮」→ 變更狀態：開啟底部選單手動切換狀態（唯一的狀態切換入口）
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

    // 拖曳排序：只有列的主體（不含尾端「⋮」）長按可拖曳，
    // 由 _StopTile 內的 ReorderableDelayedDragStartListener 控制，兩者互不觸發
    return ReorderableListView.builder(
      // 底部留空間給浮動按鈕「新增」
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 88),
      itemCount: _items.length,
      onReorder: _onReorder,
      buildDefaultDragHandles: false,
      itemBuilder: (context, i) => _StopTile(
        key: ValueKey(_items[i].id),
        index: i,
        stop: _items[i],
        currency: widget.currency,
        expenseSubtotal: widget.expenseSubtotals[_items[i].id],
        l10n: l10n,
        onTap: () => widget.onTapStop(_items[i]),
        onChangeStatus: () => _changeStatus(_items[i]),
        onDelete: () => _deleteStop(_items[i]),
      ),
    );
  }
}

// ── 地點列 ────────────────────────────────────────────────────────────────────
//
// 顯示：時間（若有）、狀態標籤（只顯示）、名稱、種類圖示、預算；
// 來自標記時加註「來自標記」；略過加刪除線。
// 已到達者另顯示到達時間與「自動 / 手動」；綁定標記已被刪除時維持已到達並加註「標記已刪除」。
// 版面：[可拖曳的主體（長按拖曳、點擊進編輯）][尾端「⋮」：編輯、變更狀態、刪除]
// 「⋮」放在拖曳監聽範圍之外，點或長按「⋮」都不會開始拖曳，也不會觸發點擊整列。

class _StopTile extends StatelessWidget {
  const _StopTile({
    super.key,
    required this.index,
    required this.stop,
    required this.currency,
    required this.expenseSubtotal,
    required this.l10n,
    required this.onTap,
    required this.onChangeStatus,
    required this.onDelete,
  });

  /// 在清單中的位置（拖曳排序用）
  final int index;
  final TripStopEntity stop;
  final String currency;

  /// 此地點的花費小計；沒有花費時為 null（不顯示）
  final double? expenseSubtotal;
  final AppLocalizations l10n;
  final VoidCallback onTap;
  final VoidCallback onChangeStatus;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 沒有種類時與舊版的 📍 一致，顯示「其他」
    final category = stop.category == null
        ? MarkerCategory.other
        : MarkerCategory.fromString(stop.category!);
    final skipped = stop.status == StopStatus.skipped;

    // 每個地點一張厚度卡片（外型由主題 CardTheme 提供）
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: ReorderableDelayedDragStartListener(
              key: ValueKey('stop-drag-${stop.id}'),
              index: index,
              child: _body(theme, category, skipped),
            ),
          ),
          // 拖曳範圍之外的共用「⋮」
          ActionMenuButton(
            key: ValueKey('stop-menu-${stop.id}'),
            dense: true,
            onEdit: onTap,
            extras: [
              ActionMenuExtra(
                id: 'status',
                label: l10n.stopChangeStatus,
                icon: Icons.published_with_changes,
                onSelected: onChangeStatus,
              ),
            ],
            onDelete: onDelete,
          ),
        ],
      ),
    );
  }

  Widget _body(ThemeData theme, MarkerCategory category, bool skipped) =>
      ListTile(
        onTap: onTap,
        leading: CategoryTile(category, size: 42),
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
            // 狀態標籤只顯示；變更狀態在尾端「⋮」
            StopStatusChip(stop: stop, l10n: l10n),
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
      );
}
