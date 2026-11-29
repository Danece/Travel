import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../marker/domain/entities/marker_category.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../widgets/trip_widgets.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripDetailPage：旅程詳情（/trips/:id）
// ══════════════════════════════════════════════════════════════════════════════
//
// - 頂部：名稱、日期區間、國家、預算、狀態；右上角編輯
// - Day 1 … Day N 分頁（N 由起訖日期計算；若有地點超出也會顯示到該天）
// - 分頁內列出該天地點；標記已被刪除的地點照常顯示（資料層已把關聯視為空）
// - 本批：地點點擊只提示、底部「從地圖新增」「選已有標記」先停用

class TripDetailPage extends ConsumerWidget {
  const TripDetailPage({super.key, required this.tripId});

  final String tripId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final tripAsync = ref.watch(tripDetailProvider(tripId));
    final stopsAsync = ref.watch(tripStopsProvider(tripId));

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
          if (trip != null)
            IconButton(
              tooltip: l10n.tripEdit,
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push('/trips/$tripId/edit'),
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
                  : _TripDetailBody(trip: trip, stops: stops!, l10n: l10n),
      bottomNavigationBar:
          trip == null ? null : _NextBatchActions(l10n: l10n),
    );
  }
}

class _TripDetailBody extends StatelessWidget {
  const _TripDetailBody({
    required this.trip,
    required this.stops,
    required this.l10n,
  });

  final TripEntity trip;
  final List<TripStopEntity> stops;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final tabCount = tripTabCount(trip, stops);

    // 天數改變（例如編輯日期）時重建 TabController
    return DefaultTabController(
      key: ValueKey(tabCount),
      length: tabCount,
      child: Column(
        children: [
          _TripHeader(trip: trip, l10n: l10n),
          TabBar(
            isScrollable: tabCount > 4,
            tabAlignment: tabCount > 4 ? TabAlignment.start : null,
            tabs: [
              for (var i = 0; i < tabCount; i++)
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
            ],
          ),
          const Divider(height: 1),
          Expanded(
            child: TabBarView(
              children: [
                for (var i = 0; i < tabCount; i++)
                  _DayStopList(
                    stops: stops.where((s) => s.dayIndex == i).toList(),
                    currency: trip.currency,
                    l10n: l10n,
                  ),
              ],
            ),
          ),
        ],
      ),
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

// ── 單日地點列表 ──────────────────────────────────────────────────────────────

class _DayStopList extends StatelessWidget {
  const _DayStopList({
    required this.stops,
    required this.currency,
    required this.l10n,
  });

  final List<TripStopEntity> stops;
  final String currency;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    if (stops.isEmpty) {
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

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
      itemCount: stops.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 72),
      itemBuilder: (context, i) => _StopTile(
        stop: stops[i],
        currency: currency,
        l10n: l10n,
      ),
    );
  }
}

class _StopTile extends StatelessWidget {
  const _StopTile({
    required this.stop,
    required this.currency,
    required this.l10n,
  });

  final TripStopEntity stop;
  final String currency;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // 種類沿用標記分類的圖示；沒有分類時顯示 📍
    final emoji = stop.category == null
        ? '📍'
        : MarkerCategory.fromString(stop.category!).emoji;
    final skipped = stop.status == StopStatus.skipped;

    return ListTile(
      onTap: () => ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(l10n.tripStopEditComingSoon))),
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
      subtitle: Row(
        children: [
          Text(stop.plannedTime ?? l10n.tripNoTime),
          if (stop.status == StopStatus.arrived) ...[
            const SizedBox(width: 6),
            Icon(Icons.check_circle, size: 14, color: Colors.green.shade600),
          ],
        ],
      ),
      trailing: stop.budget == null
          ? null
          : Text(formatTripMoney(stop.budget!, currency),
              style: theme.textTheme.bodySmall),
    );
  }
}

// ── 底部操作（本批先停用）────────────────────────────────────────────────────

class _NextBatchActions extends StatelessWidget {
  const _NextBatchActions({required this.l10n});

  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    Widget disabled(IconData icon, String label) => Expanded(
          child: OutlinedButton(
            onPressed: null,
            style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(vertical: 8)),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 18),
                    const SizedBox(width: 6),
                    Text(label),
                  ],
                ),
                Text(l10n.tripComingNextBatch,
                    style: Theme.of(context).textTheme.labelSmall),
              ],
            ),
          ),
        );

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        child: Row(
          children: [
            disabled(Icons.add_location_alt_outlined, l10n.tripAddFromMap),
            const SizedBox(width: 12),
            disabled(Icons.bookmarks_outlined, l10n.tripPickMarkers),
          ],
        ),
      ),
    );
  }
}
