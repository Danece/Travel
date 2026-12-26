import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../../../../core/constants/country_names.dart';
import '../../../../core/l10n/app_localizations.dart';
import '../../../../core/utils/country_flag.dart';
import '../../../../core/utils/country_normalizer.dart';
import '../../domain/entities/trip_status.dart';
import '../trip_l10n.dart';
import 'trip_status_style.dart';

// ── 旅程狀態標籤 ──────────────────────────────────────────────────────────────
//
// 顏色來自 tripStatusColors（集中定義，淺色 / 深色各一組），
// 一律顯示文字（規劃中 / 進行中 / 已完成），不只靠顏色。
// 旅程清單與旅程詳情頁頂部共用。

class TripStatusChip extends StatelessWidget {
  const TripStatusChip({super.key, required this.status, required this.l10n});

  final TripStatus status;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final colors = tripStatusColors(status, Theme.of(context).brightness);
    return Container(
      key: ValueKey('trip-status-chip-${status.name}'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: colors.chipBackground,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        l10n.tripStatusLabel(status),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colors.chipForeground, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// 清單項目左側的狀態色條（搭配 [TripStatusChip] 的文字標籤使用）
class TripStatusBar extends StatelessWidget {
  const TripStatusBar({super.key, required this.status, this.width = 5});

  final TripStatus status;
  final double width;

  @override
  Widget build(BuildContext context) => Container(
        key: ValueKey('trip-status-bar-${status.name}'),
        width: width,
        color: tripStatusColors(status, Theme.of(context).brightness).bar,
      );
}

// ── 國家顯示（旗幟 + 依語系名稱）──────────────────────────────────────────────

String tripCountryLabel(String country, AppLocalizations l10n) =>
    // 與其他畫面相同：經 CountryNormalizer.displayName（別名也能正確顯示）
    countryLabel(country, isEn: l10n.isEn);

// ── 國家下拉選單（選填）──────────────────────────────────────────────────────
//
// 與新增標記頁相同的國家清單（countryNameMap）與顯示方式（旗幟 + 名稱）；
// 旅程的國家是選填，所以第一個選項為「不指定」（null）。
// 若原本的國家不在清單內（例如舊資料），會加在清單最前面以免遺失。

class TripCountryDropdown extends StatelessWidget {
  const TripCountryDropdown({
    super.key,
    required this.value,
    required this.onChanged,
    required this.l10n,
  });

  final String? value;
  final ValueChanged<String?> onChanged;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final countries = [
      if (value != null && !countryNameMap.containsKey(value)) value!,
      ...countryNameMap.keys,
    ];

    Widget label(String c) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(countryFlag(c), style: const TextStyle(fontSize: 20)),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                CountryNormalizer.displayName(c, isEn: l10n.isEn),
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );

    final none = Text(l10n.tripCountryNone);

    return DropdownButtonFormField<String?>(
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: l10n.tripCountry,
        prefixIcon: const Icon(Icons.flag_outlined),
      ),
      items: [
        DropdownMenuItem<String?>(value: null, child: none),
        for (final c in countries)
          DropdownMenuItem<String?>(value: c, child: label(c)),
      ],
      selectedItemBuilder: (_) => [
        Align(alignment: Alignment.centerLeft, child: none),
        for (final c in countries)
          Align(alignment: Alignment.centerLeft, child: label(c)),
      ],
      onChanged: onChanged,
    );
  }
}

// ── Shimmer 載入骨架（比照標記列表的做法）────────────────────────────────────

class TripLoadingSkeleton extends StatelessWidget {
  const TripLoadingSkeleton({super.key, this.itemCount = 3});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context).colorScheme.surfaceContainerHighest;
    final highlight = Theme.of(context).colorScheme.surface;

    Widget bar(double? width, double height) => Container(
          width: width,
          height: height,
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(4),
          ),
        );

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 80),
      physics: const NeverScrollableScrollPhysics(),
      itemCount: itemCount,
      itemBuilder: (_, __) => Shimmer.fromColors(
        baseColor: base,
        highlightColor: highlight,
        child: Card(
          margin: const EdgeInsets.symmetric(vertical: 4),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                bar(double.infinity, 14),
                bar(160, 12),
                bar(90, 12),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ── 錯誤狀態（比照標記列表：圖示 + 訊息 + 重試）──────────────────────────────

class TripErrorView extends StatelessWidget {
  const TripErrorView({
    super.key,
    required this.error,
    required this.onRetry,
    required this.l10n,
  });

  final Object error;
  final VoidCallback onRetry;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.grey),
            const SizedBox(height: 8),
            Text('${l10n.loadFailed}：$error',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey)),
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: Text(l10n.retry)),
          ],
        ),
      ),
    );
  }
}

// ── 旅程已不存在（被刪除）時的畫面 ────────────────────────────────────────────

class TripNotFoundView extends StatelessWidget {
  const TripNotFoundView({super.key, required this.onBack, required this.l10n});

  final VoidCallback onBack;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.luggage_outlined, size: 64, color: Colors.grey[400]),
          const SizedBox(height: 12),
          Text(l10n.tripNotFound,
              style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 16),
          OutlinedButton(onPressed: onBack, child: Text(l10n.tripListTitle)),
        ],
      ),
    );
  }
}
