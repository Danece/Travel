import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../../domain/entities/trip_entity.dart';
import '../../domain/entities/trip_expense_entity.dart';
import '../../domain/entities/trip_status.dart';
import '../../domain/entities/trip_stop_entity.dart';
import '../../domain/services/trip_summary.dart';
import '../providers/trip_provider.dart';
import '../providers/trip_summary_provider.dart';
import '../trip_l10n.dart';
import '../utils/trip_format.dart';
import '../widgets/expense_sheet.dart';
import '../widgets/stop_status_chip.dart';
import '../widgets/trip_widgets.dart';

// ══════════════════════════════════════════════════════════════════════════════
// TripSummaryPage：旅後總結（/trips/:id/summary）
// ══════════════════════════════════════════════════════════════════════════════
//
// 所有數字都由既有的旅程、地點、花費、標記即時計算（trip_summary.dart），不另存，
// 所以把旅程改回進行中、再改回已完成，總結都還在。
//   1. 達成率（可切換「略過的地點不計入」）
//   2. 花費：總額、預算差額、分類占比橫條、每日花費、平均每日
//   3. 未達成地點：點狀態標籤直接切換
//   4. 計畫外到訪：點擊展開標記清單，點標記進入標記詳情（只讀取）
//   5. 每日到達明細
// 空資料都顯示友善文案，不會出現 NaN 或空白。

class TripSummaryPage extends ConsumerStatefulWidget {
  const TripSummaryPage({super.key, required this.tripId});

  final String tripId;

  @override
  ConsumerState<TripSummaryPage> createState() => _TripSummaryPageState();
}

class _TripSummaryPageState extends ConsumerState<TripSummaryPage> {
  /// 「略過的地點不計入」，預設關
  bool _excludeSkipped = false;

  String get tripId => widget.tripId;

  Future<void> _changeStatus(TripStopEntity stop, AppLocalizations l10n) async {
    final messenger = ScaffoldMessenger.of(context);
    final status = await showStopStatusSheet(context, stop, l10n);
    if (status == null || status == stop.status || !mounted) return;
    try {
      await ref.read(tripNotifierProvider.notifier).setStopStatus(stop.id, status);
    } catch (e) {
      messenger.showSnackBar(
          SnackBar(content: Text('${l10n.stopStatusChangeFailed}：$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tripAsync = ref.watch(tripDetailProvider(tripId));
    final stopsAsync = ref.watch(tripStopsProvider(tripId));
    final expensesAsync = ref.watch(tripExpensesProvider(tripId));

    final error = tripAsync.error ?? stopsAsync.error ?? expensesAsync.error;
    final trip = tripAsync.valueOrNull;
    final loaded =
        tripAsync.hasValue && stopsAsync.hasValue && expensesAsync.hasValue;

    return Scaffold(
      appBar: AppBar(title: Text(l10n.summaryTitle)),
      body: error != null
          ? TripErrorView(
              error: error,
              l10n: l10n,
              onRetry: () {
                ref.invalidate(tripDetailProvider(tripId));
                ref.invalidate(tripStopsProvider(tripId));
                ref.invalidate(tripExpensesProvider(tripId));
              })
          : !loaded
              ? const TripLoadingSkeleton(itemCount: 3)
              : trip == null
                  ? TripNotFoundView(
                      l10n: l10n, onBack: () => context.go('/trips'))
                  : _body(context, l10n, trip, stopsAsync.value!,
                      expensesAsync.value!),
    );
  }

  Widget _body(BuildContext context, AppLocalizations l10n, TripEntity trip,
      List<TripStopEntity> stops, List<TripExpenseEntity> expenses) {
    final completion =
        computeCompletion(stops, excludeSkipped: _excludeSkipped);
    final expenseStats = computeExpenseStats(expenses, trip);

    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
      children: [
        _Header(trip: trip, l10n: l10n),
        _CompletionCard(
          stats: completion,
          l10n: l10n,
          onToggleExclude: (v) => setState(() => _excludeSkipped = v),
        ),
        _ExpenseCard(stats: expenseStats, l10n: l10n),
        _UnachievedCard(
          stops: unachievedStops(stops),
          hasStops: stops.isNotEmpty,
          l10n: l10n,
          onTapStatus: (s) => _changeStatus(s, l10n),
        ),
        _UnplannedCard(tripId: trip.id, l10n: l10n),
        _DailyArrivalCard(
          trip: trip,
          arrivals: dailyArrivals(stops, tripTabCount(trip, stops)),
          l10n: l10n,
        ),
      ],
    );
  }
}

// ── 共用卡片外框 ───────────────────────────────────────────────────────────────

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.child, this.icon});

  final String title;
  final IconData? icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(top: 12),
      color: theme.colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 6),
                ],
                Text(title,
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600)),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

