import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/database/database_helper.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/services/preferences_service.dart';
import '../../../../core/utils/country_flag.dart';
import '../../../../core/utils/country_normalizer.dart';
import '../../../../core/widgets/thick/thick.dart';
import '../../../trip/presentation/trip_l10n.dart';
import '../../../trip/presentation/widgets/trip_status_prompt.dart';
import '../startup_dialog_queue.dart';
import '../../../../core/utils/photo_path_resolver.dart';
import '../../../marker/domain/entities/marker_category.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../../../marker/presentation/providers/marker_provider.dart';
import '../providers/home_provider.dart';
import '../widgets/country_migration_dialog.dart';
import '../widgets/home_stats_overview.dart';
import '../../../../core/widgets/loading/page_skeletons.dart';

// ══════════════════════════════════════════════════════════════════════════════
// AppShell — 底部導覽列的持久容器
// ══════════════════════════════════════════════════════════════════════════════

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.child});

  final Widget child;

  // NavigationBar 索引對應表（共 5 個分頁）：
  //   0 → /           首頁
  //   1 → /marker     標記列表
  //   2 → /timeline   時間軸
  //   3 → /map        地圖
  //   4 → /settings   設定
  static int _locationToIndex(String location) {
    if (location.startsWith('/marker')) return 1;
    if (location.startsWith('/timeline')) return 2;
    if (location.startsWith('/map')) return 3;
    if (location.startsWith('/settings')) return 4;
    return 0;
  }

  static String _indexToLocation(int index) {
    switch (index) {
      case 1:
        return '/marker';
      case 2:
        return '/timeline';
      case 3:
        return '/map';
      case 4:
        return '/settings';
      default:
        return '/';
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final location = GoRouterState.of(context).matchedLocation;
    final selectedIndex = _locationToIndex(location);

    return Scaffold(
      body: child,
      // 底部導覽：上緣 1.5dp 分隔線（高度、底色、膠囊指示器由主題設定）
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(
              color: TmPalette.of(context).border,
              width: TmThickness.side,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: (i) => context.go(_indexToLocation(i)),
          destinations: [
            NavigationDestination(
              icon: const Icon(Icons.home_outlined),
              selectedIcon: const Icon(Icons.home),
              label: l10n.navHome,
            ),
            NavigationDestination(
              icon: const Icon(Icons.place_outlined),
              selectedIcon: const Icon(Icons.place),
              label: l10n.navMarkers,
            ),
            // 時間軸分頁：以時間順序瀏覽所有旅遊標記
            NavigationDestination(
              icon: const Icon(Icons.timeline),
              selectedIcon: const Icon(Icons.timeline),
              label: l10n.navTimeline,
            ),
            NavigationDestination(
              icon: const Icon(Icons.map_outlined),
              selectedIcon: const Icon(Icons.map),
              label: l10n.navMap,
            ),
            NavigationDestination(
              icon: const Icon(Icons.settings_outlined),
              selectedIcon: const Icon(Icons.settings),
              label: l10n.navSettings,
            ),
          ],
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// HomePage
// ══════════════════════════════════════════════════════════════════════════════

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  /// 僅供測試使用：重置 once-per-session 旗標，模擬「重新啟動 App」，
  /// 讓每個測試案例都能獨立驗證啟動對話框
  @visibleForTesting
  static void resetStartupDialogsForTesting() {
    _HomePageState._startupDialogsHandledThisSession = false;
  }

  /// 僅供測試使用：狀態提示的「今天」（null 表示使用目前時間）
  @visibleForTesting
  static DateTime Function()? clockForTesting;

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  /// 整個 App 執行期間只處理一次啟動對話框，避免分頁切換回首頁時重複彈出
  static bool _startupDialogsHandledThisSession = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _runStartupDialogs());
  }

  /// 啟動對話框佇列：每次啟動最多顯示一個。
  /// 優先順序：國家整合摘要 → 旅程狀態提示 → 備份提醒；
  /// 沒輪到的下次啟動再處理（見 runStartupDialogQueue）。
  Future<void> _runStartupDialogs() async {
    if (_startupDialogsHandledThisSession || !mounted) return;
    _startupDialogsHandledThisSession = true;

    // 等資料庫開啟完成：升級（含 v5 國家遷移）與摘要寫入都在開啟時進行，
    // 先等它結束才讀得到摘要與最新的備份旗標
    try {
      await DatabaseHelper.instance.database;
    } catch (_) {
      // 開啟失敗由各頁面自行顯示錯誤；這裡仍繼續檢查提醒
    }
    if (!mounted) return;

    await runStartupDialogQueue([
      StartupDialogEntry(
          StartupDialogKind.countryMigration,
          () async =>
              mounted && await maybeShowCountryMigrationSummary(context)),
      StartupDialogEntry(
          StartupDialogKind.tripStatus,
          () async =>
              mounted &&
              await maybeShowTripStatusPrompt(context, ref,
                  clock: HomePage.clockForTesting ?? DateTime.now)),
      StartupDialogEntry(
          StartupDialogKind.backupReminder, _tryShowBackupReminder),
    ]);
  }

  /// 若有尚未備份的新增/修改資料，提醒使用者手動備份；回傳是否有顯示
  Future<bool> _tryShowBackupReminder() async {
    if (!mounted) return false;
    final hasChanges =
        await PreferencesService.instance.getHasUnbackedChanges();
    if (!hasChanges || !mounted) return false;

    final lastBackupAt = await PreferencesService.instance.getLastBackupAt();
    if (!mounted) return false;

    final l10n = AppLocalizations.of(context);
    final content = lastBackupAt == null
        ? l10n.backupReminderNeverContent
        : l10n.backupReminderDaysContent(
            DateTime.now().difference(lastBackupAt).inDays);

    final goBackup = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.cloud_upload_outlined,
            size: 40, color: Colors.orange),
        title: Text(l10n.backupReminderTitle),
        content: Text(content),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(l10n.backupReminderLater),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(l10n.backupReminderNow),
          ),
        ],
      ),
    );

    if (goBackup == true && mounted) context.push('/backup');
    return true;
  }

  void _showCountryBreakdown(
      BuildContext context, List<MarkerEntity> markers, AppLocalizations l10n) {
    // 正規化後再分組：「台灣」「Taiwan」等寫法合併為同一國家
    final sorted =
        CountryNormalizer.countByCountry(markers.map((m) => m.country));

    _showDetailSheet(
      context: context,
      title: l10n.footprintDistrib,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: sorted.length,
        separatorBuilder: (_, __) => const Divider(height: 1, indent: 56),
        itemBuilder: (_, i) {
          final e = sorted[i];
          final pct = markers.isEmpty ? 0.0 : e.value / markers.length;
          return ListTile(
            dense: true,
            leading:
                Text(countryFlag(e.key), style: const TextStyle(fontSize: 24)),
            title: Text(CountryNormalizer.displayName(e.key, isEn: l10n.isEn)),
            subtitle: LinearProgressIndicator(
              value: pct,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
            ),
            trailing: Text(l10n.recordCount(e.value),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          );
        },
      ),
    );
  }

  void _showCountriesList(
      BuildContext context, List<MarkerEntity> markers, AppLocalizations l10n) {
    // 正規化後去重，與「造訪國家數」的計算一致
    final countries =
        CountryNormalizer.distinctKeys(markers.map((m) => m.country));

    _showDetailSheet(
      context: context,
      title: l10n.countriesListTitle(countries.length),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: countries.map((c) {
          return Chip(
            avatar: Text(countryFlag(c), style: const TextStyle(fontSize: 16)),
            label: Text(CountryNormalizer.displayName(c, isEn: l10n.isEn)),
          );
        }).toList(),
      ),
    );
  }

  void _showRatingBreakdown(
      BuildContext context, List<MarkerEntity> markers, AppLocalizations l10n) {
    final counts = List.filled(5, 0);
    for (final m in markers) {
      if (m.rating >= 1 && m.rating <= 5) counts[m.rating - 1]++;
    }
    final maxCount = counts.reduce((a, b) => a > b ? a : b);

    _showDetailSheet(
      context: context,
      title: l10n.ratingDistrib,
      child: Column(
        children: List.generate(5, (i) {
          final star = 5 - i;
          final count = counts[star - 1];
          final pct = maxCount == 0 ? 0.0 : count / maxCount;
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              children: [
                Text('$star ★',
                    style: const TextStyle(
                        fontWeight: FontWeight.w600, fontSize: 14)),
                const SizedBox(width: 8),
                Expanded(
                  child: LinearProgressIndicator(
                    value: pct,
                    minHeight: 14,
                    borderRadius: BorderRadius.circular(4),
                    color: Colors.amber,
                    backgroundColor: Colors.amber.withValues(alpha: 0.15),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  width: 32,
                  child: Text('$count',
                      textAlign: TextAlign.end,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  void _showCategoryBreakdown(
      BuildContext context, List<MarkerEntity> markers, AppLocalizations l10n) {
    final counts = <MarkerCategory, int>{};
    for (final m in markers) {
      final cat = MarkerCategory.fromString(m.category);
      counts[cat] = (counts[cat] ?? 0) + 1;
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    _showDetailSheet(
      context: context,
      title: l10n.categoryDistrib,
      child: ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: sorted.length,
        separatorBuilder: (_, __) => const Divider(height: 1, indent: 56),
        itemBuilder: (_, i) {
          final e = sorted[i];
          final pct = markers.isEmpty ? 0.0 : e.value / markers.length;
          return ListTile(
            dense: true,
            leading: Text(e.key.emoji, style: const TextStyle(fontSize: 24)),
            title: Text(e.key.localizedLabel(l10n.isEn)),
            subtitle: LinearProgressIndicator(
              value: pct,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
            ),
            trailing: Text(l10n.recordCount(e.value),
                style: const TextStyle(fontWeight: FontWeight.w600)),
          );
        },
      ),
    );
  }

  void _showDetailSheet({
    required BuildContext context,
    required String title,
    required Widget child,
  }) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => DraggableScrollableSheet(
        initialChildSize: 0.55,
        minChildSize: 0.35,
        maxChildSize: 0.85,
        expand: false,
        builder: (_, controller) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.symmetric(vertical: 12),
                decoration: BoxDecoration(
                  color: Colors.grey[300],
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
            ),
            const Divider(height: 1),
            Expanded(
              child: SingleChildScrollView(
                controller: controller,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                child: child,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final summaryAsync = ref.watch(travelSummaryProvider);
    final markersAsync = ref.watch(markerNotifierProvider);

    return Scaffold(
      body: SafeArea(
        child: summaryAsync.when(
          loading: () => const HomeSkeleton(),
          error: (e, _) => Center(child: Text('${l10n.loadFailed}：$e')),
          data: (summary) {
            final allMarkers = markersAsync.valueOrNull ?? [];
            final recentMarkers = () {
              final sorted = [...allMarkers]
                ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
              return sorted.take(5).toList();
            }();

            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 16),
              children: [
                _Header(l10n: l10n),
                const SizedBox(height: 20),

                // ── 快速入口 ──────────────────────────────────────────────
                _SectionTitle(l10n.homeQuickActions),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _QuickActionButton(
                        icon: Icons.add_location_alt_outlined,
                        label: l10n.homeAddMarker,
                        onTap: () => context.push('/marker/create'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _QuickActionButton(
                        icon: Icons.search_outlined,
                        label: l10n.homeSearchRecords,
                        onTap: () => context.go('/marker'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _QuickActionButton(
                        icon: Icons.map_outlined,
                        label: l10n.homeOpenMap,
                        onTap: () => context.go('/map'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // 旅程（規劃與紀錄）：獨立一列，不擠壓上方三個按鈕的文字
                _QuickActionButton(
                  icon: Icons.luggage_outlined,
                  label: l10n.tripListTitle,
                  onTap: () => context.push('/trips'),
                ),

                const SizedBox(height: 28),

                // ── 統計概覽 ──────────────────────────────────────────────
                // 主卡：足跡總數與國家佔比；小卡：平均評分、熱門種類。
                // 點擊各區塊開啟對應的分佈明細（沒有資料時不可點）。
                _SectionTitle(l10n.homeStats),
                const SizedBox(height: 12),
                HomeStatsOverview(
                  data: HomeStatsData.from(allMarkers, summary: summary),
                  onFootprintsTap: allMarkers.isEmpty
                      ? null
                      : () => _showCountryBreakdown(context, allMarkers, l10n),
                  onCountriesTap: allMarkers.isEmpty
                      ? null
                      : () => _showCountriesList(context, allMarkers, l10n),
                  onRatingTap: allMarkers.isEmpty
                      ? null
                      : () => _showRatingBreakdown(context, allMarkers, l10n),
                  onCategoryTap: allMarkers.isEmpty
                      ? null
                      : () => _showCategoryBreakdown(context, allMarkers, l10n),
                ),

                const SizedBox(height: 28),

                // ── 最近新增 ──────────────────────────────────────────────
                Row(
                  children: [
                    _SectionTitle(l10n.homeRecentAdded),
                    const Spacer(),
                    TextButton(
                      onPressed: () => context.go('/marker'),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        l10n.homeViewAll,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.primary,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SizedBox(
                  height: 190,
                  child: recentMarkers.isEmpty
                      ? _EmptyRecentCard(l10n: l10n)
                      : PageView.builder(
                          padEnds: false,
                          controller: PageController(viewportFraction: 0.88),
                          itemCount: recentMarkers.length,
                          itemBuilder: (_, i) => Padding(
                            padding: const EdgeInsets.only(right: 12),
                            child: _RecentMarkerCard(
                              marker: recentMarkers[i],
                              onTap: () => context.push(
                                '/marker/${recentMarkers[i].id}',
                                extra: recentMarkers[i],
                              ),
                            ),
                          ),
                        ),
                ),
                const SizedBox(height: 8),
              ],
            );
          },
        ),
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// 私有元件
// ══════════════════════════════════════════════════════════════════════════════

class _Header extends StatelessWidget {
  const _Header({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    // 標題列：印章 Logo（約 60dp）在「旅途」前方，右上角不再放圖示
    final p = TmPalette.of(context);
    return Row(
      children: [
        Image.asset(
          kLogoStampAsset,
          key: const Key('home-logo'),
          width: 60,
          height: 60,
          // 印章略傾斜，呼應手蓋的感覺
          excludeFromSemantics: true,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    kAppName,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w900,
                          fontFamilyFallback: kSerifFontFallback,
                          color: p.primaryDark,
                          letterSpacing: 2,
                        ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    kAppNameLatin,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 2.4,
                      color: p.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                l10n.homeSubtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: p.muted,
                    ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title);
  final String title;

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
    );
  }
}

class _RecentMarkerCard extends StatelessWidget {
  const _RecentMarkerCard({required this.marker, required this.onTap});

  final MarkerEntity marker;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final hasPhoto = marker.photoPaths.isNotEmpty;
    final rawFirstPhoto = hasPhoto ? marker.photoPaths.first : null;
    // 先用 PhotoPathResolver 解析成目前裝置上實際可用的路徑
    final firstPhoto =
        rawFirstPhoto != null ? PhotoPathResolver.resolve(rawFirstPhoto) : null;

    // 照片卡片：裁成卡片圓角，外框與底邊畫在照片上方（前景），跟其他卡片一致
    final cardShape = ThickShape.card(TmPalette.of(context))
        .copyWith(highlight: ThickHighlight.none);
    return GestureDetector(
      onTap: onTap,
      child: ClipPath(
        clipper: ShapeBorderClipper(shape: cardShape),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (firstPhoto != null && File(firstPhoto).existsSync())
              Image.file(
                File(firstPhoto),
                fit: BoxFit.cover,
                errorBuilder: (_, __, ___) => _defaultBackground(),
              )
            else
              _defaultBackground(),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Colors.black87],
                  stops: [0.4, 1.0],
                ),
              ),
            ),
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    marker.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Row(
                    children: [
                      Text(countryFlag(marker.country),
                          style: const TextStyle(fontSize: 13)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          // 國家名稱依語系顯示（經 CountryNormalizer.displayName）
                          CountryNormalizer.displayName(marker.country,
                              isEn: AppLocalizations.of(context).isEn),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 12),
                        ),
                      ),
                      _StarRow(rating: marker.rating),
                    ],
                  ),
                ],
              ),
            ),
            // 卡片外框與底邊畫在照片上方，不攔截點擊
            IgnorePointer(
              child: DecoratedBox(
                decoration: ShapeDecoration(shape: cardShape),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _defaultBackground() => Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF1A237E), Color(0xFF283593)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
      );
}

class _StarRow extends StatelessWidget {
  const _StarRow({required this.rating});
  final int rating;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(
        5,
        (i) => Icon(
          i < rating ? Icons.star : Icons.star_outline,
          color: Colors.amber,
          size: 12,
        ),
      ),
    );
  }
}

class _EmptyRecentCard extends StatelessWidget {
  const _EmptyRecentCard({required this.l10n});
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    // 空狀態也用厚度卡片外型
    return Container(
      decoration: ShapeDecoration(
        color: TmPalette.of(context).surface,
        shape: ThickShape.card(TmPalette.of(context)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.map_outlined,
            size: 40,
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          const SizedBox(height: 8),
          Text(
            l10n.homeNoRecords,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.outline,
                ),
          ),
          const SizedBox(height: 4),
          Text(
            l10n.homeStartRecord,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  // 厚度快捷按鈕：上圖示下文字，高約 88
  @override
  Widget build(BuildContext context) =>
      ThickButton.quick(icon: icon, label: label, onPressed: onTap);
}
