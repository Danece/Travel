import 'package:flutter/material.dart';

import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/category_icon.dart';
import '../../../../core/utils/country_flag.dart';
import '../../../../core/utils/country_normalizer.dart';
import '../../../../core/widgets/thick/thick.dart';
import '../../../marker/domain/entities/marker_category.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../../domain/entities/travel_summary_entity.dart';

// ══════════════════════════════════════════════════════════════════════════════
// 首頁「統計概覽」
// ══════════════════════════════════════════════════════════════════════════════
//
// 版面：
//   ┌──────────────────────────────────────────┐
//   │ 旅遊足跡（主卡，深青綠漸層）              │  點擊 → 足跡分佈（依國家）
//   │ 128 筆足跡                                │
//   │ 遍及 12 個國家   [🇯🇵🇹🇼🇰🇷 +9]            │  點擊國旗 → 造訪國家清單
//   │ ▓▓▓▓▓▓▓▒▒▒▒░░░  國家佔比長條               │
//   │ ● 日本 42%  ● 台灣 30%  ● 其他 …         │
//   └──────────────────────────────────────────┘
//   ┌───────────────────┐ ┌───────────────────┐
//   │ 平均評分（環形）   │ │ 熱門種類           │
//   │ 4.2  ▁▂▃▆█ 分佈    │ │ 🍜 美食  佔 35%    │
//   └───────────────────┘ └───────────────────┘
//
// 數字（總筆數、國家數、平均評分）沿用資料庫的統計摘要；
// 分佈（國家佔比、評分直方圖、熱門種類）由標記清單計算（[HomeStatsData]）。

/// 國家佔比長條最多顯示幾個國家（其餘合併為「其他」）
const int kStatsTopCountries = 4;

/// 國家佔比長條的配色（依排名），「其他」使用半透明白色
const List<Color> kStatsCountryColors = [
  Color(0xFFFFD166),
  Color(0xFFFF8C61),
  Color(0xFF7BDFF2),
  Color(0xFFB8F2E6),
];

/// 一個國家的筆數與佔比
@immutable
class CountryShare {
  const CountryShare(this.key, this.count, this.share);

  /// 正規化後的國家鍵（英文）
  final String key;
  final int count;

  /// 佔全部標記的比例（0–1）
  final double share;
}

/// 統計概覽需要的所有數字（純資料，可單獨測試）
@immutable
class HomeStatsData {
  const HomeStatsData({
    required this.totalMarkers,
    required this.totalCountries,
    required this.averageRating,
    required this.topCountries,
    required this.otherCount,
    required this.ratingCounts,
    required this.topCategory,
    required this.topCategoryCount,
  });

  final int totalMarkers;
  final int totalCountries;

  /// 0 代表尚無評分
  final double averageRating;

  /// 筆數最多的前幾個國家（由多到少）
  final List<CountryShare> topCountries;

  /// 不在 [topCountries] 內的標記筆數（含未填國家）
  final int otherCount;

  /// 各星等筆數：index 0 = 1 星 … index 4 = 5 星
  final List<int> ratingCounts;

  /// 筆數最多的種類；沒有標記時為 null
  final MarkerCategory? topCategory;
  final int topCategoryCount;

  bool get isEmpty => totalMarkers == 0;

  int get ratedCount => ratingCounts.fold(0, (a, b) => a + b);

  double get otherShare => totalMarkers == 0 ? 0 : otherCount / totalMarkers;

  double get topCategoryShare =>
      totalMarkers == 0 ? 0 : topCategoryCount / totalMarkers;

