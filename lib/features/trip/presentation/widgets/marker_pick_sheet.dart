import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/utils/country_normalizer.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/widgets/category_icon.dart';
import '../../../../core/utils/country_flag.dart';
import '../../../marker/domain/entities/marker_category.dart';
import '../../../marker/domain/entities/marker_entity.dart';
import '../../../marker/presentation/providers/marker_provider.dart';
import '../../domain/entities/add_stops_result.dart';
import '../providers/trip_provider.dart';
import '../trip_l10n.dart';
import '../../../../core/widgets/loading/app_loading.dart';

// ══════════════════════════════════════════════════════════════════════════════
// MarkerPickSheet：從已有標記挑選，加入旅程的某一天
// ══════════════════════════════════════════════════════════════════════════════
//
// - 標記只透過 markerNotifierProvider「讀取」；不呼叫任何標記寫入方法，
//   也不呼叫 MarkerNotifier.search（那會改變標記列表頁的狀態），篩選全在本地進行
// - 標題搜尋（300ms debounce）、國家篩選、多選
// - 此旅程已有相同 source_marker_id 的標記顯示「已加入」且不可選
// - 確認後呼叫 TripNotifier.addStopsFromMarkers，結果以 AddStopsResult 回傳給呼叫端

/// 開啟挑選彈窗；使用者確認加入後回傳結果，取消時回傳 null
Future<AddStopsResult?> showMarkerPickSheet(
  BuildContext context, {
  required String tripId,
  required int dayIndex,
}) =>
    showModalBottomSheet<AddStopsResult>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => MarkerPickSheet(tripId: tripId, dayIndex: dayIndex),
    );

/// 依標題關鍵字、國家、種類篩選（純函式，方便測試）。
///
/// - 標題：不分大小寫的部分比對；空字串表示不限
/// - 國家：null 表示不限
/// - 種類：多選之間為「或」；空集合表示不限（等同「全部」）。
///   標記的種類先經 MarkerCategory.fromString 正規化，未知值視為預設種類
/// - 三種條件之間為「且」
List<MarkerEntity> filterPickableMarkers(
  List<MarkerEntity> markers, {
  required String query,
  required String? country,
  Set<MarkerCategory> categories = const {},
}) {
  final q = query.trim().toLowerCase();
  return [
    for (final m in markers)
      if ((q.isEmpty || m.title.toLowerCase().contains(q)) &&
          (country == null ||
              CountryNormalizer.normalize(m.country) == country) &&
          (categories.isEmpty ||
              categories.contains(MarkerCategory.fromString(m.category))))
        m,
  ];
}

class MarkerPickSheet extends ConsumerStatefulWidget {
  const MarkerPickSheet({
    super.key,
    required this.tripId,
    required this.dayIndex,
  });

  final String tripId;
  final int dayIndex;

  /// 搜尋輸入的防抖時間
  static const debounce = Duration(milliseconds: 300);

  @override
  ConsumerState<MarkerPickSheet> createState() => _MarkerPickSheetState();
}

class _MarkerPickSheetState extends ConsumerState<MarkerPickSheet> {
  final _searchController = TextEditingController();
  Timer? _debounce;

  /// 實際用來篩選的關鍵字（debounce 後才更新）
  String _query = '';
  String? _country;

  /// 選中的種類；空集合 = 「全部」
  final _categories = <MarkerCategory>{};

