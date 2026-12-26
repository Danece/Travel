
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/country_flag.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/category_icon.dart';
import '../../../../core/widgets/rating_stamps.dart';
import '../../../../core/widgets/thick/thick.dart';
import '../../../marker/domain/entities/marker_category.dart';
import '../../../../core/widgets/weather_icon_widget.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../../../marker/presentation/pages/create_marker_page.dart';
import '../../../marker/presentation/pages/marker_detail_page.dart';
import '../../../marker/presentation/widgets/share_bottom_sheet.dart';
import '../../domain/entities/timeline_group_entity.dart';
import '../providers/timeline_provider.dart';
import '../../../../core/widgets/loading/page_skeletons.dart';

// ── 時間軸項目型別（sealed class）────────────────────────────────────────────────
//
// SliverList 需要一個扁平化的列表；用 sealed class 標記每個 item 的種類，
// 在 itemBuilder 中以 switch 分派對應的 Widget。

sealed class _Item {}

/// 年份標題列
class _YearItem extends _Item {
  _YearItem(this.year);
  final int year;
}

/// 月份標題列
class _MonthItem extends _Item {
  _MonthItem(this.group);
  final TimelineGroupEntity group;
}

/// 標記卡片列
class _CardItem extends _Item {
  _CardItem(this.marker);
  final MarkerEntity marker;
}

/// 將 [TimelineGroupEntity] 清單攤平為 SliverList 所需的扁平列表。
///
/// 年份切換時插入 [_YearItem]，每個月份分組前插入 [_MonthItem]，
/// 接著依序插入該月所有標記對應的 [_CardItem]。
List<_Item> _buildItems(List<TimelineGroupEntity> groups) {
  final items = <_Item>[];
  int? lastYear;
  for (final group in groups) {
    if (group.year != lastYear) {
      items.add(_YearItem(group.year));
      lastYear = group.year;
    }
    items.add(_MonthItem(group));
    for (final marker in group.markers) {
      items.add(_CardItem(marker));
    }
  }
  return items;
}

// ── 時間軸頁面 ────────────────────────────────────────────────────────────────────

class TimelinePage extends ConsumerWidget {
  const TimelinePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(timelineFilterProvider);
    final notifier = ref.read(timelineFilterProvider.notifier);