  /// 由標記清單計算分佈；[summary] 提供總數與平均（與資料庫一致），
  /// 尚未載入時以標記清單自行計算。
  factory HomeStatsData.from(
    List<MarkerEntity> markers, {
    TravelSummaryEntity? summary,
    int topN = kStatsTopCountries,
  }) {
    final total = summary?.totalMarkers ?? markers.length;

    // 國家：正規化後分組（「台灣」「Taiwan」視為同一國），由多到少
    final byCountry =
        CountryNormalizer.countByCountry(markers.map((m) => m.country));
    final base = markers.length; // 佔比以實際標記清單為分母，總和才會是 100%
    final top = [
      for (final e in byCountry.take(topN))
        CountryShare(e.key, e.value, base == 0 ? 0 : e.value / base),
    ];
    final inTop = top.fold<int>(0, (a, c) => a + c.count);

    // 評分直方圖
    final ratings = List.filled(5, 0);
    var ratingSum = 0;
    for (final m in markers) {
      if (m.rating >= 1 && m.rating <= 5) {
        ratings[m.rating - 1]++;
        ratingSum += m.rating;
      }
    }
    final rated = ratings.fold(0, (a, b) => a + b);

    // 熱門種類（同筆數時取列舉順序較前者，結果穩定）
    final byCategory = <MarkerCategory, int>{};
    for (final m in markers) {
      final c = MarkerCategory.fromString(m.category);
      byCategory[c] = (byCategory[c] ?? 0) + 1;
    }
    MarkerCategory? topCategory;
    var topCategoryCount = 0;
    for (final c in MarkerCategory.values) {
      final n = byCategory[c] ?? 0;
      if (n > topCategoryCount) {
        topCategory = c;
        topCategoryCount = n;
      }
    }

    return HomeStatsData(
      totalMarkers: total,
      totalCountries: summary?.totalCountries ?? byCountry.length,
      averageRating:
          summary?.averageRating ?? (rated == 0 ? 0 : ratingSum / rated),
      topCountries: top,
      otherCount: base - inTop,
      ratingCounts: ratings,
      topCategory: topCategory,
      topCategoryCount: topCategoryCount,
    );
  }
}

/// 百分比（四捨五入為整數）
int percentOf(double share) => (share * 100).round();

// ══════════════════════════════════════════════════════════════════════════════
// 元件
// ══════════════════════════════════════════════════════════════════════════════

/// 統計概覽：一張主卡（足跡與國家）＋ 兩張小卡（評分、種類）。
/// 沒有資料時各點擊回呼為 null（不可點）。
class HomeStatsOverview extends StatelessWidget {
  const HomeStatsOverview({
    super.key,
    required this.data,
    this.onFootprintsTap,
    this.onCountriesTap,
    this.onRatingTap,
    this.onCategoryTap,
  });

  final HomeStatsData data;
  final VoidCallback? onFootprintsTap;
  final VoidCallback? onCountriesTap;
  final VoidCallback? onRatingTap;
  final VoidCallback? onCategoryTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FootprintHeroCard(
          data: data,
          onTap: onFootprintsTap,
          onCountriesTap: onCountriesTap,
        ),
        const SizedBox(height: 12),
        // 兩張小卡等高
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _RatingTile(data: data, onTap: onRatingTap)),
              const SizedBox(width: 12),
              Expanded(child: _CategoryTile(data: data, onTap: onCategoryTap)),
            ],
          ),
        ),
      ],
    );
  }
}

// ── 主卡：旅遊足跡 ────────────────────────────────────────────────────────────

class _FootprintHeroCard extends StatelessWidget {
  const _FootprintHeroCard({
    required this.data,
    required this.onTap,
    required this.onCountriesTap,
  });

  final HomeStatsData data;
  final VoidCallback? onTap;
  final VoidCallback? onCountriesTap;