  /// 已選取的標記 id。與篩選無關：被篩掉的標記仍保持選取，也計入加入數量
  final _selected = <String>{};
  bool _submitting = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String text) {
    _debounce?.cancel();
    // 立即重建一次，讓「清除篩選」依輸入框內容即時出現；實際篩選等 debounce 後
    setState(() {});
    _debounce = Timer(MarkerPickSheet.debounce, () {
      if (mounted) setState(() => _query = text);
    });
  }

  /// 是否有任何篩選條件（含尚未生效的搜尋輸入）
  bool get _hasFilter =>
      _searchController.text.trim().isNotEmpty ||
      _query.trim().isNotEmpty ||
      _country != null ||
      _categories.isNotEmpty;

  /// 清除所有篩選；已選取的標記不受影響
  void _clearFilters() {
    _debounce?.cancel();
    _searchController.clear();
    setState(() {
      _query = '';
      _country = null;
      _categories.clear();
    });
  }

  Future<void> _submit(List<MarkerEntity> all) async {
    final chosen = [
      for (final m in all)
        if (_selected.contains(m.id)) m
    ];
    if (chosen.isEmpty) return;

    setState(() => _submitting = true);
    try {
      final result = await ref
          .read(tripNotifierProvider.notifier)
          .addStopsFromMarkers(widget.tripId, widget.dayIndex, chosen);
      if (mounted) Navigator.pop(context, result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final markersAsync = ref.watch(markerNotifierProvider);
    // 此旅程已加入過的來源標記（任何一天）
    final addedIds = ref.watch(tripStopsProvider(widget.tripId)).maybeWhen(
          data: (stops) => {
            for (final s in stops)
              if (s.sourceMarkerId != null) s.sourceMarkerId!,
          },
          orElse: () => const <String>{},
        );

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.85,
      child: markersAsync.when(
        loading: () => const Center(child: AppSpinner()),
        error: (e, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${l10n.loadFailed}：$e'),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => ref.invalidate(markerNotifierProvider),
                child: Text(l10n.retry),
              ),
            ],
          ),
        ),
        data: (all) {
          // 國家選項：正規化後去重的英文鍵（不同寫法只出現一次）
          final countries =
              CountryNormalizer.distinctKeys(all.map((m) => m.country));
          // 純本機篩選：不呼叫 MarkerNotifier.search 或任何標記寫入方法
          final visible = filterPickableMarkers(all,
              query: _query, country: _country, categories: _categories);
          // 已加入的標記即使先前被選取也不算數
          _selected.removeAll(addedIds);
          // 加入數量包含被目前篩選條件隱藏、但仍保持選取的標記
          final count = _selected.length;

          return Column(
            children: [
              // ── 標題與目標天數 ────────────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(l10n.pickMarkersTitle,
                          style: Theme.of(context).textTheme.titleMedium),
                    ),
                    Text(l10n.pickMarkersTarget(widget.dayIndex + 1),
                        style: Theme.of(context).textTheme.labelMedium),
                  ],
                ),
              ),

              // ── 搜尋 + 國家篩選 ──────────────────────────────────────
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextField(
                        controller: _searchController,
                        onChanged: _onSearchChanged,
                        decoration: InputDecoration(
                          isDense: true,
                          prefixIcon: const Icon(Icons.search),
                          hintText: l10n.pickMarkersSearch,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: DropdownButton<String?>(
                        value: _country,
                        isExpanded: true,
                        hint: Text(l10n.pickMarkersAllCountries),
                        items: [
                          DropdownMenuItem<String?>(
                              value: null,
                              child: Text(l10n.pickMarkersAllCountries)),
                          for (final c in countries)
                            DropdownMenuItem<String?>(
                              value: c,
                              child: Text(
                                '${countryFlag(c)} ${CountryNormalizer.displayName(c, isEn: l10n.isEn)}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (v) => setState(() => _country = v),
                      ),
                    ),
                  ],
                ),
              ),

              // ── 種類篩選（水平捲動，可多選；「全部」= 不限）───────────
              SizedBox(
                height: 48,
                child: ListView(
                  key: const ValueKey('pick-category-chips'),
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: FilterChip(
                        label: Text(l10n.pickMarkersAllCategories),
                        selected: _categories.isEmpty,
                        onSelected: (_) => setState(_categories.clear),
                      ),
                    ),
                    for (final c in MarkerCategory.values)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: FilterChip(
                          key: ValueKey('pick-category-${c.name}'),
                          avatar: CategoryIcon(c, size: 18),
                          label: Text(c.localizedLabel(l10n.isEn)),
                          selected: _categories.contains(c),
                          onSelected: (on) => setState(() =>
                              on ? _categories.add(c) : _categories.remove(c)),
                        ),
                      ),
                  ],
                ),
              ),

              // ── 清除篩選（有任何條件時才顯示）──────────────────────────
              if (_hasFilter)
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: TextButton.icon(
                      onPressed: _clearFilters,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                      label: Text(l10n.pickMarkersClearFilters),
                    ),
                  ),
                ),
              const Divider(height: 1),

              // ── 標記清單 ─────────────────────────────────────────────
              Expanded(
                child: all.isEmpty
                    ? Center(child: Text(l10n.pickMarkersEmpty))
                    : visible.isEmpty
                        ? Center(child: Text(l10n.pickMarkersNoMatch))
                        : ListView.builder(
                            itemCount: visible.length,
                            itemBuilder: (_, i) {
                              final m = visible[i];
                              final added = addedIds.contains(m.id);
                              return CheckboxListTile(
                                key: ValueKey('pick-${m.id}'),
                                value: added || _selected.contains(m.id),
                                // 已加入：不可選
                                onChanged: added || _submitting
                                    ? null
                                    : (v) => setState(() => v == true
                                        ? _selected.add(m.id)
                                        : _selected.remove(m.id)),
                                secondary: CategoryTile(
                                  MarkerCategory.fromString(m.category),
                                  size: 38,
                                ),
                                title: Text(m.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                subtitle: Text(
                                  added
                                      ? l10n.pickMarkersAlreadyAdded
                                      : '${countryFlag(m.country)} '
                                          '${CountryNormalizer.displayName(m.country, isEn: l10n.isEn)}',
                                ),
                              );
                            },
                          ),
              ),

              // ── 確認按鈕（右下）──────────────────────────────────────
              const Divider(height: 1),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                  child: Row(
                    children: [
                      // 目前篩選結果筆數
                      Expanded(
                        child: Text(
                          l10n.pickMarkersMatchCount(visible.length),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: count == 0 || _submitting
                            ? null
                            : () => _submit(all),
                        icon: _submitting
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child:
                                    AppSpinner(strokeWidth: 2))
                            : const Icon(Icons.playlist_add),
                        label: Text(l10n.pickMarkersConfirm(count)),
                      ),
                    ],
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

/// 依加入結果組出 SnackBar 文字
String markerPickResultMessage(AddStopsResult result, AppLocalizations l10n) =>
    result.added.isEmpty
        ? l10n.pickMarkersAllSkipped
        : l10n.pickMarkersAdded(result.added.length, result.skipped);