/// 灰色的空資料文案
class _EmptyText extends StatelessWidget {
  const _EmptyText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Text(text,
      style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant));
}

class _Header extends StatelessWidget {
  const _Header({required this.trip, required this.l10n});

  final TripEntity trip;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(trip.name,
                    style: theme.textTheme.titleLarge
                        ?.copyWith(fontWeight: FontWeight.w600)),
                Text(formatTripRange(trip.startDate, trip.endDate, l10n),
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
          TripStatusChip(status: trip.status, l10n: l10n),
        ],
      ),
    );
  }
}

// ── 1. 達成率 ─────────────────────────────────────────────────────────────────

class _CompletionCard extends StatelessWidget {
  const _CompletionCard({
    required this.stats,
    required this.l10n,
    required this.onToggleExclude,
  });

  final CompletionStats stats;
  final AppLocalizations l10n;
  final ValueChanged<bool> onToggleExclude;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final percent = stats.percent;
    return _Section(
      title: l10n.summaryCompletion,
      icon: Icons.flag_outlined,
      child: !stats.hasStops
          ? _EmptyText(l10n.summaryNoStops,
              key: const ValueKey('summary-no-stops'))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (percent == null)
                  _EmptyText(l10n.summaryAllSkipped,
                      key: const ValueKey('summary-all-skipped'))
                else ...[
                  Text('$percent%',
                      key: const ValueKey('summary-completion-percent'),
                      style: theme.textTheme.displaySmall
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  Text(l10n.summaryCompletionDetail(
                      stats.arrived, stats.denominator)),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                        value: stats.rate, minHeight: 8),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                    l10n.summaryStatusCounts(
                        stats.arrived, stats.pending, stats.skipped),
                    style: theme.textTheme.bodySmall),
                SwitchListTile(
                  key: const ValueKey('summary-exclude-skipped'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(l10n.summaryExcludeSkipped),
                  value: stats.excludeSkipped,
                  onChanged: onToggleExclude,
                ),
              ],
            ),
    );
  }
}

// ── 2. 花費 ──────────────────────────────────────────────────────────────────

class _ExpenseCard extends StatelessWidget {
  const _ExpenseCard({required this.stats, required this.l10n});

  final ExpenseStats stats;
  final AppLocalizations l10n;

  static final _dayFormat = DateFormat('M/d');

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final currency = stats.currency;
    final diff = stats.budgetDiff;
    final maxDaily = stats.daily.fold<double>(
        0, (m, d) => d.amount > m ? d.amount : m);