  static const _gradient = [Color(0xFF0B8A7A), Color(0xFF00473F)];
  static const _heroShape = ThickShape(
    side: BorderSide(color: Color(0xFF00352F), width: TmThickness.side),
    radius: TmRadius.card,
    bottomWidth: TmThickness.cardBottom,
    highlight: ThickHighlight.line,
    highlightColor: Color(0x40FFFFFF),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final onDark = Colors.white;
    final muted = Colors.white.withValues(alpha: 0.72);

    return Material(
      color: Colors.transparent,
      child: Ink(
        // 深色漸層厚度卡片：1.5dp 深色外框 + 5dp 底邊 + 頂部內側高光
        decoration: const ShapeDecoration(
          gradient: LinearGradient(
            colors: _gradient,
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          shape: _heroShape,
        ),
        child: InkWell(
          key: const ValueKey('stats-footprints'),
          customBorder: _heroShape,
          onTap: onTap,
          child: Stack(
            children: [
              // 背景裝飾：淡淡的地球圖示，不搶主體
              Positioned(
                right: -18,
                top: -18,
                child: Icon(Icons.public_rounded,
                    size: 130, color: Colors.white.withValues(alpha: 0.07)),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 標題列
                    Row(
                      children: [
                        Icon(Icons.explore_rounded, color: muted, size: 18),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(l10n.homeTotalMarkers,
                              style: TextStyle(
                                  color: muted,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 0.3)),
                        ),
                        if (onTap != null)
                          Icon(Icons.chevron_right_rounded,
                              color: muted, size: 20),
                      ],
                    ),
                    const SizedBox(height: 6),
                    // 大數字
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text('${data.totalMarkers}',
                            style: TextStyle(
                                color: onDark,
                                fontSize: 44,
                                fontWeight: FontWeight.w800,
                                height: 1.05,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ])),
                        const SizedBox(width: 6),
                        Text(l10n.statsUnitRecords,
                            style: TextStyle(
                                color: muted,
                                fontSize: 14,
                                fontWeight: FontWeight.w500)),
                      ],
                    ),
                    const SizedBox(height: 4),
                    // 國家數 + 國旗
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            data.isEmpty
                                ? l10n.statsEmptyHint
                                : l10n.statsAcrossCountries(
                                    data.totalCountries),
                            style: TextStyle(color: muted, fontSize: 13),
                          ),
                        ),
                        if (!data.isEmpty)
                          _FlagStack(
                            data: data,
                            onTap: onCountriesTap,
                          ),
                      ],
                    ),
                    if (!data.isEmpty) ...[
                      const SizedBox(height: 14),
                      _CountryShareBar(data: data),
                      const SizedBox(height: 10),
                      _CountryLegend(data: data),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 前三名國家的國旗（重疊排列）＋「+N」，點擊開啟國家清單
class _FlagStack extends StatelessWidget {
  const _FlagStack({required this.data, required this.onTap});

  final HomeStatsData data;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final flags = data.topCountries.take(3).toList();
    final more = data.totalCountries - flags.length;
    const size = 28.0;
    const step = 20.0;

    return Material(
      color: Colors.white.withValues(alpha: 0.14),
      shape: const StadiumBorder(),
      child: InkWell(
        key: const ValueKey('stats-countries'),
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 3, 10, 3),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                width: size + step * (flags.length - 1).clamp(0, 2),
                height: size,
                child: Stack(
                  children: [
                    for (var i = 0; i < flags.length; i++)
                      Positioned(
                        left: step * i,
                        child: Container(
                          width: size,
                          height: size,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF0E5A60),
                            border: Border.all(
                                color: Colors.white.withValues(alpha: 0.5),
                                width: 1.2),
                          ),
                          child: Text(countryFlag(flags[i].key),
                              style: const TextStyle(fontSize: 15)),
                        ),
                      ),
                  ],
                ),
              ),
              if (more > 0) ...[
                const SizedBox(width: 6),
                Text('+$more',
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w700)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 國家佔比長條：前幾名各一段，其餘合併為「其他」
class _CountryShareBar extends StatelessWidget {
  const _CountryShareBar({required this.data});
  final HomeStatsData data;

  @override
  Widget build(BuildContext context) {
    final segments = <(double, Color)>[
      for (var i = 0; i < data.topCountries.length; i++)
        (
          data.topCountries[i].share,
          kStatsCountryColors[i % kStatsCountryColors.length]
        ),
      if (data.otherCount > 0)
        (data.otherShare, Colors.white.withValues(alpha: 0.3)),
    ];
    return ClipRRect(
      borderRadius: BorderRadius.circular(5),
      child: SizedBox(
        height: 10,
        child: Row(
          // 撐滿高度：ColoredBox 沒有子元件時，否則高度會是 0
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < segments.length; i++) ...[
              if (i > 0) const SizedBox(width: 2), // 段與段之間留細縫
              Expanded(
                // flex 至少 1，極小的佔比也看得到
                flex: (segments[i].$1 * 1000).round().clamp(1, 1000),
                child: ColoredBox(color: segments[i].$2),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 長條下方的圖例：顏色點 + 國名 + 百分比
class _CountryLegend extends StatelessWidget {
  const _CountryLegend({required this.data});
  final HomeStatsData data;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final style = TextStyle(
        color: Colors.white.withValues(alpha: 0.85), fontSize: 12);

    Widget item(Color color, String label, double share) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Text('$label ${percentOf(share)}%', style: style),
          ],
        );

    return Wrap(
      spacing: 14,
      runSpacing: 6,
      children: [
        for (var i = 0; i < data.topCountries.length; i++)
          item(
            kStatsCountryColors[i % kStatsCountryColors.length],
            CountryNormalizer.displayName(data.topCountries[i].key,
                isEn: l10n.isEn),
            data.topCountries[i].share,
          ),
        if (data.otherCount > 0)
          item(Colors.white.withValues(alpha: 0.4), l10n.statsOthers,
              data.otherShare),
      ],
    );
  }
}

// ── 小卡共用外框 ──────────────────────────────────────────────────────────────

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.tileKey,
    required this.title,
    required this.onTap,
    required this.child,
  });

  final Key tileKey;
  final String title;
  final VoidCallback? onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = TmPalette.of(context);
    // 厚度卡片外型（與全 App 卡片一致）
    final shape = ThickShape.card(p);
    return Material(
      color: p.surface,
      shape: shape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: tileKey,
        customBorder: shape,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: scheme.onSurfaceVariant,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600)),
                  ),
                  if (onTap != null)
                    Icon(Icons.chevron_right_rounded,
                        size: 18, color: scheme.outline),
                ],
              ),
              const SizedBox(height: 10),
              Expanded(child: child),
            ],
          ),
        ),
      ),
    );
  }
}