    return Scaffold(
      body: groupsAsync.when(
        loading: () => const TimelineSkeleton(),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.grey),
              const SizedBox(height: 8),
              Text('載入失敗：$e',
                  style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => ref.invalidate(timelineFilterProvider),
                child: const Text('重試'),
              ),
            ],
          ),
        ),
        data: (groups) {
          final years = notifier.availableYears;
          final selectedYear = notifier.selectedYear;

          // 資料庫中完全沒有任何標記
          if (years.isEmpty) {
            return _EmptyState(
              onAdd: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                      builder: (_) => const CreateMarkerPage()),
                );
                ref.invalidate(timelineFilterProvider);
              },
            );
          }

          final items = _buildItems(groups);

          return CustomScrollView(
            slivers: [
              // ── 固定頂部 AppBar + 年份篩選 Chip 列 ──────────────────────────
              SliverAppBar(
                title: const Text('旅遊時間軸'),
                pinned: true,
                bottom: PreferredSize(
                  preferredSize: const Size.fromHeight(52),
                  child: _YearFilterBar(
                    years: years,
                    selectedYear: selectedYear,
                    onChanged: (year) => ref
                        .read(timelineFilterProvider.notifier)
                        .filterByYear(year),
                  ),
                ),
              ),

              // ── 篩選年份後無資料 ─────────────────────────────────────────────
              if (items.isEmpty)
                SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(
                    child: Text(
                      '$selectedYear 年沒有旅遊紀錄',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                        fontSize: 15,
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(0, 8, 16, 80),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (ctx, i) {
                        final item = items[i];
                        return switch (item) {
                          _YearItem() => _YearHeader(year: item.year),
                          _MonthItem() => _MonthHeader(group: item.group),
                          _CardItem() => _MarkerCardRow(
                              marker: item.marker,
                              onTap: () async {
                                await Navigator.of(context).push(
                                  MaterialPageRoute(
                                    builder: (_) => MarkerDetailPage(
                                        marker: item.marker),
                                  ),
                                );
                                // 從詳情頁返回後刷新（可能有編輯）
                                ref.invalidate(timelineFilterProvider);
                              },
                              onShare: () => showShareBottomSheet(
                                  context, item.marker),
                            ),
                        };
                      },
                      childCount: items.length,
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

// ── 年份篩選 Chip 列 ──────────────────────────────────────────────────────────────

class _YearFilterBar extends StatelessWidget {
  const _YearFilterBar({
    required this.years,
    required this.selectedYear,
    required this.onChanged,
  });

  final List<int> years;
  final int? selectedYear;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        children: [
          // 「全部」Chip — 選中時清除年份篩選
          _YearChip(
            label: '全部',
            isSelected: selectedYear == null,
            onTap: () => onChanged(null),
          ),
          const SizedBox(width: 8),
          // 各年份 Chip，降序排列（最新年份在前）
          for (final year in years) ...[
            _YearChip(
              label: '$year',
              isSelected: selectedYear == year,
              onTap: () => onChanged(year),
            ),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}

/// 年份篩選 chip：選取＝淺青綠底＋主色厚邊，未選＝白底
class _YearChip extends StatelessWidget {
  const _YearChip({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return Semantics(
      selected: isSelected,
      button: true,
      child: Material(
        color: isSelected ? p.chipSelected : p.field,
        shape: ThickShape.chip(
          isSelected ? p.primary : p.border,
          bottom: isSelected ? p.primary : p.borderStrong,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: Text(
              label,
              style: TextStyle(
                color: isSelected ? p.primaryDark : null,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                fontSize: 13.5,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ── 年份標題列 ────────────────────────────────────────────────────────────────────

/// 年份大字，左側時間線上是較大的節點
class _YearHeader extends StatelessWidget {
  const _YearHeader({required this.year});
  final int year;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Rail(node: _RailNode.year),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 22, 0, 6),
              child: Text(
                '$year',
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  color: p.primaryDark,
                  height: 1.1,
                  letterSpacing: 1,
                  fontFamilyFallback: kSerifFontFallback,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── 月份標題列 ────────────────────────────────────────────────────────────────────

/// 月份分隔線＋筆數 chip（時間線上沒有節點，只維持線條連續）
class _MonthHeader extends StatelessWidget {
  const _MonthHeader({required this.group});
  final TimelineGroupEntity group;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Rail(node: _RailNode.none),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 14, 0, 6),
              child: Row(
                children: [
                  Text(
                    group.monthLabel,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(height: 1.5, color: p.border),
                  ),
                  const SizedBox(width: 10),
                  StatusChip(
                    label: '${group.markerCount} 筆',
                    kind: StatusChipKind.info,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── 標記卡片列（時間線 + 卡片）─────────────────────────────────────────────────

class _MarkerCardRow extends StatelessWidget {
  const _MarkerCardRow({
    required this.marker,
    required this.onTap,
    required this.onShare,
  });

  final MarkerEntity marker;
  final VoidCallback onTap;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Rail(node: _RailNode.marker),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 6, 0, 6),
              child:
                  _MarkerCard(marker: marker, onTap: onTap, onShare: onShare),
            ),
          ),
        ],
      ),
    );
  }
}

/// 標記卡：種類圖示方塊、名稱、國家、日期（有天氣時加溫度）、印章評分、右側分享方塊鈕
class _MarkerCard extends StatelessWidget {
  const _MarkerCard({
    required this.marker,
    required this.onTap,
    required this.onShare,
  });

  final MarkerEntity marker;
  final VoidCallback onTap;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final isEn = AppLocalizations.of(context).isEn;
    final d = marker.createdAt;
    final dateStr = '${d.year}/${d.month.toString().padLeft(2, '0')}/'
        '${d.day.toString().padLeft(2, '0')}';
    final muted = TextStyle(fontSize: 12.5, color: p.muted);

    return Card(
      // 卡片外型由主題的 ThickShape 統一提供
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 12),
          child: Row(
            children: [
              CategoryTile(MarkerCategory.fromString(marker.category),
                  size: 50),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      marker.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15.5, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    // 國旗 emoji + 國家名稱（依語系，經 CountryNormalizer.displayName）
                    Text(
                      countryLabel(marker.country, isEn: isEn),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: muted,
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Text(dateStr, style: muted),
                        if (marker.weatherCondition != null) ...[
                          const SizedBox(width: 8),
                          WeatherIconWidget(
                            condition: marker.weatherCondition!,
                            size: 14,
                            showLabel: false,
                          ),
                          if (marker.temperature != null) ...[
                            const SizedBox(width: 2),
                            Text('${marker.temperature}°C', style: muted),
                          ],
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    RatingStamps(rating: marker.rating, size: 14),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _ShareSquareButton(onTap: onShare),
            ],
          ),
        ),
      ),
    );
  }
}

/// 右側分享方塊鈕（40×40 厚度次按鈕）
class _ShareSquareButton extends StatelessWidget {
  const _ShareSquareButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    return Tooltip(
      message: '分享',
      child: Material(
        color: p.field,
        shape: ThickShape(
          side: BorderSide(color: p.primary, width: TmThickness.side),
          radius: 12,
          bottomWidth: 3.5,
          bottomColor: p.primary,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Icon(Icons.ios_share_rounded, size: 19, color: p.primary),
            ),
          ),
        ),
      ),
    );
  }
}

// ── 時間軸軌道（左側 3dp 青綠漸層線＋節點）─────────────────────────────────────

enum _RailNode { none, year, marker }

/// 時間軸左側軌道，寬 44dp。
/// 線條每列各畫一段、顏色固定（橫向漸層），上下列接起來看是一條連續的線；
/// 年份節點為實心大圓點，標記節點為白底主色邊的小圓點。
class _Rail extends StatelessWidget {
  const _Rail({required this.node});

  final _RailNode node;

  @override
  Widget build(BuildContext context) {
    final p = TmPalette.of(context);
    final line = Center(
      child: Container(
        width: 3,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [p.primaryBright, p.primaryDark],
          ),
        ),
      ),
    );

    final Widget? dot = switch (node) {
      _RailNode.none => null,
      _RailNode.year => Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [p.primaryBright, p.primaryDark],
            ),
            shape: BoxShape.circle,
            border: Border.all(color: p.background, width: 3),
          ),
        ),
      _RailNode.marker => Container(
          width: 13,
          height: 13,
          decoration: BoxDecoration(
            color: p.field,
            shape: BoxShape.circle,
            border: Border.all(color: p.primary, width: 3),
          ),
        ),
    };

    return SizedBox(
      width: 44,
      child: Column(
        children: [
          Expanded(child: line),
          if (dot != null) dot,
          Expanded(child: line),
        ],
      ),
    );
  }
}

// ── 空白狀態 ──────────────────────────────────────────────────────────────────────

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.onAdd});
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timeline, size: 80, color: Colors.grey[400]),
          const SizedBox(height: 16),
          Text(
            '尚無旅遊紀錄',
            style: Theme.of(context)
                .textTheme
                .titleMedium
                ?.copyWith(color: Colors.grey[500]),
          ),
          const SizedBox(height: 6),
          Text(
            '快來新增第一筆旅遊標記吧！',
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: Colors.grey[400]),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('立即新增第一筆旅遊標記'),
            style: ElevatedButton.styleFrom(
              padding: const EdgeInsets.symmetric(
                  horizontal: 24, vertical: 12),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
          ),
        ],
      ),
    );
  }
}