    return _Section(
      title: l10n.summaryExpenses,
      icon: Icons.receipt_long_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(formatTripMoney(stats.total, currency),
              key: const ValueKey('summary-expense-total'),
              style: theme.textTheme.headlineSmall
                  ?.copyWith(fontWeight: FontWeight.w700)),
          // 預算差額：超支以警示色
          Text(
            diff == null
                ? l10n.summaryNoBudget
                : diff < 0
                    ? l10n.summaryBudgetOver(formatTripMoney(-diff, currency))
                    : l10n.summaryBudgetLeft(formatTripMoney(diff, currency)),
            key: const ValueKey('summary-budget-diff'),
            style: TextStyle(
              color: stats.isOver ? scheme.error : scheme.onSurfaceVariant,
              fontWeight: stats.isOver ? FontWeight.w600 : null,
            ),
          ),
          if (!stats.hasExpenses) ...[
            const SizedBox(height: 12),
            _EmptyText(l10n.summaryNoExpenses,
                key: const ValueKey('summary-no-expenses')),
          ] else ...[
            const SizedBox(height: 16),
            Text(l10n.summaryCategoryShare, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            // 分類占比：自製橫條，不引入圖表套件
            for (final c in stats.categories)
              _BarRow(
                key: ValueKey('summary-cat-${c.category.name}'),
                leading: Icon(expenseCategoryIcon(c.category), size: 18),
                label: l10n.expenseCategoryName(c.category),
                ratio: c.ratio,
                trailing:
                    '${formatTripMoney(c.amount, currency)}・${c.percent}%',
              ),
            const SizedBox(height: 16),
            Text(l10n.summaryDailyExpenses, style: theme.textTheme.titleSmall),
            const SizedBox(height: 8),
            for (final d in stats.daily)
              _BarRow(
                label: _dayFormat.format(d.date),
                ratio: maxDaily == 0 ? 0 : d.amount / maxDaily,
                trailing: formatTripMoney(d.amount, currency),
                color: scheme.tertiary,
              ),
          ],
          const SizedBox(height: 12),
          Text(
            stats.averagePerDay == null
                ? l10n.summaryNoTripDays
                : l10n.summaryAveragePerDay(
                    formatTripMoney(stats.averagePerDay!, currency),
                    stats.tripDays),
            key: const ValueKey('summary-average'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
  }
}

/// 一列橫條：標籤 + 長度依比例的橫條 + 右側文字
class _BarRow extends StatelessWidget {
  const _BarRow({
    super.key,
    required this.label,
    required this.ratio,
    required this.trailing,
    this.leading,
    this.color,
  });

  final String label;
  final double ratio;
  final String trailing;
  final Widget? leading;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 比例異常（NaN / 無限大）一律視為 0，避免版面錯亂
    final r = ratio.isFinite ? ratio.clamp(0.0, 1.0).toDouble() : 0.0;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: 6)],
          SizedBox(width: 56, child: Text(label, overflow: TextOverflow.ellipsis)),
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: r,
                minHeight: 12,
                color: color ?? scheme.primary,
                backgroundColor: scheme.surfaceContainerHighest,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(trailing, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

// ── 3. 未達成地點 ─────────────────────────────────────────────────────────────

class _UnachievedCard extends StatelessWidget {
  const _UnachievedCard({
    required this.stops,
    required this.hasStops,
    required this.l10n,
    required this.onTapStatus,
  });

  final List<TripStopEntity> stops;
  final bool hasStops;
  final AppLocalizations l10n;
  final ValueChanged<TripStopEntity> onTapStatus;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: l10n.summaryUnachieved,
      icon: Icons.pending_actions_outlined,
      child: !hasStops
          ? _EmptyText(l10n.summaryNoStops)
          : stops.isEmpty
              ? _EmptyText(l10n.summaryAllAchieved,
                  key: const ValueKey('summary-all-achieved'))
              : Column(
                  children: [
                    for (final s in stops)
                      ListTile(
                        key: ValueKey('summary-unachieved-${s.id}'),
                        contentPadding: EdgeInsets.zero,
                        title: Text(s.name,
                            style: s.status == StopStatus.skipped
                                ? const TextStyle(
                                    decoration: TextDecoration.lineThrough)
                                : null),
                        subtitle: Text(l10n.tripDayTab(s.dayIndex + 1)),
                        trailing: StopStatusChip(
                            stop: s, l10n: l10n, onTap: () => onTapStatus(s)),
                      ),
                  ],
                ),
    );
  }
}

// ── 4. 計畫外到訪 ─────────────────────────────────────────────────────────────

class _UnplannedCard extends ConsumerWidget {
  const _UnplannedCard({required this.tripId, required this.l10n});

  final String tripId;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(tripUnplannedVisitsProvider(tripId));
    return _Section(
      title: l10n.summaryUnplanned,
      icon: Icons.explore_outlined,
      child: async.when(
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => _EmptyText('${l10n.summaryLoadFailed}：$e'),
        data: (markers) => markers.isEmpty
            ? _EmptyText(l10n.summaryNoUnplanned,
                key: const ValueKey('summary-no-unplanned'))
            : Theme(
                // 去掉 ExpansionTile 預設的上下分隔線
                data: Theme.of(context)
                    .copyWith(dividerColor: Colors.transparent),
                child: ExpansionTile(
                  key: const ValueKey('summary-unplanned'),
                  tilePadding: EdgeInsets.zero,
                  title: Text(l10n.summaryUnplannedCount(markers.length)),
                  children: [
                    for (final MarkerEntity m in markers)
                      ListTile(
                        key: ValueKey('summary-unplanned-${m.id}'),
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.place_outlined),
                        title: Text(m.title),
                        // 只有日期時「3/15」，有時間時「3/15 14:05」
                        subtitle: Text(formatArrivalTime(m.createdAt)),
                        // 只讀取：進入既有的標記詳情頁
                        onTap: () => context.push('/marker/${m.id}', extra: m),
                      ),
                  ],
                ),
              ),
      ),
    );
  }
}

// ── 5. 每日到達明細 ───────────────────────────────────────────────────────────

class _DailyArrivalCard extends StatelessWidget {
  const _DailyArrivalCard({
    required this.trip,
    required this.arrivals,
    required this.l10n,
  });

  final TripEntity trip;
  final List<DailyArrival> arrivals;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return _Section(
      title: l10n.summaryDailyArrivals,
      icon: Icons.calendar_view_day_outlined,
      child: Column(
        children: [
          for (final a in arrivals)
            _BarRow(
              key: ValueKey('summary-day-${a.dayIndex}'),
              label: l10n.tripDayTab(a.dayIndex + 1),
              ratio: a.planned == 0 ? 0 : a.arrived / a.planned,
              trailing: l10n.summaryDayArrivals(a.arrived, a.planned),
              color: Colors.green,
            ),
        ],
      ),
    );
  }
}