// ── 小卡：平均評分 ────────────────────────────────────────────────────────────

class _RatingTile extends StatelessWidget {
  const _RatingTile({required this.data, required this.onTap});

  final HomeStatsData data;
  final VoidCallback? onTap;

  static const _amber = Color(0xFFF5A623);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final avg = data.averageRating;
    final hasRating = avg > 0;
    final maxCount = data.ratingCounts.fold(0, (a, b) => a > b ? a : b);

    return _StatTile(
      tileKey: const ValueKey('stats-rating'),
      title: l10n.homeAvgRating,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 環形：平均 / 5
              SizedBox(
                width: 58,
                height: 58,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: hasRating ? avg / 5 : 0,
                        strokeWidth: 6,
                        strokeCap: StrokeCap.round,
                        color: _amber,
                        backgroundColor: _amber.withValues(alpha: 0.15),
                      ),
                    ),
                    Text(hasRating ? avg.toStringAsFixed(1) : '--',
                        style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 17,
                            fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              // 直方圖：1★ → 5★
              Expanded(
                child: SizedBox(
                  height: 56, // 長條最高 34 + 間距 3 + 星等數字一行
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      for (var i = 0; i < 5; i++) ...[
                        if (i > 0) const SizedBox(width: 3),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              Container(
                                height: maxCount == 0
                                    ? 3
                                    : 3 +
                                        31 * data.ratingCounts[i] / maxCount,
                                decoration: BoxDecoration(
                                  color: _amber.withValues(
                                      alpha: 0.35 + 0.65 * (i + 1) / 5),
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text('${i + 1}',
                                  style: TextStyle(
                                      fontSize: 9.5,
                                      color: scheme.onSurfaceVariant)),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          const Spacer(),
          const SizedBox(height: 8),
          Text(l10n.statsRatedCount(data.ratedCount),
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}

// ── 小卡：熱門種類 ────────────────────────────────────────────────────────────

class _CategoryTile extends StatelessWidget {
  const _CategoryTile({required this.data, required this.onTap});

  final HomeStatsData data;
  final VoidCallback? onTap;

  static const _green = Color(0xFF10B981);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final top = data.topCategory;

    return _StatTile(
      tileKey: const ValueKey('stats-category'),
      title: l10n.homeTopCategory,
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              // 種類圖示方塊（取代 emoji）；尚無資料時顯示空白方塊
              top == null
                  ? Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: _green.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Text('—', style: TextStyle(fontSize: 20)),
                    )
                  : CategoryTile(top, size: 48),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(top?.localizedLabel(l10n.isEn) ?? '--',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 16,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 2),
                    Text(l10n.recordCount(data.topCategoryCount),
                        style: TextStyle(
                            fontSize: 11.5, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
          const Spacer(),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: data.topCategoryShare,
              minHeight: 6,
              color: _green,
              backgroundColor: _green.withValues(alpha: 0.15),
            ),
          ),
          const SizedBox(height: 6),
          Text(l10n.statsShare(percentOf(data.topCategoryShare)),
              style: TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }
}
